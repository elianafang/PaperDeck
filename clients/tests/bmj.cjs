// Only synthetic BMJ data. Every resource request is intercepted.
'use strict';
const {chromium}=require('playwright');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const host='https://whereismypaper.bmj.com',home=host+'/manuscript-details';
const a='bmj-2025-123456',b='bmjopen-2025-654321.R1';
const pair=(key,value)=>'<div class="detailRow1"><span class="detailLabel">'+key+':</span><span class="detailValue">'+value+'</span></div>';
const detail=(id,full)=>'<h1 id="msId">'+id+'</h1>'+(full?'<h1 id="msTitle">Example study</h1>':'')+
  '<div class="manuscriptDetailsContainer">'+pair('Manuscript ID',id)+pair('Status','With Editor')+
  pair('Submission date','12 Jun 2026')+(full?pair('Journal','The BMJ'):'')+
  '<span class="timeline-status-title">Accepted</span></div>';
const card=(id,journal,status)=>'<li class="cards">'+[['Manuscript ID',id],['Journal',journal],['Manuscript title','Example study'],['8 July 2026',status]]
 .map(([key,value])=>'<div class="cards-item"><div class="cards-title">'+key+'</div><p class="cards-details">'+value+'</p></div>').join('')+'</li>';
const list=items=>'<h1>Article History</h1><ul class="articleListItems">'+items+'</ul>';
const one=card(a,'The BMJ','Accepted'),two=card(b,'BMJ Open','Under review');
async function test(browser,dir){
 const page=await browser.newPage({serviceWorkers:'block',timezoneId:'Asia/Shanghai'});
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 let html='';
 await page.route('**/*',r=>{
   const u=new URL(r.request().url());
   if(u.origin==='https://paperdeck.local')return r.fulfill({path:path.join(dir,'ui',path.basename(u.pathname))});
   return r.fulfill({contentType:'text/html; charset=utf-8',body:'<main>'+html+'</main>'});
 });
 const load=async(body,url=home)=>{html=body;await page.goto(url)};
 const script=n=>fs.readFileSync(path.join(dir,n+'.js'),'utf8');
 const raw=fs.readFileSync(path.join(__dirname,'../../source/PublisherPortal.js'),'utf8');
 const read=async()=>JSON.parse(await page.evaluate(script('reader')));
 const probe=()=>page.evaluate(script('probe').replace('__PROVIDER__','BMJ'));
 await load(detail(a,false),home+'/'+a);
 assert.equal(await probe(),'read');
 const first=await read();
 assert.equal(first.rows[0].bmjDirect,true);
 assert.equal(first.rows[0].status,'With Editor');
 assert.equal(first.rows[0].title,a);
 assert.equal(new Date(first.rows[0].submittedAt*1000).toISOString().slice(0,10),'2026-06-12');
 await load(detail(a,true),home+'/'+a);
 assert.equal((await read()).rows[0].title,'Example study');
 await load(detail(b,false),home+'/'+b);
 const second=await read();
 assert.equal(second.rows[0].number,b);
 await load(detail(b,false),home+'/'+a);
 assert.equal(await page.evaluate(raw),'incomplete');
 await load(list(one+two));
 const all=await read();
 assert.deepEqual(all.rows.map(p=>p.status),['Accepted','Under review']);
 assert.ok(all.rows.every(p=>!p.submittedAt&&!p.bmjDirect&&p.source==='BMJ'));
 const Deck=require(path.resolve(dir,'ui/model.js'));
 const papers=Deck.merge([],first.rows,true);
 papers[0].note='keep';
 const merged=Deck.merge(papers,all.rows,true);
 assert.equal(merged.length,2);
 assert.deepEqual(merged.map(p=>p.status),['accepted','pending']);
 assert.equal(merged[0].note,'keep');
 assert.equal(merged[0].date,'2026-06-12');
 assert.equal(merged[0].venue,'The BMJ');
 const update=Deck.merge(merged,first.rows,true);
 assert.equal(update[0].title,'Example study');
 assert.equal(update[0].venue,'The BMJ');
 await load('<input type="search" value="filtered">'+list(one));
 assert.equal(await page.evaluate(raw),'incomplete');
 await load(list(one)+'<div class="pagination-articles">1 - 1 of 2 articles</div><button>Next</button>');
 await page.evaluate(second=>{
    document.querySelector('button').onclick=()=>{
      document.querySelector('.articleListItems').innerHTML=second;
      document.querySelector('.pagination-articles').innerText='2 - 2 of 2 articles';
    };
 },two);
 assert.equal(await page.evaluate(raw),'');
 assert.equal(JSON.parse(await page.evaluate(raw)).length,2);
 assert.equal(JSON.parse(await page.evaluate(raw)).length,2);
 await load('<div class="loginrequiredTitle">Login Required</div>');
 assert.equal(await probe(),'manual');
 await load('429 Too many requests');
 assert.equal(await probe(),'limit');
 for(const url of [host+'/',host+'/login',host+'/help-centre','https://orcid.org/signin','https://whereismypaper.bmj.com.example.invalid/manuscript-details',home+'/not/an/id']){
   await load(list(one),url);
   assert.equal(await page.evaluate(raw),'');
   assert.notEqual(await probe(),'read');
 }
 if(path.basename(dir)==='DeckAssets'){
   const root=path.join(__dirname,'../ios/Safari/Resources');
   await load(list(one+two));
   await page.addScriptTag({path:path.join(root,'portal.js')});
   assert.equal(await page.evaluate(()=>portalReady('demo')),'ready');
   assert.equal(JSON.parse(await page.evaluate(()=>readPortal('demo'))).rows.length,2);
   let listen;
   const runtime={id:'demo',onMessage:{addListener:fn=>listen=fn},sendNativeMessage:async(_,req)=>({count:JSON.parse(req.payload).rows.length})};
   require('node:vm').runInNewContext(fs.readFileSync(path.join(root,'background.js'),'utf8'),{browser:{runtime},URL});
   const request={type:'import',source:'BMJ',rows:all.rows},sender={tab:{},frameId:0,id:'demo',url:home};
   assert.equal((await listen(request,sender)).count,2);
   for(const data of [{url:host+'/login'},{frameId:2},{url:'https://orcid.org/signin'}])assert.equal((await listen(request,{...sender,...data})).ok,false);
 }
 await page.addInitScript(()=>{
   window.sent=[];
   const send=s=>sent.push(JSON.parse(s));
   window.PaperDeck={post:send};window.chrome=window.chrome||{};window.chrome.webview={postMessage:send};
   window.webkit={messageHandlers:{deck:{postMessage:()=>{}}}};
 });
 await page.goto('https://paperdeck.local/index.html');
 const platform=await page.locator('html').getAttribute('data-platform');
 await page.evaluate(([first,second])=>{
   window.portableEvent?.({kind:'init',accounts:{}});
   for(const item of [first,second])if(!receivePapers(JSON.stringify(item),'BMJ'))throw Error('merge');
 },[first,second]);
 const plan=()=>page.evaluate(()=>window.bmjRefreshPlan());
 assert.deepEqual(await plan(),[a,b]);
 await page.reload();
 assert.deepEqual(await plan(),[a,b]);
 if(platform==='ios'){
   await page.locator('#more').click();
   assert.equal(await page.locator('#bmj-open').count(),1);
 }else{
   await page.evaluate(()=>{portableEvent({kind:'init',accounts:{}});document.getElementById('refresh-now').click()});
   const next=()=>page.evaluate(()=>sent.filter(x=>x.cmd==='sync'&&x.name==='BMJ').map(x=>x.article));
   const reply=payload=>page.evaluate(data=>portableEvent({kind:'result',name:'BMJ',reason:'ok',data:JSON.stringify(data)}),payload);
   assert.deepEqual(await next(),[a]);
   await reply(first);assert.deepEqual(await next(),[a,b]);await reply(second);
   await page.locator('#more').click();
   assert.equal(await page.getByText('＋ 添加 BMJ 账号').count(),0);
 }
 await page.evaluate(data=>receivePapers(JSON.stringify(data),'BMJ'),all);
 assert.deepEqual(await plan(),['']);
 assert.equal(await page.evaluate(()=>records.length),2);
 // Reopening one article must not replace the cross-journal history with a single ID.
 await page.evaluate(data=>receivePapers(JSON.stringify(data),'BMJ'),first);
 await page.reload();
 assert.deepEqual(await plan(),['']);
 assert.equal(await page.evaluate(()=>records.length),2);
 await page.evaluate(()=>save([]));
 assert.deepEqual(await plan(),[]);
 assert.deepEqual(errors,[]);
 console.log('PASS',platform,'BMJ article, ORCID, pagination, date, deduplication, batch refresh, permissions and removal');
 await page.close();
}
(async()=>{
 assert.ok(process.argv.length>2);
 const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'});
 try{for(const dir of process.argv.slice(2))await test(browser,dir)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
