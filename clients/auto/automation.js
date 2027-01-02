'use strict';
// Runs only in the bundled local UI. No website has access to this channel.
(() => {
 const names=Deck.sources.slice(0,-1), id='paperdeck.auto.1';
 const dashboard=n=>n==='Taylor & Francis'||n==='Wiley'||n==='CMT'||n==='Frontiers'||n==='BMJ'||n==='ScholarOne';
 let state={profiles:{},sessions:{},period:60,install:true,accounts:{},pause:{},until:{},last:{},messages:{},failed:{}};
 try{Object.assign(state,JSON.parse(localStorage.getItem(id)||'{}'));}catch{}
 // Presence comes from native secure storage. No credentials in web storage.
 let ready=false, active='', waiting=[], updating=false, available='', updateText='检查更新',lastCheck=0;
 const save=()=>{try{localStorage.setItem(id,JSON.stringify(state));}catch{notice('无法保存刷新设置');}};
 const post=data=>{
   if(platform==='android')window.PaperDeck.post(JSON.stringify(data));
   else if(platform==='linux')window.linuxHost.postMessage(JSON.stringify(data));
   else window.chrome.webview.postMessage(JSON.stringify(data));
 };
 const scalable=(platform==='windows'||platform==='linux')?phoneTextSize():null;
 const sites=names.filter(n=>n!=='Elsevier'&&n!=='BMJ'&&n!=='ScholarOne');
 // Keep imported rows but discard all scheduling state for the retired tracker.
 for(const map of [state.pause,state.until,state.last,state.failed,state.messages,state.sessions,state.profiles,state.accounts])
   delete map.Elsevier;
 const provider=key=>key.split('~')[0];
 const extra=key=>/^(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|CMT|Frontiers)~[0-9a-f]{32}$/.test(key);
 const keys=site=>[site,...Object.keys(state.accounts).filter(k=>extra(k)&&state.accounts[k]&&provider(k)===site)];
 const caption=k=>state.profiles[k]?.alias||(extra(k)?'账号 '+Math.max(2,keys(provider(k)).indexOf(k)+1):'主账号');
 const title=k=>provider(k)+(extra(k)||keys(k).length>1?' · '+caption(k):'');
 let supportsProfiles=true;
 const drafts=new Map();
 const manualHint='请打开官网完成登录和读取',verifyHint='需要安全验证，请打开官网';
 // Interactive and background views share an account's session. Let the
 // current read finish, then give the user's click priority over queued reads.
 let pendingPortal=null,opening='',opened='',openTimer;
 function portalError(name,reason){
   const messages={busy:'请先关闭已打开的官网或反馈窗口，再试一次。',missing:'请先在设置中保存此账号，再打开官网。',
     unsupported:'请先升级 Android System WebView，以使用独立账号。',timeout:'登录窗口未响应，请重试。',
     error:'无法打开登录窗口，请检查系统浏览器组件后重试。'};
   const message=messages[reason]||messages.error;
   if(modal.open){$('error').textContent=message;return;}
   show(title(name)+' · 无法打开官网');
   $('view').append(E('p',message),button('关闭',()=>modal.close(),'wide'));
 }
 function launchPortal(name){
   if(opening)return;
   opening=name;draw();
   const fail=reason=>window.portableEvent({kind:'portal',name,status:reason});
   openTimer=setTimeout(()=>fail('timeout'),8000);
   try{post({cmd:'openProfile',name});}catch{fail('error');}
 }
 function filters(){
   const groups={};
   for(const site of sites)groups[site]=keys(site).map(k=>({key:k,label:caption(k)}));
   accountFilters(groups);
 }
 function openKey(k){
   if(!names.includes(k)&&!extra(k))return;
   if(!sites.includes(k)&&!extra(k)){
     if(modal.open)modal.close();
     return connect(names.indexOf(k));
   }
   if(extra(k)&&!supportsProfiles)return portalError(k,'unsupported');
   if(extra(k)&&!state.accounts[k])return portalError(k,'missing');
   lockEditor();
   if(modal.open)modal.close();
   if(active){
     show('即将打开 '+title(k)+' 官网');
     const cancel=button('取消',()=>modal.close(),'wide');
     pendingPortal={name:k,cancel};
     $('view').append(E('p','正在刷新 '+title(active)+'，完成后会自动打开登录窗口。'),cancel);
     return;
   }
   launchPortal(k);
 }
 window.openAccountPortal=openKey;
 function addProfile(site){
   if(!supportsProfiles){notice('请先升级 Android System WebView 以支持独立账号');return}
   const id=Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join('');
   editLogin(site+'~'+id);
 }
 const refresh=button('↻ 刷新',()=>queue(names,true),'subtle');
 refresh.id='refresh-now'; $('more').before(refresh);
 const card=E('div','','auto-card');
 card.setAttribute('aria-label','各平台刷新状态');
 document.body.append(card);
 $('connections').hidden=$('foot').hidden=true;
 new ResizeObserver(()=>document.documentElement.style.setProperty('--sync-height',card.offsetHeight+'px')).observe(card);
 function openPortal(i){
   openKey(names[i]);
 }
 const providers=$('sources');
 function choosePlatform(){
   show('连接投稿平台');
   $('view').append(providers,E('p',$('foot').textContent));
 }
 modal.addEventListener('close',()=>{if(!modal.open){pendingPortal=null;$('connections').append(providers);}});
 $('begin').textContent='连接投稿平台';
 $('begin').onclick=choosePlatform;
 $('empty-copy').textContent='连接投稿平台后，点顶部刷新即可查看进展。也可以手动添加。';
 const update=button('检查更新',()=>check(true),'update-link');
 const summary=E('div','','auto-summary');
 summary.append(update);card.before(summary);
 $('foot').textContent='保存账号后优先复用官网会话，过期时尝试自动登录。验证码或机构登录请在官网完成。';
 const pad=v=>String(v).padStart(2,'0');
 const clock=t=>{let d=new Date(t);return [d.getHours(),d.getMinutes(),d.getSeconds()].map(pad).join(':');};
 let withPapers=new Set(Deck.describe(records,author).filter(p=>p.active).map(p=>p.source));
 window.refreshStatusPanel=next=>{withPapers=next;draw()};
 function draw(){
   refresh.disabled=!!(active||opening||opened)||!ready;
   refresh.textContent=active?'刷新中…':'↻ 刷新';
   const rows=[],pulses=[];
   for(const name of names.flatMap(keys)){
     const until=state.until[name]||0;
     const warning=!!(state.failed[name]||state.pause[name]||until>Date.now());
     if(!withPapers.has(provider(name)) && !warning && active!==name && !(dashboard(name)&&state.sessions[name]))continue;
     if(window.desktopUI?.health)pulses.push({source:provider(name),busy:active===name,warning,updated:state.last[name]||0});
     const msg=active===name?'正在刷新…':until>Date.now()?'访问受限，'+new Date(until).toLocaleString()+' 后可刷新':
       state.pause[name]||state.messages[name]||(name==='Elsevier'?'按稿号复查':state.accounts[name]?'已连接':'本机记录');
     const login=sites.includes(provider(name))&&(msg===manualHint||msg===verifyHint);
     const cell=button('',()=>{
       if(login)return openKey(name);
       show(title(name)+' · 刷新状态');
       if(name==='ScholarOne'){
         $('view').append(E('p',msg),button('选择期刊',()=>openKey(name),'wide'));
         return;
       }
       if(name==='Elsevier'){
         $('view').append(E('p',msg),button('查询 Elsevier 稿件',()=>openKey(name),'wide'));
         return;
       }
       $('view').append(E('p',msg),button('打开官网 ↗',()=>openKey(name),'wide'));
       if(name!=='BMJ')$('view').append(button('账号与自动登录',()=>editLogin(name),'wide'));
     },'sync-cell');
     cell.title=title(name)+' · '+msg;
     cell.append(E('b',title(name)),E('span',login?(msg===verifyHint?'需安全验证':'需登录'):msg,active!==name && warning?'warn':''));
     if(login){
       cell.classList.add('needs-login');
       cell.append(E('strong',opening===name?'正在打开…':opened===name?'返回官网 ↗':'打开官网 ↗'));
       cell.disabled=!!opening;
       cell.setAttribute('aria-label',cell.title);
     }
     const row=E('div','','sync-row');
     row.append(cell);
     rows.push({node:row,priority:active===name?1:warning?0:2});
   }
   renderSyncRows(card,rows);
   window.desktopUI?.health?.(pulses);
   summary.hidden=!available;
   update.textContent=available?'更新至 '+available:updateText;update.disabled=updating;
   if($('check-now')){$('check-now').textContent=update.textContent;$('check-now').disabled=updating;}
 }
 function openHistory(){
   const log=/*RELEASE_LOG*/null;
   const entries=[log,...log.history];
   // Keep the settings form mounted, including any unsaved author and timezone edits.
   const view=$('view'), title=$('modal-title'), previous=title.textContent, offset=modal.scrollTop;
   const saved=[...view.childNodes], panel=E('div','','release-history');
   const back=button('‹ 返回设置',()=>{
     title.textContent=previous;view.replaceChildren(...saved);modal.scrollTop=offset;
   },'subtle');
   const search=E('input'), results=E('div'), total=E('small');
   search.type='search';search.placeholder='搜索版本号或功能';search.setAttribute('aria-label',search.placeholder);
   total.setAttribute('aria-live','polite');
   const tools=E('div','','history-tools');tools.append(back,search);
   panel.append(tools,total,results);
   title.textContent='更新日志';view.replaceChildren(panel);
   function drawLog(){
     const terms=search.value.toLowerCase().split(/\s+/).filter(Boolean);
     results.replaceChildren();
     for(const item of entries){
       const text=['v'+item.version,item.title,item.date,...item.notes].join(' ').toLowerCase();
       if(!terms.every(q=>/^v?\d+\.\d+\.\d+$/.test(q)?q.replace(/^v/,'')===item.version:text.includes(q)))continue;
       const section=E('section'),head=E('div','','release-meta');
       head.append(E('b','v'+item.version));
       if(item===log)head.append(E('span','当前版本'));
       head.append(E('time',item.date));section.append(head,E('h3',item.title));
       const ul=E('ul');
       for(const note of item.notes){
         const li=E('li'), comma=note.indexOf('，');
         if(item.emphasizeLead && comma>0)li.append(E('strong',note.slice(0,comma)),note.slice(comma));
         else li.textContent=note;
         ul.append(li);
       }
       section.append(ul);
       results.append(section);
     }
     const count=results.childElementCount;
     total.textContent=count?(terms.length?'找到 ':'共 ')+count+' 个版本':'没有匹配的版本，请换个关键词。';
     modal.scrollTop=0;
   }
   search.oninput=drawLog;drawLog();
 }
 function pref(){
   const area=E('section','','auto-settings');
   if(scalable)area.append(scalable.control());
   area.append(E('h3','自动登录与刷新'));
   for(const n of names){
     const pair=E('div','','provider-actions');
     if((dashboard(n)||platform==='linux')&&state.sessions[n]&&!state.accounts[n]){
       const label=E('label',n==='BMJ'?'BMJ · 自动刷新':n+' · 复用官网会话','switch'), enabled=E('input');
       enabled.type='checkbox';enabled.checked=!!state.sessions[n];
       enabled.onchange=()=>{
         if(enabled.checked){ enabled.checked=false;openPortal(names.indexOf(n));return; }
         delete state.sessions[n];delete state.pause[n];delete state.failed[n];
         waiting=waiting.filter(item=>item!==n);state.messages[n]='已停用刷新';save();draw();
       };
       label.prepend(enabled);
       pair.append(label,button('官网 ↗',()=>openPortal(names.indexOf(n)),'subtle'));
       area.append(pair);
     }
     if(n==='ScholarOne'){
       if(!state.sessions[n])area.append(button('ScholarOne　按期刊连接',()=>openKey(n),'wide'));
       area.append(E('p','首次在期刊官网登录后读取投稿。后续按期刊复用会话，过期后请重新登录。'));
       continue;
     }
     if(n==='BMJ'){
       if(!state.sessions[n])area.append(button('BMJ　稿号查询或 ORCID 登录',()=>openKey(n),'wide'));
       area.append(E('p','在 BMJ 官网查询单篇，或用 ORCID 查看跨期刊历史。显示结果后点「读取投稿」。'));
       continue;
     }
     if(sites.includes(n)){
       for(const k of keys(n)){
         const strip=E('div','','provider-actions');
         const row=button(title(k)+'　'+(state.accounts[k]?'已保存 · 管理':'设置'),()=>editLogin(k),'wide');
         strip.append(row,button('官网 ↗',()=>openKey(k),'subtle'));area.append(strip);
         if(platform==='linux' && state.accounts[k]){
           row.dataset.loginName=k;
           const startup=E('label','启动刷新','switch'), box=E('input');
           box.type='checkbox';box.checked=state.profiles[k]?.startup!==false;
           box.onchange=()=>{state.profiles[k]={...state.profiles[k],startup:box.checked};save()};
           startup.prepend(box);area.append(startup);
         }
       }
       area.append(button('＋ 添加 '+n+' 账号',()=>addProfile(n),'subtle add-login'));
       continue;
     }
     area.append(button('Elsevier　按稿号查询',()=>openKey(n),'wide'));
   }
   area.append(E('p','Microsoft CMT（试用）支持多账号。在 My Conferences 中读取，或进入单场会议的 Author Console 后读取。'));
   area.append(E('p','Frontiers 使用注册邮箱登录，读取 My Submissions 中已提交的稿件。'));
   area.append(E('p','Taylor & Francis 请用 Submission Portal 账号，Wiley 请用 CONNECT 账号。也可打开官网选择 ORCID，完成授权后回到列表点「读取投稿」。'));
   const line=E('label','自动刷新'), interval=E('select');
   for(const v of [0,15,30,60,120])interval.add(new Option(v?'每 '+v+' 分钟':'仅手动',String(v)));
   interval.value=String(state.period);interval.onchange=()=>{state.period=Number(interval.value);save();};
   line.append(interval);area.append(line,E('p',platform==='android'?'在前台定时刷新，回到应用时补做已到期的刷新。':'应用运行期间定时刷新。'));
   const opt=E('label','自动安装签名更新','switch'), box=E('input');
   box.type='checkbox';box.checked=state.install;
   box.onchange=()=>{state.install=box.checked;save();};opt.prepend(box);
   const checkBtn=button(update.textContent,()=>check(true),'wide');checkBtn.id='check-now';
   checkBtn.disabled=updating;
   const menu=$('view').querySelector('.support-links');
   menu.prepend(checkBtn,button('更新日志…',openHistory,'wide'));
   if(platform==='linux'){
     window.linuxHost.settings(area);
     if(area.querySelector('[data-login-name]'))post({cmd:'loginNames'});
     checkBtn.textContent='查看发布页 ↗';
     checkBtn.onclick=()=>post({cmd:'releases'});
     checkBtn.id='linux-releases';
     checkBtn.nextElementSibling.id='linux-history';
   }else area.append(E('h3','软件更新'),opt,E('p','启动时和每 12 小时检查一次，空闲时安装。'+(platform==='android'?'安装时可能需要系统确认。':'安装后会重新启动应用。')),E('div','','divider'));
   $('settings').after(area);$('about').textContent='PaperDeck __VERSION__ Beta · '+platform+' · 请定期备份投稿。';
 }
 $('more').addEventListener('click',pref);
 function editor(title){
   if(!modal.open)show(title);
   else{$('modal-title').textContent=title;$('view').replaceChildren();$('error').textContent='';modal.scrollTop=0;}
 }
 // Account editing has a short, single-use native authorization. Never persist
 // the token, the App password or an editor draft in the dashboard state.
 let hasPin=false, editorID='', editorTimer;
 function lockEditor(){
   if(!editorID)return;
   const ticket=editorID;editorID='';clearTimeout(editorTimer);
   $('view').querySelectorAll('input').forEach(i=>i.value='');
   $('view').replaceChildren();post({cmd:'lock',ticket});
 }
 modal.addEventListener('close',()=>{if(!modal.open)lockEditor();});
 document.addEventListener('visibilitychange',()=>{
   if(document.hidden&&editorID){lockEditor();modal.close();}
 });
 function editLogin(name,change=false){
   if(name==='Elsevier'||name==='BMJ'||name==='ScholarOne'){openKey(name);return;}
   if(!ready){notice('正在读取本机设置，请稍后重试');return;}
   lockEditor();
   const ticket=Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join('');
   editorID=ticket;
   editor(change?'修改 App 密码':hasPin?'查看或修改 '+title(name):'设置 PaperDeck 的 App 密码');
   const view=$('view'),form=E('form');
   form.id='account-lock';
   view.append(E('p','仅在查看或修改已保存的账号时验证。启动、刷新和普通设置无需 App 密码。'),form);
   if(platform==='linux')view.append(E('p','自动登录使用已解锁的系统密钥环。密钥环不可用时，重启后需在这里解锁一次。'));
   function field(text){
     const label=E('label',text),input=E('input');
     input.type='password';input.required=true;input.maxLength=128;input.autocomplete='off';
     label.append(input);form.append(label);return input;
   }
   const pin=hasPin?field(change?'原 App 密码':'PaperDeck 的 App 密码'):null;
   const next=change||!hasPin?field('新 App 密码，至少 4 个字符'):null;
   const confirm=next?field('再次输入 App 密码'):null;
   const submit=E('button',change?'保存新密码':hasPin?'解锁':'设置并继续','primary wide');
   submit.type='submit';form.append(submit);
   if(hasPin&&!change)view.append(button('修改 App 密码',()=>editLogin(name,true),'wide'));
   form.onsubmit=e=>{
     e.preventDefault();
     if(ticket!==editorID||submit.disabled)return;
     if(next&&(next.value.trim().length<4||next.value!==confirm.value)){
       $('error').textContent='请填写至少 4 个字符的 App 密码，两次输入需一致。';return;
     }
     submit.disabled=true;submit.textContent='处理中…';$('error').textContent='';
     post({cmd:'authorize',name,ticket,mode:change?'change':hasPin?'unlock':'setup',
           pin:pin?.value||'',next:next?.value||''});
     for(const el of form.querySelectorAll('input'))el.value='';
   };
   (pin||next).focus();
 }
 function unlocked({name,ticket,username,password:storedPassword,legacy}){
   if(!modal.open||ticket!==editorID||document.hidden)return;
   editorTimer=setTimeout(()=>{
     if(ticket===editorID){lockEditor();modal.close();notice('账号已重新锁定');}
   },300000);
   editor(title(name)+' 自动登录');
   const view=$('view'), form=E('form'), account=E('input'), password=E('input');
   view.append(E('p','只在此设备保存。会话过期后最多自动提交一次，验证失败时请手动处理。'));
   const label=E('label','账号或邮箱');
   account.type='text';account.autocomplete='off';account.required=true;account.maxLength=512;account.spellcheck=false;
   account.placeholder=state.accounts[name]?'已保存，重新填写可替换':'请输入账号';
   if(legacy)view.append(E('p','旧版保存的登录信息仍可用于刷新。重新填写并保存后，才可在这里查看。'));
   if(username)account.value=username;
   label.append(account);form.append(label);
   {
     const pass=E('label','密码'),line=E('div','','credential-line');
     password.type='password';password.required=true;password.maxLength=1024;password.autocomplete='off';
     password.value=storedPassword||'';
     const eye=button('显示',()=>{const hidden=password.type==='password';password.type=hidden?'text':'password';eye.textContent=hidden?'隐藏':'显示';});
     line.append(password,eye);pass.append(line);form.append(pass);
   }
   const submit=E('button','保存并登录','primary wide');submit.type='submit';
   const alias=E('input'),automatic=E('input');
   if(sites.includes(provider(name))){
     const note=E('label','账号备注（可选）'),auto=E('label','参与自动刷新','switch');
     alias.placeholder='例如 学校、实验室';alias.maxLength=32;alias.value=state.profiles[name]?.alias||'';
     automatic.type='checkbox';automatic.checked=state.profiles[name]?.enabled!==false;
     note.append(alias);auto.prepend(automatic);form.append(note,auto);
     if(username){
       account.readOnly=true;
       form.append(E('p','如需登录另一个账号，请在设置中选择「添加账号」。'));
     }
   }
   form.append(submit);view.append(form);
   form.onsubmit=e=>{
     e.preventDefault();
     let username=account.value.trim();
     if(active){$('error').textContent='请在刷新完成后保存。';return;}
     if(!username)return;
     if(sites.includes(provider(name)))drafts.set(name,{...state.profiles[name],alias:alias.value.trim(),enabled:automatic.checked});
     submit.disabled=true;post({cmd:'save',name,ticket,username,password:password.value});
     password.value='';account.value='';modal.close();
   };
   if(state.accounts[name])view.append(button('移除本机自动登录信息',()=>{
     if(active){$('error').textContent='请在刷新完成后移除。';return;}
     if(confirm('移除 '+title(name)+' 自动登录信息？已打开的官网会话需在官网退出。')){
       post({cmd:'forget',name,ticket});modal.close();
     }
   },'danger wide'));
   view.append(button('改用官网手动登录',()=>{openKey(name);},'wide'));
 }
 [...$('sources').children].forEach((node,i)=>{
   node.querySelector('button').textContent=names[i]==='ScholarOne'?'选择期刊':i===2?'查询投稿':'官网';
   node.querySelector('button').onclick=()=>openPortal(i);
   if(names[i]!=='Elsevier'&&names[i]!=='ScholarOne')node.append(button('设置',()=>editLogin(names[i])));
 });
 function queue(list,manual=false,startup=false){
   if(!ready)return;
   const monitoring=list===names && !!window.elsevier?.refresh(!manual,state.period);
   let any=monitoring;
   for(const name of (list===names?list.flatMap(keys):list)){
     if(name==='Elsevier')continue;
     if(!manual&&state.profiles[name]?.enabled===false)continue;
     if(startup&&state.profiles[name]?.startup===false){state.last[name]=Date.now();continue;}
     if(!state.accounts[name] && !state.sessions[name] && !(name==='Springer Nature' && state.springerSession))continue;
     any=true;
     if(state.until[provider(name)]>Date.now()||state.until[name]>Date.now()||state.pause[name]||name===active||waiting.includes(name))continue;
     if(manual||startup||Date.now()-(state.last[name]||0)>=state.period*60000)waiting.push(name);
   }
   if(manual && !waiting.length&&!active){
     if(!any)choosePlatform();
     else if(!monitoring)notice('点底部的平台名称，查看登录或限流提示。');
   }
   pump();draw();
 }
 let scholarBatch;
 function nextScholar(){
   while(scholarBatch.pending.length){
     const article=scholarBatch.pending.shift();
     if(!scholarPlan().includes(article))continue;
     scholarBatch.expected=article;
     post({cmd:'sync',name:'ScholarOne',article});return;
   }
   const {failed,count}=scholarBatch;
   finish('ScholarOne','已读取 '+count+' 篇 · '+(failed.length?failed.join('、')+' 请重新登录或检查作者页':clock(Date.now())),!!failed.length);
 }
 let bmjBatch;
 function nextBMJ(){
   const plan=window.bmjRefreshPlan();
   while(bmjBatch.pending.length){
     const article=bmjBatch.pending.shift();
     if(!plan.includes(article) || article && bmjBatch.rows.some(p=>p.number.toLowerCase()===article.toLowerCase()))continue;
     bmjBatch.expected=article;
     post({cmd:'sync',name:'BMJ',article});
     return true;
   }
   return false;
 }
 function pump(){
   if(active||opening||opened)return;
   if(pendingPortal){
     const {name,cancel}=pendingPortal;pendingPortal=null;
     if(modal.open&&cancel.isConnected){modal.close();launchPortal(name);return;}
   }
   if(!waiting.length || (platform==='android' && document.hidden))return;
   waiting=waiting.filter(k=>!(state.until[provider(k)]>Date.now()));
   if(!waiting.length)return;
   active=waiting.shift();state.last[active]=Date.now();save();draw();
   if(active==='ScholarOne'){
     scholarBatch={pending:scholarPlan(),failed:[],count:0};
     if(!scholarBatch.pending.length){delete state.sessions.ScholarOne;finish(active,'请先连接期刊');return;}
     nextScholar();return;
   }
   if(active==='BMJ'){
     bmjBatch={pending:window.bmjRefreshPlan(),rows:[]};
     if(!nextBMJ()){delete state.sessions.BMJ;finish('BMJ','请从官网添加 BMJ 稿件');}
     return;
   }
   post({cmd:'sync',name:active});
 }
 function check(manual){
   if(updating)return;
   if(available){
     if(active||opening||opened||waiting.length||(!manual&&(!state.install||modal.open||document.hidden||hasDraft())))return;
     if(manual&&!confirm('安装 PaperDeck '+available+'？请先保存编辑中的内容。'))return;
     if(modal.open)modal.close();updating=true;available='';updateText='正在验证安装包…';draw();post({cmd:'install'});return;
   }
   lastCheck=Date.now();updating=true;updateText='检查中…';draw();post({cmd:'check'});
 }
 function tick(){
   if(!ready)return;
   if(document.hidden){
     if((platform==='windows'||platform==='linux') && state.period && !modal.open)queue(names);
     return;
   }
   pump();
   if(state.period && !modal.open)queue(names);
   if(platform==='linux'){draw();return;}
   if(!lastCheck || Date.now()-lastCheck>=12*3600000 || Date.now()<lastCheck){
     if(!updating){available='';check(false);}
   }else if(available&&state.install&&!modal.open&&!active)check(false);
   draw();
 }
 function finish(name,msg,failed=false){
    if(failed)state.failed[name]=true;else delete state.failed[name];
    state.last[name]=Date.now();state.messages[name]=msg;
    if(name==='BMJ')bmjBatch=null;
    if(name==='ScholarOne')scholarBatch=null;
    if(name===active)active='';
    save();draw();window.linuxHost?.snapshot();pump();
 }
 const unlockHint='请在设置中解锁账号后刷新';
 function resumeUnlocked(){
   for(const k of Object.keys(state.pause))if(state.pause[k]===unlockHint){
     delete state.pause[k];delete state.failed[k];delete state.messages[k];
   }
 }
 window.portableEvent=event=>{
   const {kind,name}=event;
   if(kind==='portal'){
     if(event.status==='closed'&&opened===name)opened='';
     if(opening===name){
       clearTimeout(openTimer);opening='';
       if(event.status==='opened')opened=name;
       else if(event.status!=='closed')portalError(name,event.status);
     }
     draw();pump();return;
   }
   if(kind==='init'){
     if(platform==='linux')resumeUnlocked();
     hasPin=!!event.hasPin;state.accounts={...event.accounts};delete state.accounts.Elsevier;save();
     supportsProfiles=event.multiProfile!==false;ready=true;filters();draw();
     if(platform==='linux' && state.period)queue(names.flatMap(keys).filter(k=>state.accounts[k]),false,true);
     tick();return;
   }
   if(platform==='linux' && kind==='loginNames'){
     if(modal.open)for(const row of $('view').querySelectorAll('[data-login-name]')){
       const k=row.dataset.loginName;
       if(event.names?.[k])row.replaceChildren(E('strong',title(k)+'　已保存'),E('small',event.names[k]+'　••••••••'));
     }
     return;
   }
   if(kind==='update'){
     updating=false;available=event.version||'';updateText=event.message||'检查更新';draw();
     if(available&&state.install&&!document.hidden)check(false);
     return;
   }
   if(!sites.includes(name)&&!extra(name)&&!(kind==='result'&&(name==='BMJ'||name==='ScholarOne')&&active===name))return;
   if(kind==='editor'||kind==='pinChanged'||kind==='pinError'){
     hasPin=!!event.hasPin;
     if(event.ticket!==editorID||!modal.open)return;
     if(platform==='linux' && kind!=='pinError'){
       resumeUnlocked();save();draw();
     }
     if(kind==='editor')unlocked(event);
     else if(kind==='pinChanged'){lockEditor();modal.close();notice('App 密码已更新');}
     else {
       editLogin(name,event.mode==='change'&&hasPin);
       $('error').textContent=event.blocked?'请稍后再试。':'无法解锁，请检查 App 密码和本机安全存储。';
     }
     return;
   }
   if(kind==='saved'||kind==='forgotten'){
     const saved=kind==='saved';
     if(name==='Springer Nature')delete state.springerSession;
     if(dashboard(name)||platform==='linux')delete state.sessions[name];
     if(saved&&drafts.has(name))state.profiles[name]=drafts.get(name);
     if(!saved)delete state.profiles[name];
     drafts.delete(name);
     state.accounts[name]=saved;delete state.failed[name];delete state.until[name];delete state.pause[name];delete state.messages[name];delete state.last[name];
     save();filters();draw();notice(title(name)+(saved?' 已在本机加密保存':' 自动登录信息已移除'));
     if(saved)queue([name],true);
     return;
   }
   if(kind==='duplicate'){drafts.delete(name);notice('该平台已保存此账号，请直接管理原账号');return;}
   if(kind==='vaultError'){drafts.delete(name);notice(title(name)+' 保存失败，请检查设备的安全存储。');return;}
   if(kind==='result'){
     // Keep good journals current even if another journal's session expired.
     if(name==='ScholarOne' && scholarBatch && ['ok','manual','error','incomplete','timeout'].includes(event.reason)){
       const site=scholarBatch.expected;
       if(scholarPlan().includes(site)){
         try{
           const rows=JSON.parse(event.data).rows;
           if(event.reason!=='ok'||!Array.isArray(rows)||!rows.length||
              rows.some(p=>p.source!==name||p.scholarSite!==site))throw Error();
           scholarBatch.count+=applySyncedRows(rows,name);
         }catch{scholarBatch.failed.push(scholarJournals.get(site)||site);}
       }
       nextScholar();return;
     }
     if(event.reason==='ok'){
       try{
         const rows=JSON.parse(event.data).rows;
         if(!Array.isArray(rows)||rows.some(p=>p.source!==provider(name)))throw Error();
         if(name==='BMJ'){
           const id=bmjBatch.expected;
           if(!rows.length || (id ? rows.length!==1 || !rows[0].bmjDirect || rows[0].number.toLowerCase()!==id.toLowerCase() : rows.some(p=>p.bmjDirect)))throw Error();
           bmjBatch.rows.push(...rows);
           if(nextBMJ())return;
         }
         const count=applySyncedRows(name==='BMJ'?bmjBatch.rows:rows,name);
         delete state.pause[name];delete state.until[name];
         finish(name,(event.login?'自动登录':'已刷新')+' · '+count+' 篇 · '+clock(Date.now()));
       }catch{finish(name,'写入失败，已保留原数据',true);}
       return;
     }
     const messages={incomplete:'列表不完整，请在官网清除筛选、展开全部或进入作者控制台后读取',unsupported:'请升级 Android System WebView 以使用多账号',unavailable:'官网服务暂不可用（HTTP 503），请稍后刷新',limit:'官网访问受限',verify:verifyHint,denied:'登录失败，请检查账号或密码',manual:manualHint,timeout:'等待超时，请重试',offline:'网络异常，请稍后刷新',error:'未读取到投稿，请在官网确认',locked:platform==='linux'?unlockHint:'安全存储不可用，请重新设置'};
     const msg=name==='BMJ'&&event.reason==='manual'?'请在 BMJ 官网核对稿号或重新授权 ORCID':messages[event.reason]||messages.error;
     if(event.reason==='limit')state.until[provider(name)]=state.until[name]=Date.now()+Math.max(30000,Number(event.retry)||300000);
     if(['verify','denied','manual','locked'].includes(event.reason))state.pause[name]=msg;
     finish(name,msg,true);
   }
 };
 window.manualSaved=(name,n,journal='')=>{
    if(!names.includes(name)&&!extra(name))return;
    if(name==='Elsevier'){
      state.messages[name]='手动读取 · '+n+' 篇 · '+clock(Date.now());
      save();draw();return;
    }
    delete state.pause[name];delete state.until[name];
    waiting=waiting.filter(k=>k!==name);
    if(name==='Springer Nature')state.springerSession=true;
    if((dashboard(name)||platform==='linux')&&!state.accounts[name])state.sessions[name]=true;
    finish(name,(name==='ScholarOne'&&journal?journal:'官网读取')+' · '+n+' 篇 · '+clock(Date.now()));
    if((platform==='linux'&&name!=='BMJ'&&name!=='ScholarOne')||!dashboard(name)||state.accounts[name])post({cmd:'verified',name});
 };
 window.elsevierStatus=(msg,ok)=>{
   state.messages.Elsevier=msg;state.failed.Elsevier=!ok;
   if(ok)state.last.Elsevier=Date.now();
   save();draw();
 };
 if(platform==='linux')window.linuxHost.tick=tick;
 const wake=()=>{if(!document.hidden)tick();};
 document.addEventListener('visibilitychange',wake);
 window.addEventListener('focus',wake);
 setInterval(tick,30000);
 window.addEventListener('paperdeck-cleared',()=>{
   state.messages={};state.failed={};state.sessions={};waiting=waiting.filter(n=>!dashboard(n));save();draw();
 });
 draw();post({cmd:'init'});
})();
