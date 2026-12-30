// Local author dashboard fixtures. Never connect to an account or a live journal.
const {chromium}=require('playwright');
const fs=require('node:fs'), path=require('node:path'), assert=require('node:assert/strict');
const home='https://www.frontiersin.org/my-frontiers/',list=home+'submissions';
const raw=fs.readFileSync(path.join(__dirname,'../../source/PublisherPortal.js'),'utf8');
const card=(number,title,stage)=>'<article data-manuscript-id="'+number+'"><h3>'+title+
  '</h3><p>Frontiers in Physics</p><p>Submitted on: 12 Jun 2026</p><div>'+stage+'</div></article>';
const rows=card(303,'Example study','Interactive Review')+card(304,'Example decision','Accepted')+
  card(305,'Example draft','In Preparation')+
  '<section data-role="reviewer">'+card(306,'Someone else','Initial Validation')+'</section>';
const table='<table><tr><th>Manuscript ID</th><th>Title</th><th>Journal</th><th>Stage</th><th>Submission Date</th></tr>'+
  '<tr><td>#303</td><td>Example study</td><td>Frontiers in Physics</td><td>Review Finalized</td><td>2026-06-12</td></tr>'+
  '<tr><td>304</td><td>Example decision</td><td>Frontiers in Physics</td><td>Rejected</td><td>2026-06-12</td></tr></table>';
async function safari(page,open){
 const assets=path.resolve(__dirname,'../ios/Safari/Resources');
 const manifest=JSON.parse(fs.readFileSync(path.join(assets,'manifest.json'),'utf8'));
 const content=manifest.content_scripts.find(s=>s.matches.includes(home+'*'));
 assert.ok(content && !content.all_frames);
 assert.ok(manifest.host_permissions.includes(home+'*'));
 let receive,delivered=[];
 const runtime={id:'test',onMessage:{addListener:fn=>receive=fn},
   sendNativeMessage:async(_,msg)=>{const data=JSON.parse(msg.payload).rows;delivered.push(data);return {ok:true,count:data.length}}};
 require('node:vm').runInNewContext(fs.readFileSync(path.join(assets,'background.js'),'utf8'),{browser:{runtime},URL});
 const sender={tab:{},frameId:0,id:runtime.id,url:list};
 const run=async(body,url)=>{
   await open(body,url);
   await page.evaluate(()=>{
     window.browser={runtime:{onMessage:{addListener:fn=>window.onRequest=fn},
       sendMessage:async msg=>{window.payload=msg;return {ok:true,count:msg.rows.length}}},
       storage:{local:{get:async()=>({})}}};
   });
   for(const script of content.js)await page.addScriptTag({path:path.join(assets,script)});
   await page.evaluate(()=>window.onRequest({type:'read'}));
   await page.waitForFunction(async()=>!(await window.onRequest({type:'state'})).active,null,{timeout:4000});
   return page.evaluate(()=>window.payload);
 };
 assert.equal(await run('<h1>My Review Assignments</h1>'+rows,home+'overview'),undefined);
 const request=await run(rows,list);
 assert.equal(request.source,'Frontiers');
 assert.deepEqual(request.rows.map(row=>row.number),['303','304']);
 for(const override of [{frameId:1},{id:'unknown'},{url:home+'review-assignments'},
   {url:'https://www.frontiersin.org/people/login'},{url:'https://example.invalid/my-frontiers/submissions'}]){
   assert.equal((await receive(request,{...sender,...override})).ok,false);
 }
 assert.equal(delivered.length,0);
 assert.equal((await receive(request,sender)).count,2);
 assert.equal(delivered.length,1);
 console.log('PASS Frontiers Safari content and native message boundary (mock runtime)');
}
async function check(browser,dir){
 const page=await browser.newPage({serviceWorkers:'block'});
 let doc;
 await page.route('**/*',r=>r.fulfill({body:doc,contentType:'text/html; charset=utf-8'}));
 const open=async(body,url=list)=>{doc='<main>'+body+'</main>';await page.goto(url)};
 const file=n=>fs.readFileSync(path.join(dir,n+'.js'),'utf8');
 const probe=file('probe').replace('__PROVIDER__','Frontiers'),reader=file('reader');
 const read=async()=>JSON.parse(await page.evaluate(reader));
 await open('<button role="tab" aria-selected="false" onclick="this.setAttribute(\'aria-selected\',\'true\');document.querySelector(\'section\').hidden=false">My Submissions</button><section hidden>'+rows+'</section>',home+'overview');
 assert.equal(await page.evaluate(probe),'read');
 assert.equal(await page.evaluate(raw),'');
 const items=JSON.parse(await page.evaluate(raw));
 assert.deepEqual(items.map(x=>[x.number,x.title,x.publication,x.status]),[
   ['303','Example study','Frontiers in Physics','Interactive Review'],['304','Example decision','Frontiers in Physics','Accepted']]);
 const data=await read();
 assert.deepEqual(data.rows,items.map(row=>({...row,source:'Frontiers'})));
 const Deck=require(path.resolve(dir,'ui/model.js')),alt='Frontiers~'+'1'.repeat(32);
 const records=Deck.merge([],data.rows,true);
 assert.deepEqual(records.map(p=>p.status).sort(),['accepted','pending']);
 assert.ok(records.every(row=>row.date==='2026-06-12'));
 await open(table);
 const merged=Deck.merge(records,(await read()).rows,true,new Map(),alt);
 assert.equal(merged.length,2);
 assert.ok(merged.every(row=>row.profiles.includes(alt)&&row.profiles.includes('Frontiers')));
 assert.equal(merged.find(row=>row.number==='303').detail,'Review Finalized');
 assert.equal(merged.find(row=>row.number==='304').status,'rejected');
 await open(card(303,'Example study','<span>In Preparation</span><span>Initial Validation</span><span aria-current="step">Independent Review</span><span>Accepted</span>'));
 assert.equal((await read()).rows[0].status,'Independent Review');
 await open('<p>No submissions yet</p>');
 assert.deepEqual((await read()).rows,[]);
 await open('<h1>My Review Assignments</h1>'+rows,home+'overview');
 assert.equal(await page.evaluate(raw),'');
 for (const url of [home+'review-assignments',home+'inbox','https://www.frontiersin.org/people/login',
   'https://www.frontiersin.org.example.invalid/my-frontiers/submissions','https://www.frontiersin.org:8088/my-frontiers/submissions']){
   await open(table,url);assert.equal(await page.evaluate(raw),'');assert.notEqual(await page.evaluate(probe),'read');
 }
 await open('<a href="https://example.invalid/">My Submissions</a>'+rows,home+'overview');
 assert.equal(await page.evaluate(raw),'');assert.equal(page.url(),home+'overview');
 for(const body of [rows+'<button aria-label="Next page">→</button>',table+'<input type="search" value="query">',
    '<article data-manuscript-id="303"><h3>Example study</h3><div>Frontiers in Physics</div></article>']){
   await open(body);assert.equal(await page.evaluate(raw),'incomplete');assert.match((await read()).error,/保留原记录/);
 }
 await open('429 Too many requests');assert.equal(await page.evaluate(probe),'limit');
 assert.equal((await read()).limited,true);
 if(path.basename(dir)==='DeckAssets')await safari(page,open);
 await page.close();
 console.log('PASS',path.basename(path.dirname(dir)),'Frontiers navigation, roles, drafts, cards, stages, tables, profiles and guarded failures');
}
(async()=>{
 assert.ok(process.argv.length>2);
 const b=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'});
 try{for(const dir of process.argv.slice(2))await check(b,dir)}finally{await b.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
