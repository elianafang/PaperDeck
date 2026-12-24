'use strict';
// Runs only in the bundled local UI. No website has access to this channel.
(() => {
 const names=['OpenReview','IEEE','Elsevier'], id='paperdeck.auto.1';
 let state={period:30,install:true,accounts:{},pause:{},until:{},last:{},messages:{}};
 try{Object.assign(state,JSON.parse(localStorage.getItem(id)||'{}'));}catch{}
 // Presence comes from native secure storage. No credentials in web storage.
 let ready=false, active='', waiting=[], updating=false, available='', updateText='检查更新',lastCheck=0;
 const save=()=>{try{localStorage.setItem(id,JSON.stringify(state));}catch{notice('无法保存刷新设置');}};
 const post=data=>{
   if(platform==='android')window.PaperDeck.post(JSON.stringify(data));
   else window.chrome.webview.postMessage(JSON.stringify(data));
 };
 const refresh=button('↻ 刷新',()=>queue(names,true),'subtle');
 refresh.id='refresh-now'; $('more').before(refresh);
 const card=E('div','','auto-card');
 $('sources').after(card);
 const update=button('检查更新',()=>check(true),'update-link');
 const summary=E('div','','auto-summary');
 const version=E('span','PaperDeck v__VERSION__');
 summary.append(version,update);card.after(summary);
 $('foot').textContent='登录信息由系统在本机加密保存。需要安全验证时，请通过「官网」手动完成。';
 const pad=v=>String(v).padStart(2,'0');
 const clock=t=>{let d=new Date(t);return [d.getHours(),d.getMinutes(),d.getSeconds()].map(pad).join(':');};
 function draw(){
   refresh.disabled=!!active||!ready;
   refresh.textContent=active?'刷新中…':'↻ 刷新';
   const conference=E('div','','sync-row'),journals=E('div','','sync-row');
   card.replaceChildren(conference,journals);
   for(const name of names){
     const until=state.until[name]||0;
     const msg=active===name?'正在刷新…':until>Date.now()?'访问受限，'+new Date(until).toLocaleString()+' 后可刷新':
       state.pause[name]||state.messages[name]||(state.accounts[name]?'已连接':'未设置');
     const cell=button('',()=>{
       show(name+' · 刷新状态');
       $('view').append(E('p',msg));
     },'sync-cell');
     cell.title=name+' · '+msg;
     cell.append(E('b',name),E('span',msg,active!==name && (state.pause[name]||until>Date.now())?'warn':''));
     (name==='OpenReview'?conference:journals).append(cell);
   }
   update.textContent=available?'更新至 '+available:updateText;update.disabled=updating;
   if($('check-now')){$('check-now').textContent=update.textContent;$('check-now').disabled=updating;}
 }
 function pref(){
   const area=E('section','','auto-settings');
   area.append(E('h3','自动登录与刷新'));
   for(const n of names){
     const row=button(n+'　'+(state.accounts[n]?'已保存 · 管理':'设置'),()=>editLogin(n),'wide');area.append(row);
   }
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
   menu.prepend(checkBtn);
   area.append(E('h3','软件更新'),opt,E('p','启动时和每 12 小时检查一次，空闲时安装。'+(platform==='android'?'安装时可能需要系统确认。':'安装后会重新启动应用。')),E('div','','divider'));
   $('settings').after(area);$('about').textContent='PaperDeck __VERSION__ Beta · '+platform+' · 请定期备份投稿。';
 }
 $('more').addEventListener('click',pref);
 function editor(title){
   if(!modal.open)show(title);
   else{$('modal-title').textContent=title;$('view').replaceChildren();$('error').textContent='';modal.scrollTop=0;}
 }
 function editLogin(name){
   editor(name+(name==='Elsevier'?' 追踪链接':' 自动登录'));
   const view=$('view'), form=E('form'), account=E('input'), password=E('input');
   const tracker=name==='Elsevier';
   view.append(E('p',tracker?'保存邮件中的完整追踪链接，自动刷新这篇稿件。':'只在此设备保存。会话过期后最多自动提交一次，验证失败时请手动处理。'));
   const label=E('label',tracker?'追踪链接':'账号或邮箱');
   account.type=tracker?'url':'text';account.autocomplete='off';account.required=true;account.maxLength=512;account.spellcheck=false;
   account.placeholder=state.accounts[name]?'已保存，重新填写可替换':tracker?'https://track.authorhub.elsevier.com/?uuid=…':'请输入账号';
   label.append(account);form.append(label);
   if(!tracker){
     const pass=E('label','密码'),line=E('div','','credential-line');
     password.type='password';password.required=true;password.maxLength=1024;password.autocomplete='off';
     const eye=button('显示',()=>{const hidden=password.type==='password';password.type=hidden?'text':'password';eye.textContent=hidden?'隐藏':'显示';});
     line.append(password,eye);pass.append(line);form.append(pass);
   }
   const submit=E('button',tracker?'保存并刷新':'保存并登录','primary wide');submit.type='submit';
   form.append(submit);view.append(form);
   form.onsubmit=e=>{
     e.preventDefault();
     let username=account.value.trim();
     if(active){$('error').textContent='请在刷新完成后保存。';return;}
     if(tracker){
       let url;try{url=new URL(username);}catch{}
       const uuid=url?.searchParams.get('uuid')||'';
       if(url?.origin!=='https://track.authorhub.elsevier.com'||!/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(uuid)){
         $('error').textContent='请检查 Elsevier 追踪链接。';return;
       }username=uuid;
     }
     if(!username)return;
     submit.disabled=true;post({cmd:'save',name,username,password:password.value});
     password.value='';account.value='';modal.close();
   };
   if(state.accounts[name])view.append(button('移除本机自动登录信息',()=>{
     if(active){$('error').textContent='请在刷新完成后移除。';return;}
     if(confirm('移除 '+name+' 自动登录信息？已打开的官网会话需在官网退出。')){
       post({cmd:'forget',name});modal.close();
     }
   },'danger wide'));
   if(!tracker)view.append(button('改用官网手动登录',()=>{modal.close();connect(names.indexOf(name));},'wide'));
 }
 [...$('sources').children].forEach((node,i)=>{
   node.querySelector('button').textContent=i===2?'单次读取':'官网';
   node.append(button('设置',()=>editLogin(names[i])));
 });
 function queue(list,manual=false){
   if(!ready)return;
   let any=false;
   for(const name of list){
     if(!state.accounts[name])continue;
     any=true;
     if(state.until[name]>Date.now()||state.pause[name]||name===active||waiting.includes(name))continue;
     if(manual||Date.now()-(state.last[name]||0)>=state.period*60000)waiting.push(name);
   }
   if(manual && !waiting.length&&!active){
     notice(any?'请查看各平台的登录或限流提示。':'请先在下方设置投稿账号或追踪链接。');
     $('connections').scrollIntoView({block:'center'});
   }
   pump();draw();
 }
 function pump(){
   if(active || !waiting.length || document.hidden)return;
   active=waiting.shift();state.last[active]=Date.now();save();draw();
   post({cmd:'sync',name:active});
 }
 function check(manual){
   if(updating)return;
   if(available){
     if(active||waiting.length||(!manual&&(!state.install||modal.open||document.hidden||hasDraft())))return;
     if(manual&&!confirm('安装 PaperDeck '+available+'？请先保存编辑中的内容。'))return;
     if(modal.open)modal.close();updating=true;available='';updateText='正在验证安装包…';draw();post({cmd:'install'});return;
   }
   lastCheck=Date.now();updating=true;updateText='检查中…';draw();post({cmd:'check'});
 }
 function tick(){
   if(!ready||document.hidden)return;
   pump();
   if(state.period)queue(names);
   if(!lastCheck || Date.now()-lastCheck>=12*3600000 || Date.now()<lastCheck){
     if(!updating){available='';check(false);}
   }else if(available&&state.install&&!modal.open&&!active)check(false);
   draw();
 }
 function finish(name,msg){
    state.last[name]=Date.now();state.messages[name]=msg;
    if(name===active)active='';
    save();draw();pump();
 }
 window.portableEvent=event=>{
   const {kind,name}=event;
   if(kind==='init'){
     state.accounts=event.accounts;
     ready=true;draw();tick();return;
   }
   if(kind==='update'){
     updating=false;available=event.version||'';updateText=event.message||'检查更新';draw();
     if(available&&state.install&&!document.hidden)check(false);
     return;
   }
   if(!names.includes(name))return;
   if(kind==='saved'||kind==='forgotten'){
     const saved=kind==='saved';
     state.accounts[name]=saved;delete state.pause[name];delete state.messages[name];delete state.last[name];
     save();draw();notice(name+(saved?' 已在本机加密保存':' 自动登录信息已移除'));
     if(saved)queue([name],true);
     return;
   }
   if(kind==='vaultError'){notice(name+' 保存失败，请检查设备的安全存储。');return;}
   if(kind==='result'){
     if(event.reason==='ok'){
       try{
         const rows=JSON.parse(event.data).rows;
         if(!Array.isArray(rows)||rows.some(p=>p.source!==name))throw Error();
         savePapers(rows);
         delete state.pause[name];delete state.until[name];
         finish(name,clock(Date.now())+' · '+rows.length+' 条 · '+(event.login?'自动登录':'已刷新'));
       }catch{finish(name,'写入失败，已保留原数据');}
       return;
     }
     const messages={limit:'官网访问受限',verify:'需要安全验证，请打开官网',denied:'登录失败，请检查账号或密码',manual:'请打开官网完成登录和读取',timeout:'等待超时，请重试',offline:'网络异常，请稍后刷新',error:'未读取到投稿，请在官网确认',locked:'安全存储不可用，请重新设置'};
     const msg=messages[event.reason]||messages.error;
     if(event.reason==='limit')state.until[name]=Date.now()+Math.max(30000,Number(event.retry)||300000);
     if(['verify','denied','manual','locked'].includes(event.reason))state.pause[name]=msg;
     finish(name,msg);
   }
 };
 const savePapers=window.applySyncedRows;
 window.manualSaved=(name,n)=>{
    if(!names.includes(name))return;
    delete state.pause[name];delete state.until[name];
    finish(name,clock(Date.now())+' · '+n+' 条 · 官网读取');
    post({cmd:'verified',name});
 };
 const wake=()=>{if(!document.hidden)tick();};
 document.addEventListener('visibilitychange',wake);
 window.addEventListener('focus',wake);
 setInterval(tick,30000);
 draw();post({cmd:'init'});
})();
