(() => {
    const error = message => JSON.stringify({error:message});
    const clean = s => String(s || '').replace(/\s+/g,' ').trim();
    const visible = node => clean(node?.innerText ?? node?.textContent);
    const china = location.origin === 'https://webapps.elsevier.cn';
    const manager = location.origin === 'https://www.editorialmanager.com';
    if (!china && !manager && location.origin !== 'https://track.authorhub.elsevier.com') return '';
    if (/too many requests|访问过于频繁|请求过于频繁|操作频繁/i.test((document.body?.innerText || '').slice(0,500)))
        return error('Elsevier 暂时限流，请稍后再试');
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
        const count = key => {
            const cell=get('amount-reviewers'+key);
            if (!cell) return null;
            // Preserve the publisher's upper-limit notation and ignore previous values.
            const values=visible(cell).match(/\d+\s*\+?/g);
            return values?.at(-1)?.replace(/\s/g,'') || null;
        };
        const date=field('history-submissiondate',/^提交日期\s*[:：]?/).match(/^(\d{4})年(\d{1,2})月(\d{1,2})日$/);
        const submittedOn=date ? [date[1],date[2].padStart(2,'0'),date[3].padStart(2,'0')].join('-') : null;
        return JSON.stringify({paper:{title,number,publication,status,submittedOn,
            reviewsCompleted:count('Completed'),reviewsAccepted:count('Accepted'),reviewsInvited:count('Invited')}});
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
                    papers.set(number,{number,title,status,publication,submittedOn});
                }
            }
        }
        return papers.size?JSON.stringify({papers:[...papers.values()]}):error('请以作者身份打开 Submissions Being Processed 等投稿列表，再点「读取投稿」');
    }
    const lines = (document.body?.innerText || '').split('\n').map(line => line.trim()).filter(Boolean);
    if (lines.some(line => /article you.re looking for has not been found|submission not found/i.test(line))) {
        return JSON.stringify({ error: '未能载入追踪结果，请稍后重试或改用官网按稿号查询' });
    }

    const heading = name => lines.findIndex(line => line.toLowerCase() === name.toLowerCase());
    const value = label => {
        const prefix = label.toLowerCase() + ':';
        const index = lines.findIndex(line => line.toLowerCase() === label.toLowerCase() || line.toLowerCase().startsWith(prefix));
        if (index < 0) return null;
        const inline = lines[index].toLowerCase().startsWith(prefix) ? lines[index].slice(prefix.length).trim() : '';
        return inline || lines[index + 1] || null;
    };
    // Author Hub moves some headings off screen for assistive technology.
    const node = sel => document.querySelector?.(sel);
    const cardTitle=visible(node('.title')).replace(/^Article Title\s*/i,'').replace(/^\[\d+(?:st|nd|rd|th) revision\]\s*/i,'');
    const cardState=visible(node('.statusstate > div:first-child')) || visible(node('.statusstate'));
    const titleIndex = heading('Article Title');
    const statusIndex = heading('Submission status and date');
    const detailsIndex = heading('Manuscript Details');
    if (heading('Track your submission') < 0 || (!(cardTitle && cardState) &&
        (titleIndex < 0 || statusIndex <= titleIndex || detailsIndex <= statusIndex))) return '';

    const activityIndex = heading('Detailed Reviewer Activity');
    const titleEnd = activityIndex > titleIndex && activityIndex < statusIndex ? activityIndex : statusIndex;
    const title = cardTitle || lines.slice(titleIndex + 1, titleEnd).join(' ');
    const statusLines = lines.slice(statusIndex + 1, detailsIndex);
    const lastActivityIndex = statusLines.findIndex(line => /^Last review activity\b|^The meaning of Last review activity/i.test(line));
    const candidates = (lastActivityIndex < 0 ? statusLines : statusLines.slice(0, lastActivityIndex))
        .filter(line => !/^(?:\[?\d+(?:st|nd|rd|th)?\s+revision\]?|(?:original|initial) submission)$/i.test(line));
    const status = cardState || candidates[0];
    const number = value('Manuscript number');
    const publication = value('Journal');
    if (!title || !status || !number || !publication) return '';

    return JSON.stringify({ paper: {
        title, status, number, publication,
        firstAuthor: value('First author'), correspondingAuthor: value('Corresponding author'),
        submittedOn: value('Date of submission'),
        reviewsCompleted: value('Reviews completed'),
        reviewsAccepted: value('Review invitations accepted'),
        reviewsInvited: value('Review invitations sent'),
        lastReviewActivity: value('Last review activity')
    }});
})()
