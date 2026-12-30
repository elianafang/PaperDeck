'use strict';
// Only loaded in the trusted dashboard. Remote pages never receive a PaperDeck bridge.
(()=>{
 const source='Elsevier', validId=id=>typeof id==='string' && /^[a-zA-Z0-9_-]{1,160}$/.test(id);
 let saved={};
 try{saved=JSON.parse(localStorage.getItem(key)||'{}').elsevier||{}}catch{}
 const options={enabled:saved.enabled!==false,alerts:saved.alerts===true,retry:Number(saved.retry)||0};
 let entries=new Map(), current=null, queue=[], gap, wake;
 const find=id=>records.find(r=>r.source===source&&r.id===id);
 for(const entry of Array.isArray(saved.items)?saved.items:[]){
   if(validId(entry?.result)&&find(entry.id)?.number===entry.number)entries.set(entry.id,entry);
 }
 // Write the opaque reference with the dashboard in one transaction. It is
 // never part of a paper, portable export, widget, alert, or status message.
 function persist(data,next){
   const ids=new Map(next.filter(p=>p.source===source).map(p=>[p.id,p.number]));
   const items=[...entries.values()].filter(x=>ids.has(x.id)&&ids.get(x.id)===x.number);
   data.elsevier={...options,items};
 }
 function flush(){save(records)}
 function send(action,ticket='',payload=''){
   const cmd={cmd:'elsevier',action,ticket,payload};
   if(platform==='ios')window.webkit.messageHandlers.deck.postMessage(cmd);
   else if(platform==='android')window.PaperDeck.post(JSON.stringify(cmd));
   else if(platform==='linux')window.linuxHost.postMessage(JSON.stringify(cmd));
   else window.chrome.webview.postMessage(JSON.stringify(cmd));
 }
 function status(message,ok){
   if(window.updateSource)window.updateSource(source,message,ok,Date.now());
   else window.elsevierStatus?.(message,ok);
 }
 function settings(parent){
   const box=E('fieldset','','els-prefs');
   box.append(E('legend','Elsevier'));
   for(const [k,text] of [['enabled','自动复查在投稿件'],['alerts','新增投稿、状态或评审人数变化时通知']]){
     const line=E('label'),input=E('input');
     input.type='checkbox';input.checked=options[k];input.dataset.els=k;
     input.onchange=()=>{
       options[k]=input.checked;
       try{flush();if(k==='alerts'&&options.alerts)send('permission')}
       catch{options[k]=input.checked=!input.checked;$('error').textContent='未能保存设置。'}
     };
     line.append(input,document.createTextNode(text));box.append(line);
   }
   box.append(E('small',(platform==='windows'||platform==='linux')?'跟随自动刷新设置，间隔至少一小时。':
     '在前台复查，回到应用时补查。间隔至少一小时，选择「仅手动」时暂停。'));
   parent.after(box);
 }
 function lookup(p){
   show('查询 Elsevier 稿件');
   form($('view'),()=>modal.close(),p);
 }
 function form(container,finish,p){
   const panel=E('div','','els-form'),inputs=[];
   for(const [id,label,hint] of [
     ['number','Manuscript Number','按原样输入稿件编号'],
     ['last','Last Name','通讯作者的英文姓'],
     ['first','First Name','通讯作者的英文名']]){
     const line=E('label',label),input=E('input');
     input.type='text';input.autocomplete='off';input.spellcheck=false;
     input.autocapitalize='off';input.placeholder=hint;input.required=true;
     input.dataset.els=id;input.maxLength=id==='number'?80:160;
     if(id==='number')input.value=p?.number||'';
     line.append(input);inputs.push(input);panel.append(line);
   }
   const consent=E('input');consent.type='checkbox';consent.dataset.els='consent';
   const row=E('div','','els-consent'),agree=E('label');
   agree.append(consent,document.createTextNode('我同意'));
   row.append(agree,button('条款与条件',()=>send('terms'),'subtle'),document.createTextNode('和'),button('隐私政策',()=>send('privacy'),'subtle'));
   const message=E('div','','els-message');message.setAttribute('role','alert');
   const actions=E('div','','els-actions');
   const submit=button('查询',()=>{
     const fields=inputs.map(el=>el.value);
     if(!fields.every(v=>v.trim())||!consent.checked){
       message.textContent='请填写稿件编号和通讯作者的英文姓、名，并确认授权。';return;
     }
     if(p && !matches(p.number,fields[0])){message.textContent='请核对原稿号，添加其他稿件请使用新查询。';return}
     begin({fields,number:fields[0],row:p?.id,ui});
   },'primary');
   const cancel=button('取消查询',()=>{if(current?.ui===ui)fail('已取消查询。','cancel')},'subtle');
   cancel.hidden=true;
   actions.append(submit,cancel);
   const ui={panel,message,finish,busy(b){
      panel.classList.toggle('is-busy',b);
      for(const el of [...panel.querySelectorAll('input,button')])el.disabled=b;
      cancel.disabled=false;cancel.hidden=!b;submit.textContent=b?'查询中…':'查询';
   }};
   panel.addEventListener('keydown',e=>{
     if(e.key==='Enter' && inputs.includes(e.target)){e.preventDefault();submit.click()}
   });
   panel.append(row,message,actions,E('small','姓名仅用于本次查询。官网返回的详情页链接保存在本机，供后续复查。'));
   if(!p){
     const other=E('details'),link=E('input');link.placeholder='Editorial Manager 期刊网址或 Elsevier 中国详情页';
     link.autocomplete='off';link.dataset.els='link';
     other.append(E('summary','其他查询方式'),link,button('打开链接',()=>{
       const path=Deck.elsevierLink(link.value);
       if(!path){message.textContent='请使用 Editorial Manager 期刊网址或 Elsevier 中国详情页。';return}
       if(path==='elsevier-cn'){other.open=false;inputs[0].focus();return}
       if(path.startsWith('elsevier-cn/')){begin({result:path.slice(12),ui});return}
       link.value='';finish();location.href=bridge+path;
     },'wide'));
     panel.append(other);
   }
   container.append(panel);
 }
 function paper(b,p){
   const x=entries.get(p.id);
   const line=E('span','','els-control');
   const buttonText=!x||x.pause==='query'?'重新查询':x.pause==='verify'?'继续验证':'复查';
   line.append(E('small',x?.pause==='query'?'详情页已失效':x?.pause==='verify'?'等待验证':
     x?.updated?'已复查 '+new Date(x.updated).toLocaleTimeString():''));
   const el=E('span',buttonText);
   el.tabIndex=0;el.setAttribute('role','button');
   el.onclick=e=>{
     e.preventDefault();e.stopPropagation();
     if(!x||x.pause==='query')lookup(p);
     else begin({row:p.id,number:p.number,result:x.result});
   };
   el.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();e.stopPropagation();el.click()}};
   line.append(el);b.append(line);
 }
 function matches(expected,returned){
   const a=expected.trim().toUpperCase(),b=returned.trim().toUpperCase();
   return a&&b.startsWith(a)&&(a.length===b.length||/^R\d+$/.test(b.slice(a.length)));
 }
 // Compare official snapshots only, after storage commits. Never notify on
 // initial import, backup restoration, a local edit, or missing review fields.
 const removedThisRun=new Set();
 function notify(previous,next,assigned){
   if(!options.alerts || platform==='linux'&&!window.linuxHost.alerts())return;
   const old=new Map(previous.filter(p=>p.source===source).map(p=>[assigned.get(p.id)||p.id,p]));
   if(!old.size)return;
   const events=new Set(),normalize=s=>s.trim().toLowerCase().replace(/\s+/g,' ');
   const count=s=>String(s).replace(/^0+(?=\d)/,'');
   for(const p of next){
     if(p.source!==source)continue;
     const prior=old.get(p.id);
     if(!prior){
       if(!removedThisRun.has(p.id)&&['pending','accepted'].includes(p.status))events.add('new');
       continue;
     }
     if(p.status!==prior.status||normalize(p.detail)!==normalize(prior.detail))events.add('status');
     if(p.number.toUpperCase()!==prior.number.toUpperCase())continue;
     for(const k of ['reviewsInvited','reviewsAccepted','reviewsCompleted']){
       if(p[k]!=null&&prior[k]!=null&&count(p[k])!==count(prior[k]))events.add('reviews');
     }
   }
   if(events.size)send('notify','',events.size>1?'multiple':[...events][0]);
 }
 function apply(j,response){
   const raw=response.paper;
   if(!raw?.number||!raw.title||!raw.publication||!raw.status||
      (j.number&&!matches(j.number,raw.number)))throw Error('返回的稿号不一致，已保留上次结果。');
   if(j.row&&!find(j.row))throw Error('稿件已移除，已停止复查。');
   const row={...raw,source};
   const incoming=removalTokens.size?window.submissionRemoval.filter([row],true):{rows:[row],removed:removalTokens};
   if(!incoming.rows.length)throw Error('已跳过永久删除的稿件。');
   const assigned=new Map(),next=Deck.merge(records,incoming.rows,true,assigned,source);
   const parsed=Deck.fromSite(row);
   const after=next.find(p=>p.id===parsed.id)||next.find(p=>p.source===source&&p.number.toUpperCase()===parsed.number.toUpperCase()&&p.title===parsed.title);
   if(!after)throw Error('未匹配到最新修订稿，已保留原记录。');
   const previous=records;
   if(j.row&&j.row!==after.id&&assigned.get(j.row)!==after.id)throw Error('期刊或稿号不匹配，已保留上次结果。');
   const original=entries;
   entries=new Map(entries);
   if(j.row&&j.row!==after.id)entries.delete(j.row);
   const result=validId(response.id)?response.id:j.result;
   if(validId(result))entries.set(after.id,{id:after.id,number:after.number,result,updated:Date.now()});
   j.committing=true;
   try{save(next,author,conferenceZone,false,incoming.removed)}catch(e){entries=original;throw e}
   finally{j.committing=false}
   updateDraftIDs(assigned);
   notify(previous,next,assigned);
   if(j.ui?.panel.isConnected)j.ui.finish();
   const msg=validId(result)?'已更新 Elsevier 投稿':'已读取稿件，官网未提供可复查的详情页。';
   notice(msg);status(platform==='ios'?'已读取':'已读取 · '+new Date().toLocaleTimeString(),true);
 }
 function closeJob(){
   const j=current;if(!j)return;
   current=null;clearTimeout(wake);clearTimeout(j.timeout);
   j.fields=null;j.ui?.busy(false);send('stop',j.ticket);
 }
 function fail(message,kind){
   const j=current;if(!j)return;
   const x=entries.get(j.row);
   if(x && (j.challenge||kind==='expired'))x.pause=kind==='expired'?'query':'verify';
   if(kind==='limit')options.retry=Math.max(options.retry,Date.now()+Math.max(60000,j.retry||900000));
   if(kind==='limit'||kind==='cancel'||j.challenge)queue=[];
   if(x||kind==='limit'){try{flush()}catch{message+=' 无法保存暂停状态。'}}
   if(j.ui?.panel.isConnected)j.ui.message.textContent=message;
   else notice(message);
   status(kind==='expired'?'需重新查询':j.challenge?'需继续验证':kind==='limit'?'官网限流':'未更新',false);
   closeJob();next();
 }
 function arm(j,ms){
   clearTimeout(j.timeout);
   j.timeout=setTimeout(()=>{if(current===j)fail(j.challenge?'验证超时，请继续验证。':'查询超时，请稍后重试。','timeout')},ms);
 }
 function begin(j){
   if(current||gap||Date.now()<options.retry){
     const why=current||gap?'正在复查其他稿件，请稍后重试。':'Elsevier 暂时限流，请稍后再试。';
     if(j.ui)j.ui.message.textContent=why;else notice(why);return;
   }
   if(!storageOK){notice('本机数据不可写，已停止查询。');return}
   j.ticket=Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join('');
   current=j;j.phase=j.result?'direct':'fill';
   if(j.ui){j.ui.message.textContent='正在连接 Elsevier…';j.ui.busy(true)}
   else if(!j.auto)notice('正在复查 Elsevier…');
   const x=entries.get(j.row);
   if(x)x.attempt=Date.now();
   arm(j,35000);
   send('open',j.ticket,j.result||'');
 }
 function step(j){
   if(current!==j)return;
   if(j.ui&&!j.ui.panel.isConnected || j.row&&!find(j.row)){closeJob();queue=[];return}
   const phase=j.challenge&&!j.result?'sent':j.phase;
   if(phase==='submit')j.phase='sent'; // The click can destroy the JS context. Never replay it.
   send('poll',j.ticket,JSON.stringify(['fill','submit'].includes(phase)?
      {phase,consent:true,values:j.fields}:{phase}));
 }
 window.elsevierEvent=(ticket,raw)=>{
   if(!ticket&&raw==='denied'){
     options.alerts=false;
     const el=document.querySelector('[data-els="alerts"]');if(el)el.checked=false;
     try{flush()}catch{}
     const msg='未获通知权限，请在系统设置中允许 PaperDeck 通知。';
     if(modal.open)$('error').textContent=msg;else notice(msg);return;
   }
   const j=current;if(!j||ticket!==j.ticket)return;
   let r;try{r=JSON.parse(raw)}catch{r={kind:'waiting'}}
   switch(r?.kind){
    case 'result':
      if(!j.result&&j.phase!=='sent'&&!j.challenge){fail('未确认稿件来源。');return}
      try{apply(j,r)}catch(e){fail(e.message||'未能保存稿件。');return}
      closeJob();next();return;
    case 'filled':if(j.phase==='fill')j.phase='filled';break;
    case 'ready':if(j.phase==='filled')j.phase='submit';break;
    case 'sent':j.fields=null;break;
    case 'verify':
      if(!j.challenge){
        j.challenge=true;
        if(j.batch&&(j.batch.prompted||[...entries.values()].some(x=>x.pause==='verify'))){
          fail('请点稿件旁的「继续验证」。');return;
        }
        if(j.batch)j.batch.prompted=true;
        if(j.ui)j.ui.message.textContent='请完成官网安全验证。';
        arm(j,180000);send('show',j.ticket);
      }
      break;
    case 'cancel':fail('已取消，本机稿件已保留。','cancel');return;
    case 'expired':fail('详情页已失效，请重新填写通讯作者姓名查询。','expired');return;
    case 'limit':j.retry=Number.isFinite(+r.seconds)?Number(r.seconds)*1000:0;fail(r.message||'Elsevier 暂时限流，请稍后再试。','limit');return;
    case 'error':fail(r.message||'未能读取官网，请稍后重试。');return;
    case 'opened':case 'waiting':break;
    default:fail('官网查询页面暂时不可用，请稍后再试。');return;
   }
   clearTimeout(wake);wake=setTimeout(()=>step(j),350);
 };
 function next(){
   if(!queue.length)return;
   gap=setTimeout(()=>{
     gap=null;
     while(queue.length){
       const j=queue.shift(),x=entries.get(j.row),p=find(j.row);
       if(!x||!p||x.pause||x.result!==j.result||j.auto&&(!options.enabled||p.status!=='pending'))continue;
       begin(j);break;
     }
   },2000);
 }
 function refresh(automatic=false,interval=60){
   if(!entries.size){
     if(automatic||!records.some(p=>p.source===source))return false;
     notice('请在 Elsevier 稿件旁点「重新查询」，获取可复查的详情页。');return true;
   }
   if(current||gap)return true;
   if(automatic&&(!options.enabled||!interval||modal.open||document.hidden&&platform!=='windows'&&platform!=='linux'))return false;
   if(Date.now()<options.retry){if(!automatic)notice('Elsevier 暂时限流，请稍后再试。');return true}
   const batch={prompted:false};
   const active=new Set(Deck.describe(records,author).filter(p=>p.active&&p.status==='pending').map(p=>p.id));
   for(const x of entries.values()){
     if(x.pause||!find(x.id))continue;
     const last=Math.max(x.attempt||0,x.updated||0);
     if(automatic&&(!active.has(x.id)||Date.now()-last<Math.max(60,interval)*60000))continue;
     queue.push({batch,row:x.id,result:x.result,number:x.number,auto:automatic});
   }
   if(queue.length)begin(queue.shift());
   else if(!automatic)notice('请在稿件旁点「继续验证」或「重新查询」。');
   return true;
 }
 new MutationObserver(()=>{
   if(current?.ui&&!current.ui.panel.isConnected)fail('已取消查询。','cancel');
 }).observe($('view'),{childList:true,subtree:true});
 window.addEventListener('paperdeck-cleared',()=>{queue=[];clearTimeout(gap);gap=null;entries.clear();removedThisRun.clear();closeJob()});
 window.addEventListener('pagehide',closeJob);
 window.elsevier={form,persist,paper,settings,refresh,notify,removed:id=>removedThisRun.add(id),has:()=>records.some(p=>p.source===source),
   reconcile(data){
     entries=new Map(data.elsevier.items.map(x=>[x.id,x]));
     if(current?.row&&!current.committing&&!find(current.row)){closeJob();next()}
   }};
 render();
})();
