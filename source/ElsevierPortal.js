(() => {
    const error = message => JSON.stringify({error:message});
    const clean = s => String(s || '').replace(/\s+/g,' ').trim();
    const visible = node => clean(node?.innerText ?? node?.textContent);
    const china = location.origin === 'https://webapps.elsevier.cn';
    const manager = location.origin === 'https://www.editorialmanager.com';
    if (!china && !manager) return '';
    if (/too many requests|访问过于频繁|请求过于频繁|操作频繁|查询次数已达|查询次数过多|查询过于频繁/i.test((document.body?.innerText || '').slice(0,500)))
        return error('Elsevier 暂时限流，请稍后再试');
    // A publisher challenge can cover a still-rendered paper. Do not import stale details.
    const prompt = /请(?:先)?完成.{0,8}验证|请拖动.{0,8}滑块|请输入验证码|(?:^|\n)\s*(?:安全验证|人机验证)\s*(?:$|\n)|verify (?:that )?you(?: are|'re) (?:a )?human|(?:^|\n)\s*security (?:check|verification)\s*(?:$|\n)|complete (?:the )?captcha|(?:^|\n)\s*i.m not a robot\s*(?:$|\n)/i;
    const challenge = 'iframe[src*="captcha" i],iframe[title*="captcha" i],iframe[title*="challenge" i],iframe[src*="challenges.cloudflare.com" i],.geetest_panel,.nc-container,[class*="captcha-panel" i],input[autocomplete="one-time-code"]';
    if (prompt.test((document.body?.innerText || '').slice(0,4000)) ||
        Array.from(document.querySelectorAll?.(challenge) || []).some(el => {
            if (el.closest('.grecaptcha-badge,[data-size="invisible"]')) return false;
            const rect=el.getBoundingClientRect(), style=getComputedStyle(el);
            return rect.width>90 && rect.height>18 && style.visibility!=='hidden' && style.opacity!=='0';
        })) return JSON.stringify({verification:true,error:'请在 Elsevier 官网完成验证后再读取投稿。'});
    if (china) {
        // Only the rendered results. Never read the query form, CAPTCHA, or masked authors.
        if (location.pathname !== '/st-wechat/manuscript-status') return error('请在官网完成论文查询后再读取');
        const get = key => document.querySelector('[data-cy="details-'+key+'"]');
        const field = (key,label) => visible(get(key)).replace(label,'').trim();
        const title = visible(get('manuscript-title'));
        const number = field('manuscriptnumber',/^Manuscript\s+Number\s*[:：]?/i);
        const publication = field('journalname',/^期刊\s*[:：]?/);
        const status = field('manuscript-status',/^当前进度\s*[:：]?/);
        if (!title || !number || !publication || !status) {
            const reason = (document.body?.innerText || '').split('\n').find(line=>/暂无记录|未找到您的论文/.test(line));
            if (reason) return error(reason.trim());
            return '';
        }
        // Read the labelled values even when the page splits a label, colon,
        // and value across different nodes or omits a data-cy attribute.
        const body = (document.body?.innerText || '').replace(/\u00a0/g,' ');
        const labelled = (label, pattern) => {
            const re = new RegExp('(?:^|\\s)'+label+'\\s*[*＊]?\\s*[:：]?\\s*[*＊]?\\s*('+pattern+')(?=\\s|$|[*＊])','i');
            return body.match(re)?.[1] || '';
        };
        const count = (key,label) => {
            const cell = visible(get('amount-reviewers'+key));
            const n = cell.match(/\d+\s*[+＋]?/g)?.at(-1) || labelled(label,'\\d+(?:\\s*[+＋])?');
            return n ? n.replace(/\s/g,'').replace('＋','+') : null;
        };
        const calendar = (value) => {
            const parts=clean(value).match(/(\d{4})\s*[年./-]\s*(\d{1,2})\s*[月./-]\s*(\d{1,2})(?!\d)/);
            if (!parts) return null;
            const [,y,m,d]=parts;
            const day=[y,m.padStart(2,'0'),d.padStart(2,'0')].join('-');
            const time=Date.parse(day);
            return Number.isFinite(time) && new Date(time).toISOString().slice(0,10)===day ? day : null;
        };
        const dayPattern = '\\d{4}\\s*[年./-]\\s*\\d{1,2}\\s*[月./-]\\s*\\d{1,2}\\s*日?';
        const submittedOn=calendar(visible(get('history-submissiondate'))) || calendar(labelled('提交日期',dayPattern));
        const statusUpdatedOn=calendar(labelled('更新时间',dayPattern)) ||
            calendar(visible(get('manuscript-updatedate'))) || calendar(visible(get('lastupdatedate')));
        return JSON.stringify({paper:{title,number,publication,status,submittedOn,statusUpdatedOn,
            reviewsCompleted:count('Completed','评审完成'),reviewsAccepted:count('Accepted','接受评审邀请'),
            reviewsInvited:count('Invited','发出评审邀请')}});
    }
    if (manager) {
        // Author list only. EM frequently renders it in a same-origin child frame.
        const code=location.pathname.split('/')[1];
        if(!/^[a-z0-9][a-z0-9_-]{0,63}$/i.test(code))return '';
        const docs=[document], papers=new Map();
        for(const doc of docs){
            for(const frame of doc.querySelectorAll('frame,iframe')){
                try {
                    const child=frame.contentDocument;
                    if(child && docs.length<24 && child.location.origin===location.origin &&
                       child.location.pathname.split('/')[1].toLowerCase()===code.toLowerCase())docs.push(child);
                }catch{}
            }
            const heading=visible(doc.body).slice(0,2500);
            if(!/Submissions (?:Being Processed|with (?:a )?(?:Completed )?Decision|Needing Revision)|Author Main Menu|Author Dashboard|正在处理的投稿|作者主菜单|等待修改的投稿/i.test(heading)) continue;
            if(/Reviewer Main Menu|Editor Main Menu/i.test(heading))continue;
            for(const table of doc.querySelectorAll('table,[role="table"],[role="grid"]')){
                const rows=Array.from(table.rows || table.querySelectorAll('[role="row"]'));
                const cells=r=>Array.from(r.cells || r.querySelectorAll('[role="columnheader"],[role="cell"],[role="gridcell"]'));
                const head=rows.find(r=>cells(r).some(c=>/^(?:manuscript (?:number|no\.?)|稿件编号|稿号)\b/i.test(visible(c)) || /^(稿件编号|稿号)$/.test(visible(c))));
                if(!head) continue;
                const names=cells(head).map(c=>visible(c).replace(/[▼▲↕]/g,'').trim());
                const col=re=>names.findIndex(n=>re.test(n));
                const id=col(/^manuscript (number|no\.?)|^稿件编号|^稿号/i);
                const ti=col(/^(?:(?:article|manuscript|submission) )?title$|^标题$|^稿件标题$/i);
                const st=col(/^current status|^当前状态|^稿件状态/i);
                const dt=col(/^initial date submitted|^初次提交日期|^初投稿日期/i);
                const updated=col(/^status date|^状态日期|^更新时间/i);
                const journal=col(/^journal(?: name)?$|^期刊$/i);
                if(Math.min(id,ti,st)<0)continue;
                for(const row of rows.slice(rows.indexOf(head)+1)){
                    if(row.hidden || row.getAttribute('aria-hidden')==='true' || row.style.display==='none') continue;
                    const values=cells(row).map(visible);
                    if(values.length!==names.length || values[id]===names[id])continue;
                    const number=values[id], title=values[ti], status=values[st];
                    if(!/^[a-z0-9][a-z0-9_.\/-]{1,79}$/i.test(number) || !title || !status)continue;
                    const publication=values[journal] || visible(doc.querySelector('#journalName,.journal-name,[data-journal-name]')) || code.toUpperCase();
                    const submittedOn=values[dt] || null;
                    if (papers.has(number) && papers.get(number).status!==status) return error('官网出现不同的稿件状态，请在一个列表内重试');
                    papers.set(number,{number,title,status,publication,submittedOn,statusUpdatedOn:values[updated] || null});
                }
            }
        }
        return papers.size?JSON.stringify({papers:[...papers.values()]}):error('请以作者身份打开 Submissions Being Processed 等投稿列表，再点「读取投稿」');
    }
})()
