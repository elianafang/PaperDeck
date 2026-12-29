// Use the asset directories from tools/prepare.py. All URLs are fulfilled locally.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require('playwright');
const D=require('../shared/model.js');
const id='00000000-0000-4000-8000-000000000001';
const hub='https://track.authorhub.elsevier.com/?uuid='+id, cn='https://webapps.elsevier.cn/st-wechat/';
const em='https://www.editorialmanager.com/demo/';
const wrapped='https://nam01.safelinks.protection.outlook.com/?url='+encodeURIComponent(hub)+'&data=omit';
for(const v of [hub,id,wrapped,'Track your submission: <'+hub+'>',hub.replace('uuid','UUID')+'&utm_source=new'])
  assert.equal(D.elsevierLink(v),null);
for(const v of [hub+' '+hub,hub+'&uuid='+id,wrapped+'&url='+hub,hub.replace('https:','http:'),hub.replace('https://','https://user@'),
  hub.replace('.com/','.com:8080/'),hub.replace('.com/','.com.fake/'),'https://other.example/?uuid='+id,
  cn+'manuscript-status?id=X&id=Y',cn+'manuscript-status?id=A%2FB','https://evil.org/'+id,'https://www.editorialmanager.com/../x.asp','foo'])
  assert.equal(D.elsevierLink(v),null);
assert.equal(D.elsevierLink(cn+'manuscript-query'),'elsevier-cn');
assert.equal(D.elsevierLink(cn+'manuscript-status?id=X_12&session=omit'),'elsevier-cn/X_12');
assert.equal(D.elsevierLink(em+'l.asp?i=discard'),'elsevier-em/demo');
const card=(name,value)=>'<div data-cy="details-'+name+'">'+value+'</div>';
const result=card('manuscript-title','Example paper')+card('manuscript-status','当前进度： <span>Under Review</span>')+
 card('manuscriptnumber','Manuscript Number <span>ABC-001</span>')+card('journalname','期刊 <span>Journal A</span>')+
 card('history-submissiondate','提交日期 2026年2月4日')+card('amount-reviewersCompleted','评审完成 2+')+
 card('amount-reviewersInvited','发出评审邀请 * 3+')+card('firstauthor','******')+'<input value="not-imported">';
const table='<h1>Submissions Being Processed</h1><table><tr><th>Action</th><th>Current Status</th><th>Title</th>'+
 '<th>Status Date</th><th>Manuscript Number</th><th>Initial Date Submitted</th></tr>'+
 '<tr><td>Edit</td><td>Required Reviews Complete</td><td>Example paper</td><td>May 12, 2026</td><td>ABC-001</td><td>Feb 4, 2026</td></tr>'+
 '<tr><td>View</td><td>With Editor</td><td>Second paper</td><td>May 13, 2026</td><td>ABC-002</td><td>May 10, 2026</td></tr></table>';
async function verify(browser,dir) {
 const page=await browser.newPage({viewport:{width:360,height:760}}),errors=[];
 page.on('pageerror',e=>errors.push(e.message));
 let html='';
 await page.route('**/*',r=>{
   const u=new URL(r.request().url());
   if(u.hostname==='paperdeck.local'){
     if(u.pathname.startsWith('/connect/'))return r.fulfill({status:204});
     return r.fulfill({path:path.join(dir,'ui',path.basename(u.pathname))});
   }
   return r.fulfill({contentType:'text/html;charset=utf-8',body:u.pathname.endsWith('list.asp')?table:html});
 });
 const reader=fs.readFileSync(path.join(dir,'reader.js'),'utf8');
 async function check(url,body){
   html=body;await page.goto(url);
   const json=await page.evaluate(reader);
   return json?JSON.parse(json):null;
 }
 const status=cn+'manuscript-status?id=test';
 assert.ok((await check(cn+'manuscript-query',result)).error);
 assert.ok((await check(status,'验证中')).error);
 assert.equal((await check(status,'Too Many Requests <div>Verify you are human</div>')).limited,true);
 const puzzle='<iframe title="Security challenge" width="280" height="80"></iframe>';
 assert.equal((await check(status,result+puzzle)).verification,true);
 assert.equal((await check(status,result+puzzle.replace('<iframe','<iframe hidden'))).rows.length,1);
 assert.equal((await check(status,result.replace('Example paper','A Security Check for Agents'))).rows.length,1);
 assert.ok((await check(status,result.replace('details-journalname','missing'))).error);
 assert.ok((await check(status.replace('.cn/','.cn.fake/'),result)).error);
 const data=await check(status,result);
 assert.equal(data.rows[0].number,'ABC-001');
 assert.equal(data.rows[0].submittedOn,'2026-02-04');
 assert.equal(data.rows[0].reviewsCompleted,'2+');
 assert.equal(data.rows[0].reviewsInvited,'3+');
 assert.doesNotMatch(JSON.stringify(data),/not-imported|[*]{3}|id=test|https:/);
 const sample=await check(status,result.replace('评审完成 2+','评审完成 0').replace('发出评审邀请 * 3+','发出评审邀请 * 1')
   +'<div>更新时间：<span>2026年12月29日</span></div><div>接受评审邀请：1</div>');
 const [restored]=D.restore(JSON.parse(JSON.stringify(D.merge([],sample.rows,true))));
 assert.deepEqual([restored.venue,restored.detail,restored.date,restored.statusUpdatedOn,
   restored.reviewsCompleted,restored.reviewsAccepted,restored.reviewsInvited],
   ['Journal A','Under Review','2026-02-04','2026-12-29','0','1','1']);
 const revision={source:'Elsevier',publication:restored.venue,title:restored.title,number:restored.number+'R2',status:'Under Review'};
 const [newer,...rest]=D.merge([{...restored,note:'retain'}],[revision],true);
 assert.deepEqual([newer.number,newer.note,rest.length],[revision.number,'retain',0]);
 assert.deepEqual(D.merge([newer],[{...revision,number:restored.number+'R1',status:'Rejected'}],true),[newer]);
 assert.equal(D.merge([newer],[{...revision,number:restored.number+'R3',publication:'Another journal'}],true).length,2);
 const partial=await check(status,result.replace(card('amount-reviewersCompleted','评审完成 2+'),'')+
   '<div>接受评审邀请：0</div><div>更新时间：2026年2月31日</div>');
 const [missing]=D.merge([restored],partial.rows,true);
 assert.deepEqual([missing.reviewsCompleted,missing.reviewsAccepted,missing.reviewsInvited,missing.statusUpdatedOn],
   [undefined,'0','3+',undefined]);
 const rows=await check(em,'<iframe src="list.asp"></iframe>');
 assert.equal(rows.rows.length,2);assert.equal(rows.rows[0].submittedOn,'Feb 4, 2026');
 assert.ok((await check(em,table.replace('Submissions Being Processed','Reviewer Main Menu'))).error);
 let db=D.merge([],data.rows,true);db[0].note='retain me';
 db=D.merge(db,rows.rows,true);assert.equal(db.length,2);assert.equal(db[0].note,'retain me');
 assert.equal(db[0].date,'2026-02-04');assert.equal(db[0].venue,'Journal A');assert.equal(db[0].detail,'Required Reviews Complete');
 assert.equal(db[0].statusUpdatedOn,'2026-05-12');
 const classic=await check(hub,'<h1>Track your submission</h1><div class="title"><h2 style="display:none">Article Title</h2>Example paper</div><div class="statusstate"><div>Under Review</div></div><p>Manuscript Details</p><p>Journal: Journal A</p><p>Manuscript number: ABC-001</p>');
 assert.ok(classic.error && !classic.rows);
 await page.addInitScript(()=>{
   window.messages=[];
   const post=payload=>window.messages.push(JSON.parse(payload));
   window.PaperDeck={post};window.chrome=window.chrome||{};window.chrome.webview={postMessage:post};
   if(location.hostname==='paperdeck.local')localStorage.setItem('paperdeck.auto.1',JSON.stringify({
     accounts:{Elsevier:true},pause:{Elsevier:'请验证'},sessions:{Elsevier:true},failed:{Elsevier:true}
   }));
   window.webkit={messageHandlers:{deck:{postMessage(){}}}};
   if(location.hostname==='paperdeck.local')localStorage.setItem('paperdeck.authorGuide','done');
 });
 await page.goto('https://paperdeck.local/index.html');
 const platform=await page.locator('html').getAttribute('data-platform');
 await page.evaluate(()=>{
   if(window.portableEvent){
     window.portableEvent({kind:'init',accounts:{Elsevier:true}});
     document.getElementById('refresh-now').click();
   }
   for(const d of document.querySelectorAll('dialog[open]'))d.close();
   connect(2);
 });
 const dialog=page.locator('#modal');
 assert.doesNotMatch(await dialog.innerText(),/追踪码|追踪链接|UUID/i);
 if(platform!=='ios'){
   assert.equal(await page.evaluate(()=>window.messages.some(m=>m.name==='Elsevier')),false);
   const auto=await page.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.auto.1')));
   assert.ok(!auto.accounts.Elsevier && !auto.sessions.Elsevier && !auto.pause.Elsevier && !auto.failed.Elsevier);
 }
 await dialog.locator('summary').click();
 await dialog.locator('[data-els=link]').fill(hub);
 await dialog.getByRole('button',{name:'打开链接'}).click({timeout:3500});
 assert.match(await dialog.locator('.els-message').innerText(),/详情页/);
 const cta=dialog.getByRole('button',{name:'查询',exact:true});
 assert.ok(await cta.isVisible());
 if(platform==='ios'){
   await page.evaluate(()=>{document.getElementById('modal').close();document.getElementById('more').click();document.getElementById('elsevier-once').click();window.busySync(true);});
   assert.equal(await page.locator('#tracker-once button:enabled').count(),0);
   await page.evaluate(()=>window.busySync(false));
   assert.ok(await page.locator('#tracker-once button:enabled').count()>=4);
 }
 const fixture=await page.evaluate(samples=>{
   const group=document.createElement('div');
   group.id='progress-check';
   document.body.append(group);
   for(const row of samples)appendPaper(group,{...row,active:true,authorRoles:[]},true);
   return Array.from(group.querySelectorAll('.elsevier-paper'),paper=>({
     dates:paper.querySelector('.elsevier-dates').textContent,
     counts:[...paper.querySelectorAll('.elsevier-progress b')].map(b=>b.textContent),
     status:paper.querySelector('.paper-state').textContent,
     fits:paper.scrollWidth<=paper.clientWidth+1 && paper.clientWidth>0
   }));
 },[restored,missing]);
 assert.deepEqual(fixture[0],{dates:'提交日期 2026-02-04更新时间 2026-12-29',counts:['0','1','1'],status:'Under Review',fits:true});
 assert.deepEqual(fixture[1].counts,['—','0','3+']);
 await page.evaluate(()=>document.getElementById('progress-check').remove());
 if(platform!=='ios'){
   await cta.click();
   assert.match(await dialog.locator('.els-message').innerText(),/确认授权/);
 }
 assert.deepEqual(errors,[]);
 console.log('PASS',platform,'retired UUID blocked, safe links, China query and result, author frames, dates, duplicate merge, verification, official route');
 await page.close();
}
(async()=>{
 const b=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-sync','--disable-extensions']});
 try{assert.ok(process.argv.length>2);for(const d of process.argv.slice(2))await verify(b,d);}
 finally{await b.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
