// Exercise the packaged dashboard and the actual generated adapter in separate pages.
// Bridge transports are simulated. All pages, including verification, are fulfilled locally.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const query='https://webapps.elsevier.cn/st-wechat/manuscript-query';
const result=query.replace('-query','-status?id=Local_Test-987');
const input=(id,name)=>'<input type="text" id="'+id+'" data-cy="query-input-'+name+'">';
const form=input('manuscriptNumber','number')+input('lastName','last-name')+input('firstName','first-name')+
 '<input type="checkbox" data-cy="query-checkbox-terms">'+
 '<a data-cy="query-link-terms" href="https://www.elsevier.cn/legal/elsevier.com-terms-and-conditions-chinese">terms</a>'+
 '<a data-cy="query-link-privacy" href="https://www.elsevier.cn/legal/privacy-policy-zh-cn">privacy</a>'+
 '<button id="query" data-cy="query-button-submit" onclick="window.clicks=(window.clicks||0)+1">查询</button>';
const card=(key,text)=>'<div data-cy="details-'+key+'">'+text+'</div>';
function detail(n=0,status='Under Review',number='TEST-D-01R2'){
 return card('manuscript-title','An offline fixture')+card('manuscript-status','当前进度： <span>'+status+'</span>')+
  card('manuscriptnumber','Manuscript Number <span>'+number+'</span>')+card('journalname','期刊 <span>Test Journal</span>')+
  card('history-submissiondate','提交日期 2026年2月4日')+card('manuscript-updatedate','更新时间 2026年12月29日')+
  card('amount-reviewersCompleted','评审完成 '+n)+card('amount-reviewersAccepted','接受评审邀请 1')+
  card('amount-reviewersInvited','发出评审邀请 * 3+');
}
async function test(browser,dir){
 const context=await browser.newContext({viewport:{width:375,height:812},serviceWorkers:'block'});
 const home=await context.newPage(),site=await context.newPage(),errors=[];
 for(const p of [site,home])p.on('pageerror',e=>errors.push(e.message));
 let html=form;
 await context.route('**/*',route=>{
   const url=new URL(route.request().url());
   if(url.hostname==='paperdeck.local')return route.fulfill({path:path.join(dir,'ui',path.basename(url.pathname))});
   if([query,result].includes(url.href))return route.fulfill({contentType:'text/html; charset=utf-8',body:html});
   return route.abort();
 });
 const step=fs.readFileSync(path.join(dir,'elsevier-step.js'),'utf8');
 const evalStep=params=>site.evaluate('('+step+')('+JSON.stringify(params)+')');
 const show=async(url,body)=>{html=body;await site.goto(url)};
 await show(query,form.replace('privacy-policy-zh-cn','different-policy'));
 const values=['TEST-D-01R2','FakeSurname','FakeGiven'];
 assert.equal(JSON.parse(await evalStep({phase:'fill',values,consent:true})).kind,'blocked');
 assert.equal(await site.locator('#lastName').inputValue(),'');
 const calls=[],alerts=[];
 let key,mode='challenge',submitted=0,shows=0,stops=0;
 const deliver=(ticket,value)=>home.evaluate(([ticket,value])=>window.elsevierEvent(ticket,value),[ticket,value]);
 async function command({action,ticket,payload}){
   if(action==='permission')return;
   if(action==='notify'){alerts.push(payload);return}
   if(action==='open'){
     assert.ok(!key);key=ticket;calls.push(payload);
     assert.ok(['','Local_Test-987'].includes(payload));
     if(!payload)await show(query,form);
     else if(mode==='expired')await show(query,form);
     else if(mode==='cancel')await show(result,'<h2>安全验证</h2>');
     else if(mode==='limit')await show(result,'<div role="alert">请求过于频繁，请稍后再试</div>');
     else if(mode==='wrong')await show(result,detail(4,'Accepted','TEST-D-02'));
     else await show(result,detail(1,mode==='status'?'Required Reviews Complete':'Under Review'));
     return deliver(ticket,'{"kind":"opened"}');
   }
   assert.equal(key,ticket);
   if(action==='show'){
     shows++;
     if(mode==='challenge')await show(result,detail());
     return;
   }
   if(action==='stop'){stops++;key=null;return}
   assert.equal(action,'poll');
   const args=JSON.parse(payload);
   if(args.values)assert.deepEqual(args.values,values);
   if(args.phase==='direct')assert.deepEqual(args,{phase:'direct'});
   const raw=await evalStep(args);
   const r=JSON.parse(raw);
   if(r.kind==='sent'){
     submitted++;
     assert.equal(await site.evaluate(()=>window.clicks),1);
     assert.equal(await site.locator('#manuscriptNumber').inputValue(),values[0]);
     if(mode==='challenge')await site.evaluate(()=>document.body.innerHTML='<h1>安全验证</h1>');
     else if(mode==='error')await site.evaluate(()=>document.body.innerHTML='<div role="alert">未查询到稿件，请核对稿件信息</div>');
     else await show(result,detail(1,'Required Reviews Complete'));
   }
   return deliver(ticket,raw);
 }
 await home.exposeFunction('toHost',d=>command(d).catch(e=>errors.push(e.stack)));
 await home.addInitScript(()=>{
    localStorage.setItem('paperdeck.authorGuide','done');
    const post=raw=>{
       const d=typeof raw==='string'?JSON.parse(raw):raw;
       if(d.cmd==='elsevier')void window.toHost(d);
    };
    window.PaperDeck={post};window.chrome=window.chrome||{};window.chrome.webview={postMessage:post};
    window.webkit={messageHandlers:{deck:{postMessage:post}}};
 });
 async function load(){
    await home.goto('https://paperdeck.local/index.html');
    await home.evaluate(()=>{window.portableEvent?.({kind:'init',accounts:{}});if(modal.open)modal.close()});
 }
 await load();
 const platform=await home.locator('html').getAttribute('data-platform');
 async function wait(f,label){
    for(let i=0;i<200;i++){
       if(errors.length)throw Error(errors.join('\n'));
       if(f())return;
       await home.waitForTimeout(40);
    }
    throw Error(platform+' '+label+' '+JSON.stringify({mode,stops,shows,submitted,calls,alerts,text:(await home.locator('body').innerText()).slice(-300)}));
 }
 const stopped=n=>wait(()=>stops===n,'missing stop '+n);
 const data=()=>home.evaluate(()=>JSON.parse(localStorage.getItem(key)));
 const refresh=()=>home.evaluate(()=>window.elsevier.refresh(false));
 const recheck=()=>home.evaluate(()=>{
    const control=document.querySelector('.elsevier-paper .els-control [role=button]');
    if(!control)throw Error('Missing recheck action in the dashboard');
    control.click();
 });
 async function fill(){
    for(const [i,k] of ['number','last','first'].entries())await home.locator('[data-els='+k+']').fill(values[i]);
    const button=home.getByRole('button',{name:'查询',exact:true});
    await button.click();
    assert.match(await home.locator('.els-message').innerText(),/确认授权/);
    await home.locator('[data-els=consent]').check();await button.click();
 }
 await home.evaluate(()=>$('more').click());
 await home.locator('[data-els=alerts]').check({timeout:2500});
 await home.evaluate(()=>modal.close());
 await home.evaluate(()=>connect(2));await fill();
 await stopped(1);
 let d=await data();assert.equal(d.papers.length,1);
 const p=d.papers[0];
 assert.deepEqual([p.number,p.venue,p.detail,p.date,p.statusUpdatedOn],['TEST-D-01R2','Test Journal','Under Review','2026-02-04','2026-12-29']);
 assert.equal(String(p.reviewsCompleted),'0');assert.equal(String(p.reviewsAccepted),'1');assert.equal(p.reviewsInvited,'3+');
 assert.equal(d.elsevier.items[0].result,'Local_Test-987');
 assert.doesNotMatch(JSON.stringify(d.papers),/Local_Test/);
 assert.doesNotMatch(await home.evaluate(()=>JSON.stringify(localStorage)),/FakeSurname|FakeGiven/);
 assert.equal(submitted,1);assert.equal(shows,1);assert.deepEqual(alerts,[]);
 mode='refresh';await load();
 const toggle=async enabled=>{await home.evaluate(()=>$('more').click());
   await home.locator('[data-els=enabled]').setChecked(enabled);
   await home.evaluate(()=>modal.close());
 };
 await toggle(false);await load();
 assert.equal(await home.evaluate(()=>window.elsevier.refresh(true)),false);
 await toggle(true);
 assert.equal(await home.evaluate(()=>window.elsevier.refresh(true,0)),false);
 await home.evaluate(()=>window.elsevier.refresh(true));
 assert.equal(calls.length,1);
 await home.evaluate(()=>{
   const old=Date.now;Date.now=()=>old()+3601000;
   try{window.elsevier.refresh(true,60);window.elsevier.refresh(true,60)}finally{Date.now=old}
 });
 await stopped(2);assert.deepEqual(alerts,['reviews']);
 assert.equal(String((await data()).papers[0].reviewsCompleted),'1');
 if(platform==='ios')await refresh();else await home.evaluate(()=>$('refresh-now').click());
 await stopped(3);assert.deepEqual(alerts,['reviews']);
 mode='status';await refresh();await stopped(4);assert.deepEqual(alerts,['reviews','status']);
 mode='cancel';await refresh();await wait(()=>shows===2,'no challenge');
 await deliver(key,'{"kind":"cancel"}');await stopped(5);
 assert.equal((await data()).elsevier.items[0].pause,'verify');
 await load();await refresh();assert.equal(calls.length,5);
 mode='status';await recheck();await stopped(6);assert.ok(!(await data()).elsevier.items[0].pause);
 mode='wrong';await refresh();await stopped(7);
 assert.equal((await data()).papers[0].detail,'Required Reviews Complete');
 mode='expired';await refresh();await stopped(8);
 assert.equal((await data()).elsevier.items[0].pause,'query');
 assert.equal(submitted,1);
 mode='error';await recheck();await fill();await stopped(9);
 assert.match(await home.locator('.els-message').innerText(),/未查询到稿件/);
 assert.equal((await data()).papers.length,1);
 await home.evaluate(()=>modal.close());
 mode='restore';await recheck();await fill();await stopped(10);
 assert.equal((await data()).papers.length,1);
 assert.equal(submitted,3);
 // A delayed result must never resurrect a row deleted while a check is in flight.
 mode='cancel';await refresh();await wait(()=>shows===3,'challenge before removal');
 const stale=key;
 await home.evaluate(()=>removeSubmission(records[0].id,false));await stopped(11);
 await deliver(stale,JSON.stringify({kind:'result',id:'Local_Test-987',paper:p}));
 assert.deepEqual((await data()).papers,[]);assert.deepEqual((await data()).elsevier.items,[]);
 mode='status';await home.evaluate(()=>connect(2));
 await home.locator('details summary').last().click();
 await home.locator('[data-els=link]').fill(result);
 await home.getByRole('button',{name:'打开链接'}).click();await stopped(12);
 assert.equal((await data()).elsevier.items[0].result,'Local_Test-987');
 assert.equal(submitted,3);
 mode='limit';await refresh();await stopped(13);
 assert.ok((await data()).elsevier.retry>Date.now());
 await load();await refresh();assert.equal(calls.length,13);
 await deliver('x'.repeat(32),'{"kind":"result","paper":{}}');
 assert.deepEqual(alerts,['reviews','status']);
 // Manual journal imports share the opt-in alert path. Missing fields do not equal zero.
 const imported={source:'Elsevier',title:'Other offline example',publication:'Journal B',number:'NEW-01',status:'Under Review',reviewsAccepted:'2'};
 const receive=row=>home.evaluate(row=>applySyncedRows([row],'Elsevier'),row);
 await receive(imported);await wait(()=>alerts.includes('new'),'new paper alert');
 await receive({...imported,reviewsAccepted:null});
 await receive({...imported,reviewsAccepted:'3'});
 await receive({...imported,reviewsAccepted:'4',status:'Accepted'});
 await wait(()=>alerts.includes('multiple'),'combined alert');
 assert.deepEqual(alerts,['reviews','status','new','multiple']);
 await deliver('','denied');assert.equal((await data()).elsevier.alerts,false);
 await receive(imported);assert.equal(alerts.length,4);
 await home.evaluate(()=>{removeSubmission(records[1].id,false);removeSubmission(records[0].id,platform==='windows')});
 d=await data();assert.equal(d.papers.length,0);assert.equal(d.elsevier.items.length,0);
 assert.deepEqual(errors,[]);
 console.log('PASS',platform,'form, consent, revision, human handoff, reload, hourly/manual, alerts, cancel/resume, mismatch, expiry, errors, rate limit, removal');
 await context.close();
}
(async()=>{
 const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-sync','--disable-extensions']});
 try{assert.ok(process.argv.length>2);await Promise.all(process.argv.slice(2).map(dir=>test(browser,dir)))}
 finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
