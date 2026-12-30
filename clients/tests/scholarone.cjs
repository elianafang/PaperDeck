// Pass prepared Windows, Android and Linux asset directories. All pages are synthetic.
'use strict';
const {chromium}=require('playwright');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const origin='https://mc.manuscriptcentral.com/';
const table=(content)=>'<h1>Author Dashboard</h1><h2>Submitted Manuscripts</h2><table><tr>'+
 ['Status','ID','Title','Created','Submitted','Last Updated','Reviewers Invited','Invitations Accepted','Reviews Completed','Review Round']
  .map(k=>'<th>'+k+'</th>').join('')+'</tr>'+content+'</table>';
const item=(id,status='Under Review',data=true)=>'<tr><td>ADM: Example<br>'+status+'</td><td>'+id+
 '</td><td>Example '+id+'<br><a>View Submission</a></td><td>1 Jan 2025</td><td>3-May-2026</td>'+
 (data?'<td>2026-06-05</td><td>3+</td><td>2</td><td>0</td><td>1</td>':'')+'</tr>';
async function test(browser,dir){
 const page=await browser.newPage({serviceWorkers:'block',timezoneId:'America/Los_Angeles',viewport:{width:390,height:840}});
 page.setDefaultTimeout(4000);
 const errors=[];
 page.on('pageerror',e=>errors.push(e.message));
 let html='';
 await page.route('**/*',r=>{
   const u=new URL(r.request().url());
   if(u.pathname.startsWith('/connect/'))return r.fulfill({status:204});
   if(u.origin==='https://paperdeck.local')return r.fulfill({path:path.join(dir,'ui',path.basename(u.pathname))});
   return r.fulfill({contentType:'text/html; charset=utf-8',body:'<main>'+html+'</main>'});
 });
 const load=async(body,site='heart')=>{html=body;await page.goto(origin+site)};
 const script=n=>fs.readFileSync(path.join(dir,n+'.js'),'utf8');
 const read=async(site='heart',sync=false)=>{
   const result=await page.evaluate(script('reader').replaceAll('__RUN_ID__','test').replaceAll('__SCHOLAR_SITE__',site).replaceAll('__SCHOLAR_MODE__',sync?'sync':'manual'));
   return result?JSON.parse(result):null;
 };
 const probe=()=>page.evaluate(script('probe').replaceAll('__PROVIDER__','ScholarOne'));
 const id='TEST-001';
 const list=table(item(id)+item(id+'.R2')+item(id+'.R1'));
 for(const [site,title] of Object.entries({bmj:'The BMJ',bmjopen:'BMJ Open',bmjcasereports:'BMJ Case Reports',heart:'Heart',thorax:'Thorax',gut:'Gut','demo-2':'demo-2'})){
   await load(list,site+'?session=dummy');
   assert.equal(await probe(),'read');
   const payload=await read(site);
   assert.equal(payload.rows.length,1);
   assert.deepEqual(payload.rows[0],{source:'ScholarOne',scholarSite:site,publication:title,number:id+'.R2',status:'Under Review',
     title:'Example '+id+'.R2',submittedAt:Date.parse('2026-05-03')/1000,statusUpdatedOn:'2026-06-05',
     reviewRound:'1',revision:'R2',reviewsCompleted:'0',reviewsAccepted:'2',reviewsInvited:'3+'});
   assert(!JSON.stringify(payload).includes('dummy'));
 }
 await load(table(item(id)).replace('2026-06-05','5-Jun-2026 13:45 UTC'));
 assert.equal((await read()).rows[0].statusUpdatedOn,'2026-06-05 13:45 UTC');
 await load(list);
 const first=await read();
 assert((await read('gut')).error);
 await load(table(item(id+'R1','With Editor',false)),'gut');
 const second=await read('gut');
 assert.equal(second.rows[0].revision,'R1');
 for(const key of ['reviewRound','reviewsCompleted','reviewsAccepted','reviewsInvited','statusUpdatedOn'])
   assert(!Object.hasOwn(second.rows[0],key));
 await load(table(item(id+'.R3','Accepted',true)));
 const third=await read();
 for(const bad of [list.replace('Author Dashboard','Reviewer Center'),list.replace('Author Dashboard','Editor Dashboard'),table(item(id,'')),table(item(id)+item('')),'<input type=password>'+list]){
   await load(bad);assert((await read()).error);
 }
 assert.equal(await probe(),'manual');
 await load('429 Too many requests');assert.equal(await probe(),'limit');
 await load('<a href="#">Author</a>');
 await page.evaluate(()=>document.querySelector('a').onclick=e=>{e.preventDefault();window.followed=true;});
 assert((await read()).error);assert(!(await page.evaluate(()=>window.followed)));
 assert.equal(await read('heart',true),null);
 assert(await page.evaluate(()=>window.followed));
 await load('<h1>Author Center</h1><a href="#">Submitted Manuscripts</a>');
 await page.evaluate(html=>document.querySelector('a').onclick=e=>{e.preventDefault();document.querySelector('main').innerHTML=html;},list);
 assert.equal(await read('heart',true),null);
 assert.deepEqual(await read('heart',true),first);
 await page.addInitScript(()=>{
   window.sent=[];
   const send=s=>sent.push(JSON.parse(s));
   window.PaperDeck={post:send};window.chrome=window.chrome||{};window.chrome.webview={postMessage:send};
   window.webkit={messageHandlers:{paperdeck:{postMessage:send}}};
 });
 await page.goto('https://paperdeck.local/index.html');
 const platform=await page.locator('html').getAttribute('data-platform');
 await page.evaluate(()=>{portableEvent({kind:'init',accounts:{}});connect(Deck.sources.indexOf('ScholarOne'))});
 assert.equal(await page.locator('#view select option').count(),7);
 await page.locator('#view select').selectOption('');
 const input=page.locator('#view input');
 for(const invalid of ['http://mc.manuscriptcentral.com/heart','https://mc.manuscriptcentral.com.evil.org/heart','../test','https://mc.manuscriptcentral.com/heart?session=foo']){
   await input.fill(invalid);await page.locator('#view button').click();
   assert(await input.evaluate(e=>!e.validity.valid));
 }
 await input.fill('https://mc.manuscriptcentral.com/demo-2');
 const [dest]=await Promise.all([page.waitForRequest('https://paperdeck.local/connect/scholarone/demo-2'),
   page.locator('#view button').click()]);
 assert(dest.url().endsWith('/demo-2'));
 await page.goto('https://paperdeck.local/index.html');
 await page.evaluate(()=>portableEvent({kind:'init',accounts:{}}));
 const receive=data=>page.evaluate(data=>receivePapers(JSON.stringify(data),'ScholarOne'),data);
 assert(await receive(first));assert(await receive(second));assert(await receive(third));assert(await receive(first));
 const local=()=>page.evaluate(()=>records.filter(p=>p.source==='ScholarOne'));
 let saved=await local();
 assert.equal(saved.length,2);
 assert.equal(saved[0].revision,'R3');
 assert.equal(await page.evaluate(()=>JSON.stringify(localStorage).includes('session=dummy')),false);
 assert.equal(saved[0].status,'accepted');
 assert.equal(saved[0].reviewsCompleted,'0');
 assert.equal(saved[1].reviewsCompleted,undefined);
 assert.deepEqual(await page.evaluate(()=>scholarPlan()),['heart','gut']);
 await page.reload();
 assert.deepEqual(await local(),saved);
 await page.evaluate(()=>{portableEvent({kind:'init',accounts:{}});document.getElementById('refresh-now').click()});
 const plan=()=>page.evaluate(()=>sent.filter(x=>x.cmd==='sync'&&x.name==='ScholarOne').map(x=>x.article));
 const reply=(reason,payload)=>page.evaluate(([reason,data])=>portableEvent({kind:'result',name:'ScholarOne',reason,data:JSON.stringify(data)}),[reason,payload]);
 assert.deepEqual(await plan(),['heart']);
 await reply('manual');assert.deepEqual(await plan(),['heart','gut']);
 await reply('ok',second);
 assert.deepEqual(await local(),saved);
 assert(await page.evaluate(()=>document.body.innerText.includes('修订版 R3')));
 assert(await page.evaluate(()=>document.body.innerText.includes('第 1 轮评审')));
 await page.evaluate(()=>save([]));assert.deepEqual(await page.evaluate(()=>scholarPlan()),[]);
 assert.deepEqual(errors,[]);
 console.log('PASS',platform,'ScholarOne · journal, roles, fields, session refresh, revisions, removal');
 await page.close();
}
(async()=>{
 assert.ok(process.argv.length>2);
 const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'});
 try{for(const dir of process.argv.slice(2))await test(browser,dir)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
