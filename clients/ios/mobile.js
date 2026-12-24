'use strict';
(()=>{
 const post=(cmd,detail={})=>window.webkit?.messageHandlers?.deck?.postMessage({cmd,...detail});
 const refresh=button('↻ 刷新',()=>post('refresh'),'subtle');
 refresh.id='sync-all';$('more').before(refresh);
 const status=E('section','','sync-status');$('connections').before(status);
 const sync=JSON.parse(localStorage.getItem('paperdeck.sync')||'{}');
 const accounts=()=>post('accounts');
 const sources=['OpenReview','IEEE','Elsevier'];
 function report(){
   const papers=Deck.describe(records,author).filter(p=>p.active), counts=new Map();
   for(const p of papers)counts.set(p.venue,(counts.get(p.venue)||0)+1);
   const venues=[...counts].sort((a,b)=>b[1]-a[1]).slice(0,5).map(([v,n])=>v.slice(0,40)+' ×'+n);
   const updated={},health={};
   status.replaceChildren();
   for(const name of sources){
     const row=sync[name];
     if(!row && name==='Elsevier')continue;
     if(row?.time)updated[name]=row.time;
     if(row)health[name]=row.ok?'ok':'warning';
     const stamp=row?.time?new Date(row.time).toLocaleTimeString('zh-CN',{hour12:false}):'';
     const line=E('div','',row&&!row.ok?'warning':'');
     line.append(E('b',name),E('span',[row?.msg||'未刷新',stamp].filter(Boolean).join(' · ')));
     status.append(line);
   }
   post('summary',{value:{active:papers.length,pending:papers.filter(p=>p.status==='pending').length,
     accepted:papers.filter(p=>p.status==='accepted').length,roles:Deck.roles.map(r=>papers.filter(p=>p.authorRoles.includes(r)).length),
     venues,updated,health}});
 }
 window.updateSource=(name,msg,ok,time)=>{
    if(!sources.includes(name))return;
    sync[name]={msg,ok,time:ok?time:sync[name]?.time};
    try{localStorage.setItem('paperdeck.sync',JSON.stringify(sync))}catch{}
    report();
 };
 window.mergeDelivery=(source,payload,time,origin)=>{
   const body=JSON.parse(payload);
   if(!sources.includes(source)||!Array.isArray(body.rows)||body.rows.some(r=>r.source!==source))return false;
   if(!window.receivePapers(payload))return false;
   window.updateSource(source,origin+' · '+body.rows.length+' 篇',true,time);
   return true;
 };
 window.busySync=active=>{refresh.disabled=active;refresh.textContent=active?'刷新中…':'↻ 刷新'};
 const originalSave=save;
 save=(...args)=>{originalSave(...args);report()};
 const originalSettings=$('more').onclick;
 $('more').onclick=()=>{
   originalSettings();
   const action=button('账号与自动登录  ›',()=>{modal.close();accounts()},'wide account-link');
   $('settings').prepend(action);
 };
 $('sources').before(button('账号与自动登录  ›',accounts,'wide account-link'));
 const trackerRow=$('sources').lastElementChild;
 trackerRow.querySelector('small').textContent='单次读取或在账号设置中保存追踪链接';
 trackerRow.querySelector('button').textContent='单次读取';
 $('empty-copy').textContent='连接 OpenReview 或 IEEE，或保存 Elsevier 追踪链接。';
 $('begin').onclick=accounts;
 $('begin').textContent='连接投稿账号';
 $('foot').textContent='也可在 Safari 中启用 PaperDeck 扩展，在已登录的投稿列表中点「导入当前列表」。返回这里后自动合并。';
 // Use the same role indices as the widget digest. Deep links select, never toggle.
 let pendingList;
 function openList(){
   if(!pendingList || document.querySelector('dialog[open]'))return;
   const action=pendingList;
   pendingList=undefined;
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
   openList();
   return true;
 };
 document.addEventListener('close',openList,true);
 window.showSettings=()=>{if(!modal.open)$('more').click()};
 report();
})();
