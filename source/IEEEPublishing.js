(() => {
    if (location.origin !== 'https://publishingportal.ieee.org' ||
        !/^\/app\/dashboard\/?$/.test(location.pathname) || !document.body) return '';
    const visible = el => !!el?.getClientRects().length && !el.closest('[hidden],[aria-hidden="true"]');
    const clean = s => (s || '').replace(/\s+/g,' ').trim();
    const text = el => clean(el?.innerText);
    const find = (el,sel) => [...el.querySelectorAll(sel)].filter(visible);
    const body = document.body;
    const state = document[Symbol.for('paperdeck.publishing')] ||= {rows:new Map(), visited:new Set()};
    if (/too many requests|rate limit exceeded|请求过于频繁/i.test(text(body).slice(0,700))) return 'rate-limited';
    if (find(body,'[aria-busy="true"],[role=progressbar]').length) {state.sample=null;return '';}
    const main = document.querySelector('main') || body;
    const author = /^(?:my\s+)?(?:author(?:ing)?(?:\s+(?:activity|activities|dashboard|submissions|articles))?|as (?:an? )?author|submissions|manuscripts|articles|papers)(?:\s*\(?\d+\)?)?$/i;
    const reviewer = /^(?:my )?(?:reviewer|editor|review assignments|peer review tasks|as a reviewer|review invitations)/i;
    const controls = find(main,'button,[role=tab],a');
    const tabs = controls.filter(e=>e.getAttribute('role')==='tab');
    const authorTab=tabs.find(e=>author.test(text(e)));
    if (tabs.some(e=>/^my reviews$/i.test(text(e)) && e.getAttribute('aria-selected')==='true') && !authorTab) return '';
    if (authorTab && authorTab.getAttribute('aria-selected')==='false') {
        if (!state.author) { state.author=true; authorTab.click(); }
        return '';
    }
    const heads = find(main,'h1,h2,h3,h4,[role=heading]');
    const heading = heads.find(e=>author.test(text(e)));
    const panel = find(main,'[role=tabpanel]').find(e=>authorTab && e.id===authorTab.getAttribute('aria-controls'));
    const root = panel || heading?.closest('section') || main;
    if (!panel && !heading && !authorTab && !/\b(?:my submissions|my manuscripts|author activity|my articles)\b/i.test(text(main))) return '';
    const reject = el => {
        if (el.closest('nav,aside,footer,[role=navigation]')) return true;
        const section=el.closest('section,[role=tabpanel]');
        if (section && reviewer.test(text(section.querySelector('h1,h2,h3,h4,[role=heading]')))) return true;
        const before=heads.filter(h=>h.compareDocumentPosition(el)&Node.DOCUMENT_POSITION_FOLLOWING)
            .filter(h=>author.test(text(h)) || reviewer.test(text(h))).pop();
        return reviewer.test(text(before));
    };
    const batch=new Map();
    const known=/^(?:under review|in review|under peer review|awaiting [\w -]{2,45}|submitted|accepted(?:\s*\(.+\))?|rejected|declined|withdrawn|with editor|published|in production|decision pending|decision in process|replaced|in revision|(?:major|minor) revision(?:s required)?|revision requested|revisions required|returned to author|peer review|in peer review|final files|submitted for review)$/i;
    const idRe=/\b[A-Z][A-Z0-9]*(?:-[A-Z]+)*-\d{2,}(?:-[\dA-Za-z]+)*(?:\.R\d+)?\b/i;
    // Publishing Portal's My Manuscripts board has one View Submission link
    // per card, with a status heading, ID, title, journal and two date fields.
    const links=find(root,'a,button,[role=link]').filter(e=>/^view submission$/i.test(text(e)) && !reject(e));
    for (const link of links) {
        for(let card=link.parentElement; card && card!==root; card=card.parentElement) {
            if (text(card).length>4000 || links.filter(l=>card.contains(l)).length>1) break;
            const heading=find(card,'h2,h3,h4,h5,[role=heading]')[0];
            if(!heading)continue;
            const status=text(heading);
            if(!status || status.length>72 || /^(?:draft|awaiting submission|under consideration|decision made|preparing to publish)$/i.test(status))break;
            const parts=[];
            const nodes=document.createTreeWalker(card,NodeFilter.SHOW_TEXT);
            for(let n=nodes.nextNode();n;n=nodes.nextNode()) {
                if(!visible(n.parentElement) || n.parentElement.closest('script,style,svg,button,[role=button]'))continue;
                const value=clean(n.textContent);
                if(value)parts.push(value);
            }
            const i=parts.findIndex(p=>p.match(idRe)?.[0]===p);
            const d=parts.findIndex(p=>/^created:?$/i.test(p));
            if(i<0 || d<i+3)continue;
            const number=parts[i],publication=parts[d-1],title=parts.slice(i+1,d-1).join(' ');
            const received=parts.findIndex(p=>/^received:?$/i.test(p));
            const stamp=Date.parse(parts[(received>=0 ? received:d)+1]);
            if(!title || !publication || title.length>1200)break;
            batch.set(number,{number,title,publication,status,overview:null,submittedAt:Number.isFinite(stamp)?stamp/1000:null});
            break;
        }
    }
    function parse(card,cols={}) {
        if(reject(card)) return;
        const pieces=(card.innerText||'').split('\n').flatMap(v=>v.split('\t')).map(clean).filter(Boolean);
        const field = reg => {
            const k=Object.keys(cols).find(k=>reg.test(k));
            if(k) return cols[k];
            const i=pieces.findIndex(v=>reg.test(v));
            return i<0?'':(pieces[i].replace(reg,'').trim() || pieces[i+1] || '');
        };
        const id=field(/^(?:manuscript|article|submission|paper)\s*(?:ID|number|no\.?|#)(?:\s*[:#]\s*|$)/i);
        const number=(id || text(card)).match(idRe)?.[0];
        const status=field(/^(?:(?:article|submission|manuscript|current|paper) )?status(?:\s*:\s*|$)/i) || pieces.find(v=>known.test(v));
        if(!number || !status || status.length>72 || /^draft\b/i.test(status)) return;
        const publication=field(/^(?:journal|publication|venue)(?: name| title)?(?:\s*:\s*|$)/i) ||
            pieces.find(v=>/^(?:IEEE|Proceedings of the IEEE|Journal of|Transactions on)\s/i.test(v)) || '';
        const title=field(/^(?:(?:manuscript|article|paper|submission) )?title(?:\s*:\s*|$)/i) ||
            find(card,'[role=heading],h2,h3,h4,h5,a,[class*="title" i]').map(text)
                .find(v=>v.length>6 && v!==publication && !v.includes(number) && !known.test(v) && !/^(?:view|show|manage|details|more|track)\b/i.test(v)) ||
            pieces.filter(v=>v!==publication && v!==status && !v.includes(number) && v.length>16 && !/^(?:submitted|last updated|authors?|view |submission |status|action|publication)/i.test(v)).sort((a,b)=>b.length-a.length)[0];
        if(!title || title.length>1200 || title===publication) return;
        const date=field(/^(?:received|date submitted|submitted(?: on| date)|submission date|created)(?:\s*:\s*|$)/i);
        const stamp=Date.parse(date.replace(/\s+by\s+.*$/i,''));
        batch.set(number,{number,title,publication,status,overview:null,submittedAt:Number.isFinite(stamp)?stamp/1000:null});
    }
    for(const table of find(root,'table,[role=table],[role=grid]')) {
        const labels=find(table,'thead th,[role=columnheader]').map(text);
        for(const row of find(table,'tr,[role=row]')) {
            const cells=find(row,'td,[role=cell],[role=gridcell]');
            if(cells.length) parse(row,Object.fromEntries(cells.map((c,i)=>[labels[i]||i,text(c)])));
        }
    }
    const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
    for(let node=walker.nextNode();node;node=walker.nextNode()) {
        const number=node.textContent.match(idRe)?.[0];
        if(!number || batch.has(number) || !visible(node.parentElement)) continue;
        for(let card=node.parentElement; card && card!==root;card=card.parentElement) {
            if(text(card).length>3000 || new Set(text(card).match(new RegExp(idRe.source,'gi'))).size>1) break;
            parse(card);
            if(batch.has(number))break;
        }
    }
    if (links.length && batch.size < links.length) return '';
    if (!batch.size) return '';
    const sample=JSON.stringify([...batch.values()]);
    if(state.sample!==sample){state.sample=sample;state.since=Date.now();return '';}
    if(Date.now()-state.since<1200) return '';
    const key=[...batch.keys()].join('|');
    if(state.visited.has(key)) return Date.now()-state.since>12000?'incomplete':'loading-pages';
    for(const [id,row] of batch)state.rows.set(id,row);
    const next=find(root,'button,[role=button],a[rel=next]').find(el=>
        !reject(el) && !el.disabled && !el.closest('[aria-disabled=true],.disabled') &&
        /^(?:(?:go to )?next(?: page)?|(?:show|load) more(?: articles| submissions| manuscripts)?)$/i.test(clean(el.getAttribute('aria-label')||el.title||text(el))) &&
        (el.tagName!=='A' || new URL(el.href,location.href).origin===location.origin));
    if(next){
        if(state.visited.size>=50)return 'incomplete';
        state.visited.add(key);next.click();return 'loading-pages';
    }
    return JSON.stringify([...state.rows.values()]);
})()
