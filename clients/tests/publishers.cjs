// Run with generated Windows and Android asset paths. Every browser request stays offline.
const { chromium } = require('playwright');
const path=require('node:path'), fs=require('node:fs'), assert=require('node:assert/strict');
const Deck=require('../shared/model.js');
const sites = [
  ['Taylor & Francis','https://rp.tandfonline.com/dashboard/','https://accounts.taylorfrancis.com/identity/'],
  ['Wiley','https://authors.wiley.com/dashboard','https://wiley.scienceconnect.io/login']
];
const table='<h1>My submissions (3)</h1><table><thead><tr><th>Submission ID</th><th>Article title</th><th>Journal</th><th>Status</th><th>Submitted on</th></tr></thead><tbody>'+
  '<tr><td>12</td><td>Study A</td><td>Journal A</td><td>With Editor</td><td>2026-01-01</td></tr>'+
  '<tr><td>12</td><td>Study B</td><td>Journal B</td><td>Accepted</td><td>12 Jun 2026</td></tr>'+
  '<tr><td></td><td>Study C</td><td>Journal B</td><td>Draft</td><td></td></tr></tbody></table>';
const cards='<h1>My dashboard</h1><input type="search"><p>Showing 2 articles</p>'+
  '<article><h3>Paper D</h3><p>Under Review</p><p>Journal: Journal D</p><div>Submitted on: 2026-04-02</div></article>'+
  '<div class="article-card"><h2>Paper E</h2><div class="journal-name">Journal E</div><div>Manuscript ID</div><div>12</div><div>Submission status: In Production</div></div>'+
  '<aside><article><h3>Ads</h3><p>Journal: Ads</p><p>Accepted</p></article></aside>';
const script=fs.readFileSync(path.join(__dirname,'../../source/PublisherPortal.js'),'utf8');
async function verify(browser,dir) {
 const page=await browser.newPage({viewport:{width:390,height:844}}), errors=[];
 page.on('pageerror',e=>errors.push(e.message));
 let html='';
 await page.route('**/*',r=>{
   const u=new URL(r.request().url());
   if(u.hostname==='paperdeck.local'){
     const file=path.basename(u.pathname);
     if(!/^(?:index\.html|(?:automation|deck|model)\.(?:js|css)|icon\.png|touch\.png)$/.test(file))return r.abort();
     return r.fulfill({path:path.join(dir,'ui',file)});
   }
   return r.fulfill({contentType:'text/html',body:'<main>'+html+'</main>'});
 });
 const read=fs.readFileSync(path.join(dir,'reader.js'),'utf8');
 const load=async(url,body)=>{html=body;await page.goto(url)};
 const data={};
 for(const [name,url,login] of sites) {
   const probe=fs.readFileSync(path.join(dir,'probe.js'),'utf8').replace('__PROVIDER__',name);
   await load(login,'<form><input type=email><input type=password></form>');
   assert.ok(['manual','wait'].includes(await page.evaluate(probe)));
   assert.equal(await page.evaluate(script),'');
   for (const bad of [url.replace('https:','http:'),url.replace('.com/','.com.invalid/'),url.replace('.com/','.com:8000/'),url.replace('dashboard','profile')]){
     // Chromium upgrades some http: navigations to https: before routing them.
     await load(url,cards);
     assert.equal(await page.evaluate('((location)=>'+script+')(new URL('+JSON.stringify(bad)+'))'),'',bad);
   }
   for(const [mock,expected] of [
      [table,['Study B','Study A']],[cards,['Paper D','Paper E']],
      ['<div><h3>Text Title</h3><p>Under Review</p><p>Journal: Journal A</p><p>Submission ID: W-1</p></div>',['Text Title']],
      ['<article data-title="Test title" data-journal="Journal" data-status="Rejected" data-submission-id="100">Entry</article>',['Test title']],
      ['<h2>No submissions</h2>',[]]
   ]){
     await load(url,mock);
     assert.equal(await page.evaluate(probe),'read');
     const raw=await page.evaluate(script);
     assert.deepEqual(JSON.parse(raw).map(r=>r.title),expected);
     const result=JSON.parse(await page.evaluate(read));
     assert.deepEqual(result.rows,JSON.parse(raw).map(row=>({...row,source:name})));
     if(mock===(name==='Wiley'?cards:table))data[name]=result;
   }
   const states=['Accepted','Accepted, Under Review for Production','Accepted, Updates Requested','Decision in Progress','Draft',
      'Editor Assigned','Editor Assignment in Progress','In Revision','In Screening','Rejected','Replaced','Reviewers Invited',
      'Submitted','Under Review','Withdrawn'];
   const list=states.map((s,i)=>'<article><h3>Study '+i+'</h3><div class="journalTitle">Journal</div><p>Manuscript ID ID-'+i+'</p><p>'+s+'</p></article>').join('');
   await load(url,list);
   const batch=JSON.parse(await page.evaluate(read)).rows;
   assert.deepEqual(batch.map(r=>r.status),states.filter(s=>s!=='Draft'));
   assert.equal(batch[0].number,'ID-0');
   const active=Deck.describe(Deck.merge([],batch,true),'').filter(r=>r.active);
   assert.equal(active.length,11);
   assert.equal(active.filter(r=>r.status==='accepted').length,3);
   await load(url,cards+'<button onclick="this.remove()">Show more articles</button>');
   assert.equal(await page.evaluate(script),'');
   assert.equal(JSON.parse(await page.evaluate(script)).length,2);
   for(const [mock,expected] of [[table.replace('(3)','(5)'),'incomplete'],[cards+'<button aria-label="Next page">→</button>','incomplete'],
      ['<article data-submission-id="1"><h3>Missing</h3><p>Journal: Journal D</p></article>','incomplete'],
      [cards.replace('type="search"','type="search" value="a"'),'incomplete'],['<h1>Too many requests</h1>','rate-limited'],
      [cards+'<select aria-label="Filter by journal"><option>Journal E</option></select>','incomplete'],
      [cards+'<input type=password>',''],['<h1>Reviewer Dashboard</h1>'+table,''],['<div aria-busy="true">'+table+'</div>','']]){
     await load(url,mock);assert.equal(await page.evaluate(script),expected,mock.slice(0,65));
   }
 }
 const rows=Deck.merge([],Object.values(data).flatMap(d=>d.rows),true);
 assert.equal(rows.length,4);
 assert.equal(rows.filter(r=>r.status==='accepted').length,2);
 const old=rows.find(r=>r.title==='Paper D');
 assert.equal(old.number,'待分配稿号');old.note='keep me';
 const recent=Deck.merge(rows,[{...data.Wiley.rows[0],number:'W-38',status:'Article Withdrawn'}],true);
 assert.equal(recent.length,4);assert.equal(recent.find(r=>r.number==='W-38').note,'keep me');
 assert.equal(Deck.describe(recent,'').filter(r=>r.active).length,3);
 const sparse=Deck.merge(recent,[data.Wiley.rows[0]],true);
 assert.equal(sparse.length,4);
 assert.equal(sparse.find(p=>p.title==='Paper D').number,'W-38');
 await page.addInitScript(()=>{
   window.sent=[];
   const send=s=>window.sent.push(JSON.parse(s));
   window.PaperDeck={post:send};window.chrome=window.chrome||{};window.chrome.webview={postMessage:send};
 });
 await page.goto('https://paperdeck.local/index.html');
 const platform=await page.locator('html').getAttribute('data-platform');
 if(platform==='windows')await page.setViewportSize({width:1060,height:730});
 const init=()=>page.evaluate(()=>window.portableEvent({kind:'init',accounts:{}}));
 await init();
 const syncs=()=>page.evaluate(()=>window.sent.filter(x=>x.cmd==='sync').map(x=>x.name));
 assert.deepEqual(await syncs(),[]);
 await page.evaluate(()=>document.getElementById('begin').click());
 assert.equal(await page.locator('#view .source').count(),10);
 assert.equal(await page.locator('#view .source').filter({hasText:'ScholarOne'}).count(),1);
 assert.equal(await page.locator('#view .source b').filter({hasText:/^BMJ$/}).count(),1);
 assert.equal(await page.locator('#view .source').filter({hasText:'Frontiers'}).count(),1);
 assert.ok(await page.locator('#modal').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
 await page.locator('#close').click();
 await page.waitForFunction(()=>document.querySelector('#connections #sources'));
 for(const [name] of sites) {
   const group=page.locator('#sources .source').filter({hasText:name});
   assert.equal(await group.count(),1);
   assert.equal(await group.locator('button').count(),2);
   assert.equal(await page.evaluate(({name,data})=>window.receivePapers(JSON.stringify(data),name),{name,data:data[name]}),true);
   assert.equal(await page.locator('[data-source="'+name+'"] .paper').count(),2);
 }
 await page.reload();await init();
 await page.locator('#refresh-now').click();
 assert.deepEqual(await syncs(),['Taylor & Francis']);
 await page.evaluate(d=>window.portableEvent({kind:'result',name:'Taylor & Francis',reason:'ok',data:JSON.stringify(d)}),data['Taylor & Francis']);
 assert.deepEqual(await syncs(),['Taylor & Francis','Wiley']);
 await page.evaluate(()=>window.portableEvent({kind:'result',name:'Wiley',reason:'manual'}));
 await page.locator('#refresh-now').click();
 assert.deepEqual(await syncs(),['Taylor & Francis','Wiley','Taylor & Francis']);
 assert.equal(await page.locator('[data-source="Wiley"] .paper').count(),2);
 await page.evaluate(()=>document.getElementById('more').click());
 const settings=page.locator('.provider-actions').filter({hasText:'Taylor & Francis'});
 const enabled=settings.locator('input[type=checkbox]');
 assert.equal(await enabled.isChecked(),true);
 await enabled.uncheck();
 assert.deepEqual(await page.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.auto.1')).sessions),{Wiley:true});
 assert.ok(await page.locator('#modal').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
 // Upgrading a manual connection to a saved login must work without a second
 // site visit. Mock only the native encrypted store and the resulting response.
 await page.evaluate(()=>{
   const prior=JSON.parse(localStorage.getItem('paperdeck.auto.1'));
   localStorage.setItem('paperdeck.auto.1',JSON.stringify({...prior,period:0}));
 });
 await page.reload();
 await page.evaluate(()=>portableEvent({kind:'init',hasPin:true,accounts:{}}));
 page.setDefaultTimeout(4500);
 for(const [name] of [...sites,['Frontiers']]){
   await page.locator('#more').click();
   await page.locator('.provider-actions').filter({hasText:name}).locator('button.wide').click();
   await page.locator('#account-lock input').first().fill('fixture-only');
   await page.locator('#account-lock [type=submit]').click();
   assert.equal(await page.evaluate(()=>{
     const req=sent.findLast(x=>x.cmd==='authorize');
     portableEvent({kind:'editor',ticket:req.ticket,name:req.name,hasPin:true});
     return req.name;
   }),name);
   await page.locator('#view input[type=text]').first().fill('editor@example.invalid');
   await page.locator('#view input[type=password]').fill('fixture-password');
   await page.locator('#view button[type=submit]').click();
   assert.equal(await page.evaluate(()=>{
     const saved=sent.findLast(x=>x.cmd==='save');
     if(saved.username!=='editor@example.invalid'||saved.password!=='fixture-password')throw Error('invalid editor handoff');
     portableEvent({kind:'saved',name:saved.name});
     return saved.name;
   }),name);
   assert.equal((await syncs()).at(-1),name);
   await page.evaluate(({name,data})=>portableEvent({kind:'result',name,reason:'ok',data:JSON.stringify(data),login:true}),{name,data:data[name]});
   assert.ok(await page.evaluate(name=>{
     const store=JSON.stringify(localStorage);
     return !store.includes('fixture-password') && !store.includes('editor@example.invalid') &&
       !JSON.parse(localStorage.getItem('paperdeck.auto.1')).sessions[name];
   },name));
 }
 assert.deepEqual(errors,[]);
 console.log('PASS',platform,'publisher account settings, save and login, manual migration and credential isolation');
 console.log('PASS',platform,'publisher dashboards, host restrictions, records, grouping, session refresh, expiry and cache');
 await page.close();
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-sync','--disable-extensions']});
 try{assert.ok(process.argv.length>2);for(const dir of process.argv.slice(2))await verify(browser,dir);}
 finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
