'use strict';
(()=>{
 const post=(cmd,detail={})=>window.webkit?.messageHandlers?.deck?.postMessage({cmd,...detail});
 const textSize=phoneTextSize(report);
 const refresh=button('↻ 刷新',()=>post('refresh'),'subtle');
 refresh.id='sync-all';$('more').before(refresh);
 const status=E('section','','sync-status');
 status.setAttribute('aria-label','各平台刷新状态');
 // On iOS both header buttons call the same native refresh command.
 $('connections').remove();
 $('foot').replaceWith(status);
 // Allow for a third source, enlarged text, and actions after login failures.
 new ResizeObserver(()=>{
   document.documentElement.style.setProperty('--sync-height',status.offsetHeight+'px');
 }).observe(status);
 // A damaged status cache must never disable the dashboard or its native bridge.
 const baseSources=Deck.sources.slice(0,-1), sources=[...baseSources];
 const aliases={};
 const provider=k=>k.split('~')[0];
 window.profileChoices=groups=>{
   sources.splice(baseSources.length);
   for(const [site,items] of Object.entries(groups)){
     for(const item of items){
       aliases[item.key]=items.length>1?site+' · '+item.label:site;
       if(item.key!==site)sources.push(item.key);
     }
   }
   localStorage.setItem('paperdeck.groups',JSON.stringify(groups));
   accountFilters(groups);
   report();
 };
 const sync={};
 try{
   const saved=JSON.parse(localStorage.getItem('paperdeck.sync')||'{}');
   for(const name of Object.keys(saved)){
     if(!sources.includes(name)&&!/^(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|Frontiers)~[a-f0-9]{32}$/.test(name))continue;
     const row=saved[name];
     if(typeof row?.msg!=='string'||typeof row.ok!=='boolean')continue;
     const time=Number.isFinite(row.time)&&row.time>0&&row.time<=8640000000000000?row.time:undefined;
     sync[name]={msg:row.msg,ok:row.ok,time};
   }
 }catch{}
 const accounts=()=>post('accounts');
 const coverage=E('div','','author-coverage');
 $('roles').after(coverage);
 function report(){
   const papers=Deck.describe(records,author).filter(p=>p.active), counts=new Map();
   for(const p of papers){const name=Deck.journalLabel(p);counts.set(name,(counts.get(name)||0)+1)}
   const venues=[...counts].sort((a,b)=>b[1]-a[1]).slice(0,5).map(([v,n])=>v.slice(0,40)+' ×'+n);
   const pending=papers.filter(p=>p.source==='IEEE'&&!p.role&&(p.partial||!p.authors.some(Boolean))).length;
   coverage.textContent=!author&&papers.length?'请在设置中填写跟踪姓名':pending?'IEEE 还有 '+pending+' 篇待核对作者身份':'';
   coverage.hidden=!coverage.textContent;
   const updated={},health={};
   const withPapers=new Set(papers.map(p=>p.source)),rows=[];
   for(const name of sources){
     const row=sync[name];
     if(!withPapers.has(provider(name)) && (!row || row.ok))continue;
     // WidgetKit only receives platform summaries, never profile keys or labels.
     const site=provider(name);
     if(row?.time)updated[site]=Math.max(updated[site]||0,row.time);
     if(row&&health[site]!=='warning')health[site]=row.ok?'ok':'warning';
     const stamp=row?.time?new Date(row.time).toLocaleTimeString('zh-CN',{hour12:false}):'';
     const line=E('div','',row&&!row.ok?'warning':'');
     line.append(E('b',aliases[name]||name),E('span',row?.msg||'未刷新'));
     if(stamp)line.append(E('time','· '+stamp));
     if(row && !row.ok && name!=='Elsevier' && !/限流|访问受限/.test(row.msg)){
       const denied=/密码|账号设置/.test(row.msg);
       const action=button(denied?'检查账号':'打开官网',denied?accounts:()=>name.includes('~')?post('openProfile',{profile:name}):connect(sources.indexOf(name)),'sync-link');
       action.setAttribute('aria-label',(aliases[name]||name)+' '+action.textContent);
       action.disabled=refresh.disabled;
       line.append(action);
     }
     rows.push({node:line,priority:row&&!row.ok?0:2});
   }
   renderSyncRows(status,rows);
   post('summary',{hasElsevier:window.elsevier?.has()??false,value:{active:papers.length,pending:papers.filter(p=>p.status==='pending').length,
     accepted:papers.filter(p=>p.status==='accepted').length,roles:Deck.roles.map(r=>papers.filter(p=>p.authorRoles.includes(r)).length),
     venues,updated,health,fontPercent:textSize.percent}});
 }
 window.addEventListener('paperdeck-cleared',()=>{
   for(const name of sources)delete sync[name];
   try{localStorage.removeItem('paperdeck.sync')}catch{}
   report();
 });
 window.updateSource=(name,msg,ok,time)=>{
    if(!sources.includes(name))return;
    sync[name]={msg,ok,time:ok?time:sync[name]?.time};
    try{localStorage.setItem('paperdeck.sync',JSON.stringify(sync))}catch{}
    report();
 };
 window.mergeDelivery=(source,payload,time,origin,profile=source)=>{
   const body=JSON.parse(payload);
   if(!sources.includes(source)||!Array.isArray(body.rows)||body.rows.some(r=>r.source!==source))return false;
   // An older Safari import may be queued while the app is refreshing.
   // Preserve its new papers, but never revert existing statuses or the clock.
   if(origin==='Safari 导入'&&sources.some(k=>provider(k)===source&&sync[k]?.time>time)){
     const ids=new Set(records.map(p=>p.id));
     const boards=new Set(records.filter(p=>p.source==='IEEE').map(p=>p.ieeeBoard||p.id.match(/\|pending:([A-Za-z0-9_-]+)$/)?.[1]).filter(Boolean));
     const missing=body.rows.filter(row=>{
       if(ids.has(Deck.fromSite(row).id))return false;
       if(source!=='IEEE')return true;
       const board=row.board||String(row.number).match(/^pending:([A-Za-z0-9_-]+)$/)?.[1];
       return !board||!boards.has(board);
     });
     return !missing.length||window.receivePapers(JSON.stringify({rows:missing}));
   }
   if(!window.receivePapers(payload,profile))return false;
   window.updateSource(profile,origin+' · '+body.rows.length+' 篇',true,time);
   return true;
 };
 try{window.profileChoices(JSON.parse(localStorage.getItem('paperdeck.groups')||'{}'));}catch{}
 function settingsBusy(){
   const action=document.querySelector('#settings .account-link');
   if(!action)return;
   action.disabled=refresh.disabled;
   action.textContent=refresh.disabled?'刷新中，稍后可打开账号设置':'账号与自动登录  ›';
   $('elsevier-once').disabled=refresh.disabled;
   $('bmj-open').disabled=refresh.disabled;
   $('clear').disabled=refresh.disabled;
   $('clear').textContent=refresh.disabled?'刷新结束后可清空记录':'清空本机论文记录';
   document.querySelectorAll('#tracker-once button').forEach(open=>{if(!open.closest('.els-form.is-busy'))open.disabled=refresh.disabled});
 }
 window.busySync=active=>{
   refresh.disabled=active;refresh.textContent=active?'刷新中…':'↻ 刷新';
   status.querySelectorAll('.sync-link').forEach(b=>b.disabled=active);
   settingsBusy();
 };
 const originalSave=save;
 save=(...args)=>{
   originalSave(...args);
   if($('marked'))updateMarked();
   report();
 };
 // Font size saves immediately. Only dismiss settings for a widget link
 // when all fields requiring an explicit save are still untouched.
 const settingsValues=form=>JSON.stringify(Array.from(form.querySelectorAll('input:not([type=range]),select,textarea'),el=>el.value));
 const openedSettings=new WeakMap();
 function canLeaveSettings(){
   const form=$('settings');
   return form && modal.open && !document.querySelector('dialog[open]:not(#modal)') &&
     !$('transfer').value && !$('error').textContent && $('tracker-once').hidden &&
     settingsValues(form)===openedSettings.get(form);
 }
 const originalSettings=$('more').onclick;
 $('more').onclick=()=>{
   originalSettings();
   // The native sheet covers the current settings, leaving unsaved fields intact.
   const action=button('',accounts,'wide account-link');
   $('settings').prepend(textSize.control(),action);
   const tracker=E('div');
   tracker.id='tracker-once';tracker.hidden=true;
   function hideTracker(){
     tracker.querySelectorAll('input').forEach(el=>el.value='');
     tracker.hidden=true;tracker.replaceChildren();
     once.setAttribute('aria-expanded','false');
   }
   const once=button('Elsevier 按稿号查询',()=>{
     if(!tracker.hidden){hideTracker();return}
     trackerForm(tracker,hideTracker);
     tracker.hidden=false;once.setAttribute('aria-expanded','true');
     tracker.querySelector('input').focus();
   },'subtle');
   once.id='elsevier-once';
   once.setAttribute('aria-expanded','false');once.setAttribute('aria-controls',tracker.id);
   const tip=E('p','也可以在 Safari 的投稿列表中使用 PaperDeck 扩展导入，返回后自动合并。');
   const bmj=button('BMJ　稿号查询或 ORCID 登录',()=>{
     if(!canLeaveSettings()){notice('请先保存设置或结束当前查询');return;}
     modal.close();connect(Deck.sources.indexOf('BMJ'));
   },'subtle');
   bmj.id='bmj-open';
   $('settings').after(once,tracker,bmj,tip);
   openedSettings.set($('settings'),settingsValues($('settings')));
   settingsBusy();
 };
 $('empty-copy').textContent='点顶部「刷新」连接投稿账号，或点「＋」手动添加。';
 $('begin').remove();
 // Use the same role indices as the widget digest. Deep links select, never toggle.
 let pendingList;
 function openList(){
   if(!pendingList || document.querySelector('dialog[open]'))return;
   const action=pendingList;
   pendingList=undefined;
   if(action==='settings'){$('more').click();return}
   const role=['first','second','corresponding','last'].indexOf(action);
   $('search').value='';
   filter=action==='pending'?1:action==='accepted'?2:0;
   compact=false;
   roleFilter=role<0?'':Deck.roles[role];
   folded=new Set();
   normalFolds=new Set();
   render();
   window.scrollTo(0,0);
 }
 window.showWidgetList=action=>{
   if(!['overview','pending','accepted','first','second','corresponding','last'].includes(action))return false;
   pendingList=action;
   if(canLeaveSettings())modal.close();
   openList();
   return true;
 };
 document.addEventListener('close',openList,true);
 window.showSettings=()=>{
   if($('settings'))return;
   pendingList='settings';
   openList();
 };
 report();
})();

// The native reader only visits linked submissions that still need a byline.
// Updates may arrive after a manual edit, so patch only the original paper.
window.missingIEEEAuthors=payload=>{
  const current=new Map(Deck.describe(records,author).map(p=>[p.id,p]));
  return JSON.parse(payload).rows.flatMap(row=>{
    if(row.source!=='IEEE'||!row.board||!/^[\w-]+$/.test(row.board))return [];
    const {id,title}=Deck.fromSite(row),paper=current.get(id);
    if(!paper||paper.title!==title||(!paper.partial&&paper.authors.some(Boolean)))return [];
    return [{board:row.board,id,title,priority:paper.active?'1':'0'}];
  }).sort((a,b)=>b.priority.localeCompare(a.priority)).slice(0,60);
};
window.applyIEEEAuthors=(id,title,byline,date)=>{
  if(!Array.isArray(byline)||!byline.length||byline.length>300||
     byline.some(a=>!a||typeof a.name!=='string'||!a.name.trim()||typeof a.corresponding!=='boolean'))return false;
  const i=records.findIndex(p=>p.id===id&&p.title===title&&p.source==='IEEE'&&(p.partial||!p.authors.some(Boolean)));
  if(i<0)return false;
  const next=records.slice(),p=next[i];
  next[i]=Deck.clean({...p,partial:false,authors:byline.map(a=>a.name),
     corresponding:byline.filter(a=>a.corresponding).map(a=>a.name),date:p.date||date});
  save(next);
  return true;
};

pinDashboard($('sync-all'));
