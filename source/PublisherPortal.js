(() => {
  // Public author dashboards only. No login form filling, profile/API access or editorial actions.
  const url = new URL(location.href);
  if (window !== window.top || url.username || url.password || !(
      url.origin === 'https://rp.tandfonline.com' && /^\/dashboard\/?$/.test(url.pathname) ||
      url.origin === 'https://authors.wiley.com' && /^\/dashboard\/?$/.test(url.pathname))) return '';
  const visible = n => !!n?.getClientRects().length && !n.closest('[hidden],[aria-hidden=true]') &&
    getComputedStyle(n).visibility !== 'hidden';
  const find = (n, q) => [...n.querySelectorAll(q)].filter(visible);
  const clean = s => (s || '').replace(/\s+/g,' ').trim();
  const text = n => clean(n?.innerText || n?.textContent);
  const root = find(document,'main,[role=main]')[0] || document.body;
  if (!root) return '';
  const page = text(root);
  if (/too many requests|rate limit exceeded|访问过于频繁/i.test(page)) return 'rate-limited';
  if (!page || find(document,'input[type=password],input[autocomplete=one-time-code],[aria-busy=true],[role=progressbar]').length ||
      /^(?:sign in|log in|your session has expired|请登录)/i.test(page)) return '';
  const blocked = 'nav,footer,aside,[role=navigation],[role=dialog],[data-role=reviewer],[data-role=editor],#reviewer,#editor';
  const eligible = n => !n.closest(blocked) && !/\b(?:reviewer|editor) (?:tasks|dashboard|assignments)\b/i.test(
    text(n.closest('section')?.querySelector('h1,h2,h3')));
  if (find(root,'h1,[role=tab][aria-selected=true]').some(el=>/^(?:reviewer|editor)(?:\s|$)/i.test(text(el)))) return '';
  // A filtered or paged view is not proof of a complete list.
  if (find(root,'select').some(el=>/filter by journal|journal filter|^journal$/i.test(el.getAttribute('aria-label')||el.name) &&
      el.value && !/^(?:all(?: journals)?|全部期刊)$/i.test(text(el.selectedOptions[0])))) return 'incomplete';
  const more = find(root,'button').find(n=>!n.form && eligible(n) && !n.disabled &&
    n.getAttribute('aria-disabled')!=='true' && /^(?:load|show) more (?:articles|submissions|manuscripts)$/i.test(text(n)));
  if (more) {
    const marker=Symbol.for('PaperDeck.publisher.more');
    const progress=window[marker] || {size:0,count:0};
    if(progress.count>=30)return 'incomplete';
    if(page.length>progress.size){
      window[marker]={size:page.length,count:progress.count+1};
      more.click();
    }
    return '';
  }
  if (find(root,'input[type=search],input[placeholder*="search" i]').some(el=>el.value.trim()) ||
      find(root,'a[rel=next],button,a,[role=button]').some(el=>!el.disabled && !el.closest('[aria-disabled=true],.disabled') &&
        /^(?:next(?: page)?|(?:load|show|view) more(?: articles| manuscripts| submissions)?|下一页|加载更多)$/i.test(el.getAttribute('aria-label') || text(el)))) return 'incomplete';

  const labels = {
    title: /^(?:(?:article|manuscript|submission|paper) )?title$|^稿件标题$|^标题$/i,
    publication: /^(?:journal(?: name| title)?|publication(?: title)?|submitted to|期刊(?:名称)?)$/i,
    number: /^(?:(?:article|manuscript|submission|paper)\s*)?(?:id|number|no\.?|#)$|^稿件编号$|^稿号$/i,
    status: /^(?:(?:current|article|submission|manuscript|peer review) )?status$|^state$|^(?:稿件)?状态$/i,
    date: /^(?:submitted(?: on| date| at)?|(?:original |initial )?submission date|date (?:of submission|submitted)|投稿日期)$/i
  };
  const key = s => Object.keys(labels).find(k=>labels[k].test(clean(s).replace(/[:：]$/,'')));
  const selectors = {
    title:'[class*="articleTitle" i],[class*="manuscriptTitle" i],[data-testid*="article-title"],[data-testid*="manuscript-title"],[class*="article-title"],[class*="manuscript-title"],.title,h2,h3,h4,h5,a[href*="/article/"],a[href*="/submission/"]',
    publication:'[class*="journalName" i],[class*="journalTitle" i],[data-testid*="journal"],[class*="journal-name"],[class*="journal-title"],.journal,a[href*="/journal/"]',
    status:'[class*="submissionStatus" i],[class*="articleStatus" i],[data-testid*="status"],[class*="-status"],.status',
    number:'[data-testid*="manuscript-id"],[class*="manuscript-id"],[class*="submission-id"]',
    date:'[data-testid*="submission-date"],.submission-date'
  };
  const statusLine = /^(?:(?:article|manuscript|submission) )?(?:under (?:peer |editorial |initial )?(?:review|consideration)|in (?:screening|revision|(?:peer )?review)|replaced|peer review|with (?:the )?editor|awaiting |editor(?:ial)? (?:assignment|assigned|assessment|review|decision|invited)|review(?:er)?s? (?:invited|assigned|received|complete)|out for review|initial checks?|technical check|quality check|submission (?:in progress|complete)|submitted|received|resubmitted|revision|minor revision|major revision|revis(?:e|ed)|decision |action required|accepted|published|in production|rejected|declined|withdrawn|desk reject|draft|incomplete|not accepted|已投稿|审稿中|已录用|已拒稿|已撤稿)/i;
  const rows = new Map();
  let incomplete=false, skipped=0;
  function add(fields) {
    let {title,publication,number,status,date}=fields;
    if (/^(?:draft|incomplete|submission (?:not complete|in progress)|unsubmitted|草稿)/i.test(status||'')) { skipped++; return; }
    if (!title || !status || !publication || title===status || title===publication ||
        /^(?:loading|unknown|[-–—]+|n\/?a)$/i.test(status)) { incomplete=true;return; }
    if (!number || /^(?:pending|not assigned|[-–—]+|n\/?a)$/i.test(number)) number='pending:'+title;
    const id=JSON.stringify([publication,number]);
    const row={title,publication,number,status};
    // Do not infer submission dates from "updated" or ambiguous numeric dates.
    if(date && !/^\d{1,2}[/.-]\d{1,2}[/.-]/.test(date)){
      const seconds=Date.parse(date)/1000;
      if(Number.isFinite(seconds))row.submittedAt=seconds;
    }
    if(rows.has(id) && JSON.stringify(rows.get(id))!==JSON.stringify(row)) incomplete=true;
    rows.set(id,row);
  }
  for(const table of find(root,'table,[role=table],[role=grid]').filter(eligible)){
    const header=find(table,'tr,[role=row]').find(r=>r.querySelector('th,[role=columnheader]'));
    if(!header)continue;
    const fields=find(header,'th,td,[role=columnheader]').map(c=>key(text(c)));
    if(!fields.includes('title') || !fields.includes('status'))continue;
    for(const tr of find(table,'tr,[role=row]').filter(eligible)){
      if(tr===header)continue;
      const cells=find(tr,'td,th,[role=cell],[role=gridcell]');
      if(!cells.length || cells.length===1 && /no (?:articles|submissions|manuscripts)/i.test(text(tr)))continue;
      const data={};
      fields.forEach((k,i)=>{
        if(!k||!cells[i])return;
        data[k]=text(cells[i]);
        if(k==='title'){
          const title=find(cells[i],'a,h2,h3,h4,h5')[0];
          if(title && text(title))data.title=text(title);
        }
      });
      add(data);
    }
  }
  const cardSelector='article,[class~="articleCard"],[class~="submissionCard"],[class~="manuscriptCard"],[data-manuscript-id],[data-submission-id],[data-article-id],[data-testid="submission"],[data-testid="article"],[class*="article-card"],[class*="submission-card"],[class*="manuscript-card"]';
  const lines = n => n.innerText.split(/[\n\t]+/).map(clean).filter(Boolean);
  const cards = new Set(find(root,cardSelector).filter(n=>eligible(n)&&!n.closest('table,[role=table],[role=grid]')));
  // Some dashboards render unlabelled divs. Stop at the nearest single-paper group.
  for (const heading of find(root,selectors.title).filter(eligible)) {
    if(heading.closest(cardSelector+',table,[role=table],[role=grid]'))continue;
    for(let el=heading.parentElement;el && el!==root;el=el.parentElement) {
      if(find(el,'h2,h3,h4,h5').length>1)break;
      const parts=lines(el);
      if((parts.some(s=>statusLine.test(s)||/status[:：]/i.test(s)) || el.querySelector(selectors.status)) &&
          (el.querySelector(selectors.publication)||parts.some(s=>/^(?:journal|submitted to|manuscript id|期刊)/i.test(s)))){
        cards.add(el);break;
      }
    }
  }
  for(const card of cards) {
    if ([...cards].some(parent=>parent!==card && parent.contains(card)))continue;
    const parts=lines(card), data={};
    for(const [i,line] of parts.entries()){
      const m=line.match(/^([^:：]+)[:：]\s*(.*)$/) ||
        line.match(/^((?:manuscript|article|submission)\s*(?:id|number|no\.?|#)|submitted on|submitted to|submission date)\s+(.+)$/i);
      const k=key(m?m[1]:line);
      if(!k || data[k] || !m && /^submitted$/i.test(line))continue;
      const value=m?.[2]||parts[i+1];
      if(value && !key(value))data[k]=value;
    }
    for(const [k,q] of Object.entries(selectors)) {
      const value=find(card,q).map(text).find(t=>!key(t) && (k!=='title' || !statusLine.test(t) && !/^(?:journal|manuscript id|submission id|submission status)\s*:/i.test(t)));
      if(!data[k] && value)data[k]=value;
    }
    const attr=(...keys)=>keys.map(k=>clean(card.getAttribute('data-'+k))).find(Boolean);
    data.title=attr('article-title','manuscript-title','submission-title','title')||data.title;
    data.publication=attr('journal','journal-name','journal-title')||data.publication;
    data.number=data.number||attr('manuscript-id','submission-id','article-id');
    data.status=attr('status','submission-status')||data.status||parts.find(s=>s!==data.title&&statusLine.test(s)&&!/^submitted (?:on|to)\b/i.test(s));
    data.date=attr('submission-date')||data.date;
    if(data.number || data.status || data.publication)add(data);
  }
  const total=page.match(/\bshowing\s+(?:\d+\s*[-–]\s*\d+\s+(?:of|\/)\s*)?(\d+)\s+(?:articles?|submissions?|manuscripts?)\b/i)
    || page.match(/\b(?:my |your )?(?:submissions|articles|manuscripts)\s*\((\d+)\)/i)
    || page.match(/\b\d+\s*[-–]\s*\d+\s+of\s+(\d+)\b/i);
  if(incomplete || total && +total[1]>rows.size+skipped)return 'incomplete';
  if(!rows.size && !/\bno (?:submitted |current |active )?(?:articles|submissions|manuscripts)(?: yet| found)?\b|showing 0 articles|暂无投稿/i.test(page))return '';
  return JSON.stringify([...rows.values()].sort((a,b)=>(b.submittedAt||0)-(a.submittedAt||0)));
})()
