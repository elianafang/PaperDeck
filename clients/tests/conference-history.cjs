// Test the real packaged JS with an intercepted, offline portal and a local dashboard.
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
async function check(browser,dir,width){
 const page=await browser.newPage({viewport:{width,height:790}});
 const errors=[];
 page.on('pageerror',e=>errors.push(e.message));
 page.on('dialog',d=>d.accept());
 let html='';
 await page.route('**/*',r=>{
   const url=new URL(r.request().url());
   if(url.host==='paperdeck.local')return r.fulfill({path:path.join(dir,'ui',path.basename(url.pathname))});
   return r.request().resourceType()==='document'?r.fulfill({contentType:'text/html',body:html}):r.abort();
 });
 const go=(url,s)=>{html=s;return page.goto(url)};
 const cmt='https://cmt3.research.microsoft.com/';
 const script=v=>fs.readFileSync(path.join(dir,v+'.js'),'utf8').replaceAll('__PROVIDER__','CMT');
 const reader=script('reader'),probe=script('probe');
 const form='<form id="loginForm" method="post"><input id="emailTextbox"><input type="password" id="passwordTextbox"><button type="submit">Log In</button></form>';
 await go(cmt+'User/Login',form);
 assert.equal(await page.evaluate(probe),'credentials');
 await page.evaluate(()=>{window.count=0;document.addEventListener('submit',e=>{e.preventDefault();window.count++})});
 assert.equal(await page.evaluate(script('fill').replace('__CREDENTIAL__',JSON.stringify({username:'offline@example.invalid',password:'offline-only'}))),'sent');
 await page.waitForFunction(()=>window.count===1);
 await go('https://example.invalid/User/Login',form);
 assert.notEqual(await page.evaluate(probe),'credentials');
 await go(cmt+'User/Login',form+'<input autocomplete="one-time-code">');
 assert.notEqual(await page.evaluate(probe),'credentials');
 const read=async(s,body)=>{
   await go(cmt+s,body);
   assert.equal(await page.evaluate(probe),'read');
   assert.equal(await page.evaluate(reader),'');
   return JSON.parse(await page.evaluate(reader));
 };
 const list='<h2>Conference List</h2><button class="active">My Conferences (2)</button><table><tr><th>Name</th></tr><tr><td><a href="/A2027/">A</a></td></tr><tr><td><a href="/B2027/">B</a></td></tr><tr><td><a href="https://example.invalid/C/">C</a></td></tr></table>';
 assert.deepEqual((await read('Conference/List',list)).sites,['A2027','B2027']);
 assert.ok((await read('Conference/List',list.replace('(2)','(3)'))).error);
 assert.ok((await read('A2027/','<h1>Reviewer Console</h1>')).error);
 const table='<h2>Author Console</h2><p>1 - 1 of 1</p><table><tr><th>Paper ID</th><th>Title</th><th>Status</th></tr><tr><td>42</td><td>Reading Patterns</td><td>Accepted</td></tr></table>';
 assert.ok((await read('A2027/',table.replace('of 1','of 2'))).error);
 const a=await read('A2027/',table);
 const b=await read('B2027/',table.replace('Reading Patterns','Network Studies').replace('Accepted','Rejected'));
 assert.equal(a.rows[0].status,'accepted');assert.equal(b.rows[0].status,'rejected');
 await go('https://publishingportal.ieee.org/app/dashboard','<main><h1>My Manuscripts</h1><table><thead><tr><th>Manuscript ID</th><th>Title</th><th>Publication</th><th>Status</th></tr></thead><tbody><tr><td>TMM-2026-123</td><td>Journal fixture</td><td>IEEE TMM</td><td>Submitted</td></tr></tbody></table></main>');
 assert.equal(await page.evaluate(fs.readFileSync(path.join(dir,'probe.js'),'utf8').replaceAll('__PROVIDER__','IEEE')),'read');
 assert.equal(await page.evaluate(reader),'');
 await page.waitForTimeout(1250);
 const ieee=JSON.parse(await page.evaluate(reader));assert.equal(ieee.rows[0].number,'TMM-2026-123');
 await page.addInitScript(()=>{
   const post=()=>{};
   window.PaperDeck={post};window.chrome=window.chrome||{};window.chrome.webview={postMessage:post};
   localStorage.setItem('paperdeck.auto.1',JSON.stringify({period:0,install:false}));
 });
 await page.goto('https://paperdeck.local/index.html');
 page.setDefaultTimeout(3000);
 await page.evaluate(([a,b,ieee])=>{
   portableEvent({kind:'init',accounts:{}});
   receivePapers(JSON.stringify({rows:[...a.rows,...b.rows]}),'CMT');
   receivePapers(JSON.stringify({rows:[{...a.rows[0],status:null}]}),'CMT~'+'a'.repeat(32));
   receivePapers(JSON.stringify({rows:[{...ieee.rows[0],publication:'IEEE Transactions on Multimedia'}]}),'IEEE');
   receivePapers(JSON.stringify(ieee),'IEEE');
 },[a,b,ieee]);
 const counts=()=>page.locator('#counts b').allTextContents();
 assert.deepEqual(await counts(),['2','1','1','1']);
 assert.equal(await page.evaluate(()=>records.find(p=>p.source==='CMT'&&p.number==='42').profiles.length),2);
 assert.match(await page.locator('#list').innerText(),/会议投稿\s*CMT/);
 await page.locator('.paper.old').first().click();
 await page.locator('#remove').click();
 if(await page.locator('html').getAttribute('data-platform')==='windows')
   await page.getByRole('button',{name:'临时删除',exact:true}).click();
 assert.deepEqual(await counts(),['2','1','1','0']);
 await page.locator('#more').click();
 await page.locator('#settings [name=author]').fill('Local Draft');
 await page.getByRole('button',{name:'更新日志…'}).click();
 const q=page.locator('.history-tools input'),entries=page.locator('.release-history section');
 assert.equal(await entries.count(),39);
 assert.match(await entries.first().innerText(),/1\.2\.29/);
 assert.match(await entries.first().innerText(),/ScholarOne.*BMJ/s);
 assert.match(await entries.nth(2).innerText(),/Elsevier/);
 assert.match(await entries.nth(1).innerText(),/Frontiers.*BMJ.*CMT/s);
 assert.match(await entries.last().innerText(),/1\.0\.0/);
 assert.ok(await page.locator('#modal').evaluate(e=>e.scrollWidth<=e.clientWidth+1));
 await q.fill('v1.2.1');assert.equal(await entries.count(),1);
 await q.fill('1.2.26 ORCID');assert.equal(await entries.count(),1);
 assert.equal(await entries.locator('ul').count(),1);
 assert.equal(await entries.locator('li').count(),6);
 assert.equal(await entries.locator('li strong').count(),6);
 assert.doesNotMatch(await entries.innerText(),/初版更新|修订版/);
 assert.match(await entries.locator('li').last().innerText(),/修复稿件统计异常/);
 await q.fill('1.2.26 CMT Windows ORCID IEEE 统计');assert.equal(await entries.count(),1);
 await q.fill('missing.zzzz');assert.equal(await entries.count(),0);
 await page.getByRole('button',{name:'‹ 返回设置'}).click();
 assert.equal(await page.locator('#settings [name=author]').inputValue(),'Local Draft');
 await page.reload();assert.deepEqual(await counts(),['2','1','1','0']);
 assert.deepEqual(errors,[]);
 console.log('PASS',width,'CMT login, list, role, identity, dedup, decisions, IEEE, deletion and history');
 await page.close();
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-extensions']});
 try{for(const dir of process.argv.slice(2))await check(browser,dir,dir.includes('apk')?360:950)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
