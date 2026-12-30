(() => {
  // Public author dashboards only. No login form filling, profile/API access or editorial actions.
  const url = new URL(location.href);
  const scholar = url.origin==='https://mc.manuscriptcentral.com' &&
    /^\/[a-z0-9][a-z0-9_-]{0,63}\/?$/i.test(url.pathname);
  const bmj = url.origin==='https://whereismypaper.bmj.com' &&
    /^\/manuscript-details(?:\/[a-z0-9][a-z0-9._-]{1,79})?\/?$/i.test(url.pathname);
  const frontiers = url.origin === 'https://www.frontiersin.org' &&
    /^\/my-frontiers(?:\/(?:overview|(?:my-)?submissions))?\/?$/.test(url.pathname);
  if (window !== window.top || url.username || url.password || !(
      scholar || bmj || frontiers || url.origin === 'https://rp.tandfonline.com' && /^\/dashboard\/?$/.test(url.pathname) ||
      url.origin === 'https://authors.wiley.com' && /^\/dashboard\/?$/.test(url.pathname))) return '';
  const visible = n => !!n?.getClientRects().length && !n.closest('[hidden],[aria-hidden=true]') &&
    getComputedStyle(n).visibility !== 'hidden';
  const find = (n, q) => [...n.querySelectorAll(q)].filter(visible);
  const clean = s => (s || '').replace(/\s+/g,' ').trim();
  const text = n => clean(n?.innerText || n?.textContent);
  let root = find(document,'main,[role=main]')[0] || document.body;
  if (!root) return '';
  let page = text(root);
  if (/too many requests|rate limit exceeded|访问过于频繁/i.test(page)) return 'rate-limited';
  if(scholar && find(document,'input[type=password],input[autocomplete=one-time-code]').length)return 'not-list';
  if (!page || find(document,'input[type=password],input[autocomplete=one-time-code],[aria-busy=true],[role=progressbar]').length ||
      /^(?:sign in|log in|your session has expired|请登录)/i.test(page)) return '';
  if (scholar) {
    // ScholarOne is journal-scoped. Never read reviewer/editor work queues or
    // carry session parameters into identifiers, links or background jobs.
    const site=url.pathname.split('/')[1].toLowerCase();
    if (typeof scholarOneSite!=='string' || scholarOneSite!==site) return 'wrong-site';
    const label=s=>clean(s).toLowerCase().replace(/[:：*↑↓]+$/,'').trim();
    const headings=find(root,'h1,h2,h3,h4,h5,h6,[role=heading],caption,.pageTitle,.sectionTitle,legend');
    const author=/^(?:author (?:dashboard|cent(?:er|re)|main menu)|作者(?:中心|工作台|控制台))\b/i;
    const submitted=/^(?:\d+\s+)?(?:submitted manuscripts|manuscripts submitted|已提交稿件|已投稿件)(?:\s*\(\d+\))?$/i;
    const lines=(document.body.innerText||'').split(/\n/).map(clean);
    const context=[...headings.map(text),...lines.filter(l=>l.length<80)];
    if (headings.some(h=>/^(?:reviewer|editor|admin(?:istrator)?) (?:dashboard|cent(?:er|re)|main menu|assignment)/i.test(text(h))))return 'wrong-role';
    const isAuthor=context.some(s=>author.test(s)||/^作者(?:中心|工作台|控制台)$/.test(s));
    const isList=context.some(s=>submitted.test(s))||find(root,'a').some(a=>submitted.test(text(a)));
    const names={bmj:'The BMJ',bmjopen:'BMJ Open',bmjcasereports:'BMJ Case Reports',
      heart:'Heart',thorax:'Thorax',gut:'Gut'};
    const publication=Object.hasOwn(names,site)?names[site]:
      (text(find(document,'.journalName,#journalName,[data-testid="journal-name"]')[0]).slice(0,120) || site);
    // Only navigate a known, already connected journal in a background job.
    // Follow at most one of each read-only dashboard link, never submit a form.
    const navigate=(pattern,step)=>{
      if(typeof scholarOneRun!=='string'||!scholarOneRun)return false;
      const link=find(document,'a').find(a=>pattern.test(text(a)) && !a.target &&
        (!a.href || a.protocol==='javascript:' || (a.origin===url.origin && a.pathname===url.pathname)));
      if(!link)return false;
      try{
        const key='PaperDeck.S1.'+site+'.'+step;
        if(sessionStorage.getItem(key)===scholarOneRun)return false;
        sessionStorage.setItem(key,scholarOneRun);
      }catch{return false;}
      link.click();return true;
    };
    if(!isAuthor || !isList){
      if(navigate(isAuthor?submitted:/^(author|author center|作者)$/i,isAuthor?'submitted':'author'))return '';
      return 'not-list';
    }
    const columns={
      number:/^(?:(?:manuscript|paper|submission|ms)\s*)?(?:id|number|no\.?|#|稿件编号|稿号)$/i,
      title:/^(?:(?:manuscript|paper|submission) )?title$|^标题$/i,
      status:/^(?:(?:manuscript|paper|submission|current) )?status$|^(?:稿件)?状态$/i,
      sent:/^(?:date submitted|submitted(?: (?:date|on))?|submission date|提交日期)$/i,
      updated:/^(?:status date|last (?:update[d]?|modified)(?: on)?|updated(?: on)?|status updated(?: on)?|更新时间|更新日期)$/i,
      invited:/^(?:reviews? invited|reviewers? invited|invitations? sent|review invitations? sent|发出评审邀请|邀请审稿人)$/i,
      accepted:/^(?:reviews? accepted|reviewers? (?:agreed|accepted)|(?:review )?invitations? accepted|接受评审邀请)$/i,
      completed:/^(?:reviews? (?:completed|received)|completed reviews|reviewers? completed|评审完成|完成评审)$/i,
      revision:/^(?:revision(?: (?:number|no\.?|#))?|修订版本)$/i,
      round:/^(?:review round|round of review|审稿轮次)$/i
    };
    const day=value=>{
      const raw=clean(value).replace(/[T ]\d{1,2}:\d{2}(?::\d{2})?(?: ?(?:AM|PM|UTC|GMT|Z|[+-]\d\d:\d\d))?$/i,'');
      const iso=raw.match(/^(\d{4})[-年/](\d{1,2})[-月/](\d{1,2})日?$/);
      const month=raw.match(/^(\d{1,2})[ -]([a-z]{3,9})[ -](\d{4})$/i);
      const us=raw.match(/^([a-z]{3,9}) (\d{1,2}),? (\d{4})$/i);
      if(!iso&&!month&&!us)return;
      const m=iso?+iso[2]:1+'jan feb mar apr may jun jul aug sep oct nov dec'.split(' ').indexOf((month?.[2]||us[1]).slice(0,3).toLowerCase());
      const d=+(iso?.[3]||month?.[1]||us[2]),y=+(iso?.[1]||month?.[3]||us[3]);
      const t=new Date(Date.UTC(y,m-1,d));
      if(t.getUTCFullYear()===y && t.getUTCMonth()===m-1 && t.getUTCDate()===d)return t.toISOString().slice(0,10);
    };
    const stamp=value=>{
      const date=day(value);
      const clock=value.match(/[T ]((?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?(?: ?(?:AM|PM|UTC|GMT|Z|[+-]\d\d:\d\d))?)$/i);
      return date&&clock?date+' '+clock[1]:date;
    };
    const rows=new Map();
    for(const table of find(root,'table')){
      const trs=[...table.rows].filter(visible);
      const index={};
      const start=trs.findIndex(tr=>{
        const keys=[...tr.cells].map(c=>label(text(c)));
        for(const [key,re] of Object.entries(columns))index[key]=keys.findIndex(k=>re.test(k));
        return index.number>=0 && index.status>=0 && index.title>=0;
      });
      if(start<0)continue;
      const section=table.caption || headings.filter(h=>h.compareDocumentPosition(table)&4).at(-1);
      if(section && /(?:draft|unsubmitted|decision|reviewer|withdrawn|revision in progress|invitations?)/i.test(text(section)))continue;
      for(const tr of trs.slice(start+1)){
        const at=k=>tr.cells[index[k]],val=k=>text(at(k));
        if(!text(tr)||tr.querySelector('th')&&val('number')==='ID')continue;
        if(tr.cells.length===1 && /^(?:page |showing |next|previous|页码)/i.test(text(tr)))continue;
        const parts=c=>(c?.innerText||'').split(/[\n\t]+/).map(clean).filter(Boolean);
        const number=(parts(at('number'))[0]||'').replace(/^#\s*/,'');
        const fields={};
        const status=parts(at('status')).filter(line=>{
          if(/^(?:(?:adm|ae|eic|me|ed|se|editor|associate editor|handling editor)\s*:|contact journal|contact editorial office)/i.test(line))return false;
          const match=line.match(/^(.+?)\s*[:：]\s*(.+)$/);
          if(match) for(const [k,re] of Object.entries(columns)){
            if(k!=='status' && re.test(label(match[1]))){fields[k]=match[2];return false;}
          }
          return true;
        }).join(' ').replace(/^(?:current )?status\s*[:：]\s*/i,'');
        const title=parts(at('title')).filter(v=>!/^(?:view submission|view proof|view pdf|contact journal|view manuscript|view details)$/i.test(v)).join(' ');
        if(!/^(?=.*\d)[a-z0-9][a-z0-9._/-]{0,79}$/i.test(number) || !title || !status || status.length>150 ||
           /^(?:unknown|loading|draft|unsubmitted|not submitted|n\/a|-)\s*$/i.test(status))return 'incomplete';
        const get=k=>val(k)||fields[k]||'';
        const suffix=number.match(/([._-]|\d)R(\d{1,3})$/i);
        const rev=suffix?.[2]||get('revision').match(/^R?(\d{1,3})$/i)?.[1];
        const round=get('round').match(/^(?:round\s*|R)?([1-9]\d{0,2})$/i)?.[1];
        const data={scholarSite:site,publication,number,title,status};
        if(+rev>0)data.revision='R'+(+rev);
        if(round)data.reviewRound=round;
        const sent=day(get('sent'));
        if(sent)data.submittedAt=Date.parse(sent)/1000;
        data.statusUpdatedOn=stamp(get('updated'));
        for(const k of ['invited','accepted','completed']){
          const count=get(k).replace(/\s/g,'').replace('＋','+');
          if(/^\d{1,8}\+?$/.test(count))data['reviews'+k[0].toUpperCase()+k.slice(1)]=count;
        }
        const key=number.replace(/[._-]R\d{1,3}$/i,'').replace(/(\d)R\d{1,3}$/i,'$1').toLowerCase();
        const old=rows.get(key);
        if(old && old.revision===data.revision && (old.title!==title||old.status!==status))return 'incomplete';
        if(!old||Number(old.revision?.slice(1)||0)<Number(rev||0))rows.set(key,data);
      }
    }
    if(!rows.size && navigate(submitted,'submitted'))return '';
    return rows.size?JSON.stringify([...rows.values()]):'not-list';
  }
  // BMJ Where Is My Paper? uses distinct views for ORCID history and an
  // individual ID. Only read the rendered article data, never session values.
  if (bmj) {
    const article=url.pathname.split('/')[2];
    const fields=(node,label,value)=>{
      const map=new Map();
      for(const key of find(node,label)){
        const k=text(key).replace(/[:：]$/,'').toLowerCase();
        const v=find(key.parentElement,value)[0];
        if(k && v)map.set(k,text(v));
      }
      return map;
    };
    const validID=n=>/^(?=.{3,80}$)[a-z0-9]+(?:[-._][a-z0-9]+)+$/i.test(n||'') && /\d/.test(n);
    const make=(number,title,publication,status,day)=>{
      if(!validID(number) || !status || /^(?:-|unknown|n\/a|loading|draft|not submitted)\b/i.test(status))return null;
      if(!article && (!title || !publication))return null;
      const row={title:title||number,number,publication:publication||'BMJ',status};
      if(article)row.bmjDirect=true;
      // A history card's date is a status change, not the submission date.
      if(day && /^(?:\d{4}-\d\d-\d\d|\d{1,2}[ -][a-z]{3,9}[ -]\d{4}|[a-z]{3,9} \d{1,2},? \d{4})$/i.test(day)){
        const parsed=Date.parse(day+' UTC');
        if(Number.isFinite(parsed))row.submittedAt=parsed/1000;
      }
      return row;
    };
    if(article){
      if(!validID(article))return '';
      const box=find(root,'.manuscriptDetailsContainer')[0]||root;
      const map=fields(box,'.detailLabel','.detailValue');
      const id=map.get('manuscript id')||text(find(root,'#msId')[0]);
      if(!id)return '';
      if(id.toLowerCase()!==article.toLowerCase())return 'incomplete';
      const stage=map.get('status')||text(find(box,'.timeline-status-title.latest')[0]);
      const row=make(id,text(find(root,'#msTitle')[0]),map.get('journal'),stage,map.get('submission date'));
      return row?JSON.stringify([row]):'';
    }
    if(find(root,'.loginrequiredTitle').length)return 'signin';
    if(find(root,'input[type=search],input[placeholder*="search" i]').some(el=>el.value.trim()) ||
       find(root,'[aria-label^="Remove filter"],.filterModalContainer input:checked').length)return 'incomplete';
    const cards=find(root,'.articleListItems .cards');
    if(!cards.length)return '';
    const part=[];
    for(const card of cards){
      const map=fields(card,'.cards-title','.cards-details');
      // The status caption is a timestamp in the actual history template.
      const status=map.get('status')||map.get('article status')||
        text(find(card,'.cards-item .cards-details').find(n=>
          !/^(manuscript id|manuscript title|journal)[:：]?$/i.test(text(n.parentElement.querySelector('.cards-title')))));
      const row=make(map.get('manuscript id'),map.get('manuscript title'),map.get('journal'),status);
      if(!row)return 'incomplete';
      part.push(row);
    }
    const paging=find(root,'.pagination-articles')[0];
    if(!paging)return JSON.stringify(part);
    const range=text(paging).match(/(\d+)\s*[-–]\s*(\d+)\s*of\s*(\d+)/i);
    if(!range)return 'incomplete';
    const [,first,end,total]=range.map(Number);
    if(first<1 || end>total || total>5000 || end-first+1!==part.length)return 'incomplete';
    // A single run may span several React renders. Never merge a changed page
    // count, a repeated article, or a page opened halfway through the list.
    const token=Symbol.for('PaperDeck.bmj.history'), job=typeof bmjJob==='string'?bmjJob:'current';
    if(window[token]?.job!==job)window[token]={job,rows:[],total};
    const state=window[token];
    if(state.total!==total)return 'incomplete';
    if(state.last===first){
      if(state.signature!==JSON.stringify(part))return 'incomplete';
      return end===total ? JSON.stringify(state.rows) : '';
    }
    if(first!==state.rows.length+1)return 'incomplete';
    state.rows.push(...part);
    state.last=first;state.signature=JSON.stringify(part);
    if(new Set(state.rows.map(row=>row.number.toLowerCase())).size!==state.rows.length)return 'incomplete';
    if(end===total)return JSON.stringify(state.rows);
    const next=find(root,'.pagination .next a,button,[role=button]').find(el=>!el.form && !el.disabled && !el.hasAttribute('href') &&
       el.getAttribute('aria-disabled')!=='true' && /^(?:next|next page|go to next page)$/i.test(el.getAttribute('aria-label')||text(el)));
    if(!next)return 'incomplete';
    next.click();
    return '';
  }
  // My Frontiers combines author, reviewer and editor work. Never read the overview
  // or change roles. Follow only the site's own My Submissions navigation.
  if (frontiers) {
    const label = n => text(n).replace(/\s*(?:\(\d+\)|\d+)\s*$/, '').trim();
    const selected = n => n.matches('[aria-selected=true],[aria-current=page],[aria-current=true],.active,.selected,.router-link-active') ||
      !!n.closest('li.active,li.selected');
    const controls = find(document,'a,button,[role=tab]').filter(n=>!n.closest('form,[role=dialog]'));
    const author = n => /^my submissions$/i.test(label(n));
    const tab = controls.find(n=>author(n)&&selected(n)) || controls.find(author);
    const onList = /\/(?:my-)?submissions\/?$/.test(url.pathname);
    const heading = find(root,'h1,h2,[role=heading]').find(author);
    const other = n => /^(?:my )?(?:review assignments|editorial assignments|reviewer|editor|inbox|invoices|research topics)\b/i.test(label(n));
    if (controls.some(n=>selected(n)&&other(n)) || find(root,'h1').some(other)) return '';
    if (!onList && !(tab && selected(tab)) && (!heading || tab && !heading.closest('section,[role=tabpanel],[data-my-submissions]'))) {
      if (!tab || tab.disabled || tab.getAttribute('aria-disabled')==='true') return '';
      if (tab.tagName==='A') {
        const target=new URL(tab.href,url);
        if (target.origin!==url.origin || target.username || target.password || !/^\/my-frontiers(?:\/|$)/.test(target.pathname) ||
            tab.target && tab.target!=='_self') return '';
      }
      const clicked=Symbol.for('PaperDeck.frontiers.openSubmissions');
      if(!window[clicked]){window[clicked]=true;tab.click();}
      return '';
    }
    const scope=tab?.getAttribute('aria-controls');
    const panel=scope && document.getElementById(scope);
    if (panel && !visible(panel))return '';
    if (panel) root=panel;
    else if (heading && !onList && !selected(tab||heading)) {
      const section=heading.closest('section,[role=tabpanel],[data-my-submissions]');
      if(!section && heading.tagName!=='H1')return '';
      root=section||root;
    }
    page=text(root);
    if(!page || /^(?:loading|please wait)\b/i.test(page))return '';
    // A status filter may show only drafts, accepted papers or active papers.
    // Prefer the unfiltered author tab. A missing paper never erases a saved one.
    const all=find(root,'[role=tab],button').find(n=>!n.closest('form,article,aside') &&
      /^(?:all submissions|all manuscripts)$/i.test(label(n)) && !n.disabled);
    if(all && !selected(all) && all.getAttribute('aria-selected')==='false'){
      const marker=Symbol.for('PaperDeck.frontiers.allSubmissions');
      if(!window[marker]){window[marker]=true;all.click();}
      return '';
    }
  }
  const blocked = 'nav,footer,aside,[role=navigation],[role=dialog],[data-role=reviewer],[data-role=editor],#reviewer,#editor';
  const eligible = n => !n.closest(blocked) && !(frontiers && (n.closest('[data-role=draft],[data-role=review],[data-role=editing]') ||
    /^(?:my )?(?:review assignments|editorial assignments|in preparation|reviewer tasks|editor tasks)\b/i.test(
      text(n.closest('section')?.querySelector('h1,h2,h3'))))) && !/\b(?:reviewer|editor) (?:tasks|dashboard|assignments)\b/i.test(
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
    status: /^(?:(?:current|article|submission|manuscript|peer review) )?(?:status|stage)$|^state$|^(?:稿件)?状态$/i,
    date: /^(?:submitted(?: on| date| at)?|submission on|(?:original |initial )?submission date|date (?:of submission|submitted)|投稿日期)$/i
  };
  const key = s => Object.keys(labels).find(k=>labels[k].test(clean(s).replace(/[:：]$/,'')));
  const selectors = {
    title:'[data-testid="submission-title"],.submission-title,.manuscript__title,.article__title,[class*="articleTitle" i],[class*="manuscriptTitle" i],[data-testid*="article-title"],[data-testid*="manuscript-title"],[class*="article-title"],[class*="manuscript-title"],.title,h2,h3,h4,h5,a[href*="/article/"],a[href*="/submission/"]',
    publication:'.manuscript__journal,.article__journal,[class*="journalName" i],[class*="journalTitle" i],[data-testid*="journal"],[class*="journal-name"],[class*="journal-title"],.journal,a[href*="/journal/"]',
    status:'.current-stage,.manuscript__status,.article__status,[data-testid="stage"],[aria-current=step],[class*="submissionStatus" i],[class*="articleStatus" i],[data-testid*="status"],[class*="-status"],.status',
    number:'[data-testid*="manuscript-id"],[class*="manuscript-id"],[class*="submission-id"]',
    date:'[data-testid*="submission-date"],.submission-date'
  };
  const frontiersPhase = /^(?:in preparation|initial validation|editorial assignment|independent review|interactive review|review finali[sz]ed|final validation|provisional acceptance|accepted(?: for publication)?|production|published|rejected|withdrawn|submitted|revision requested)$/i;
  const statusLine = /^(?:(?:article|manuscript|submission) )?(?:under (?:peer |editorial |initial )?(?:review|consideration)|in (?:screening|revision|(?:peer )?review)|replaced|peer review|with (?:the )?editor|awaiting |editor(?:ial)? (?:assignment|assigned|assessment|review|decision|invited)|review(?:er)?s? (?:invited|assigned|received|complete)|out for review|initial checks?|technical check|quality check|submission (?:in progress|complete)|submitted|received|resubmitted|revision|minor revision|major revision|revis(?:e|ed)|decision |action required|accepted|published|in production|rejected|declined|withdrawn|desk reject|draft|incomplete|not accepted|已投稿|审稿中|已录用|已拒稿|已撤稿)/i;
  const rows = new Map();
  let incomplete=false, skipped=0;
  function add(fields) {
    let {title,publication,number,status,date}=fields;
    if(frontiers) {
      if (/^(in preparation|draft|not submitted|unsubmitted)\b/i.test(status||'')) { skipped++;return; }
      if (/^production$/i.test(status||''))status='In Production';
      if (number)number=number.replace(/^(?:(?:manuscript|article|submission)\s*(?:id|no\.?|number)\s*[:#]?\s*|#\s*)/i,'');
    }
    if (/^(?:draft|incomplete|submission (?:not complete|in progress)|unsubmitted|草稿)/i.test(status||'')) { skipped++; return; }
    if (!title || !status || !publication || title===status || title===publication ||
        /^(?:loading|unknown|[-–—]+|n\/?a)$/i.test(status)) { incomplete=true;return; }
    if (!number || /^(?:pending|not assigned|[-–—]+|n\/?a)$/i.test(number)) number='pending:'+title;
    const id=JSON.stringify([publication,number]);
    const row={title,publication,number,status};
    // Do not infer submission dates from "updated" or ambiguous numeric dates.
    if(date && !/^\d{1,2}[/.-]\d{1,2}[/.-]/.test(date)){
      // Treat a calendar day as UTC before the portable clients format it as YYYY-MM-DD.
      const dayOnly=frontiers && /^(?:\d{1,2}\s+[a-z]+|[a-z]+\s+\d{1,2},?)\s+\d{4}$/i.test(date);
      const seconds=Date.parse(dayOnly ? date+' UTC' : date)/1000;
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
  const cardSelector=(frontiers ? '.manuscript,.submission,.manuscript-item,.submission-item,.article-item,.submission-list-item,[data-testid="manuscript"],' : '')+'article,[class~="articleCard"],[class~="submissionCard"],[class~="manuscriptCard"],[data-manuscript-id],[data-submission-id],[data-article-id],[data-testid="submission"],[data-testid="article"],[class*="article-card"],[class*="submission-card"],[class*="manuscript-card"]';
  const lines = n => n.innerText.split(/[\n\t]+/).map(clean).filter(Boolean);
  const cards = new Set(find(root,cardSelector).filter(n=>eligible(n)&&!n.closest('table,[role=table],[role=grid]')));
  // Some dashboards render unlabelled divs. Stop at the nearest single-paper group.
  for (const heading of find(root,selectors.title).filter(eligible)) {
    if(heading.closest(cardSelector+',table,[role=table],[role=grid]'))continue;
    for(let el=heading.parentElement;el && el!==root;el=el.parentElement) {
      if(find(el,'h2,h3,h4,h5').length>1)break;
      const parts=lines(el);
      if((parts.some(s=>statusLine.test(s)||frontiers&&frontiersPhase.test(s)||/status[:：]/i.test(s)) || el.querySelector(selectors.status)) &&
          (el.querySelector(selectors.publication)||parts.some(s=>/^(?:journal|submitted to|manuscript id|期刊)/i.test(s)))){
        cards.add(el);break;
      }
    }
  }
  for(const card of cards) {
    if ([...cards].some(parent=>parent!==card && parent.contains(card)))continue;
    const parts=lines(card), data={};
    if(frontiers && parts.some(s=>/^(?:continue submission|review assignment|accept invitation|submit my review)$/i.test(s))){skipped++;continue;}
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
    if(frontiers){
      // A timeline can contain every stage, including the draft and final decision.
      // Never interpret a completed or future step as the current status.
      const stage=find(card,'[aria-current=step],.current-stage,.stage.active,.step.active,[data-testid=current-stage]')[0];
      const phases=parts.filter(s=>frontiersPhase.test(s));
      if(stage)data.status=text(stage).replace(/^\d+\s*[.)-]?\s*/, '');
      else if(!data.status && phases.length===1)data.status=phases[0];
      else if(phases.length>1 && !attr('status','submission-status') && !parts.some(s=>/^(?:(?:current|manuscript) )?(?:stage|status)\b/i.test(s)) && !find(card,'.status,.manuscript__status,.article__status,[data-testid=status]').length){
        incomplete=true;continue;
      }
      data.publication ||= parts.find(s=>/^Frontiers in .+/i.test(s) && s!==data.title);
      if(!data.number && parts.some(s=>/^#\d+$/.test(s)))data.number=parts.find(s=>/^#\d+$/.test(s)).slice(1);
      if(data.title && frontiersPhase.test(data.title))data.title=undefined;
    }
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
