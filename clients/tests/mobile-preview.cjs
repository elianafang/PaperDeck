const {chromium}=require('playwright'),fs=require('fs'),path=require('path'),assert=require('node:assert/strict');
// Pass the staged website and the unpacked release APK's assets directory.
const ios=path.resolve(__dirname,'../ios/DeckAssets');
const root=path.resolve(process.argv[2]),src=path.resolve(process.argv[3]),base='https://paperdeck.pilab.work';
const read=n=>fs.readFileSync(path.join(src,n),'utf8');
const or='https://openreview.net/',ieee='https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all';
let errors=[];
(async()=>{
const b=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-sync','--disable-extensions']});
try{
async function page(ua){
 const p=await b.newPage({viewport:{width:390,height:844},userAgent:ua,locale:'zh-CN',hasTouch:true,reducedMotion:'reduce'});
 p.on('pageerror',e=>{console.log('ERR',p.url(),e.message);errors.push(e.message)});
 await p.route('**/*',r=>{
 const u=new URL(r.request().url());
 if(u.hostname==='openreview.net')return r.fulfill({contentType:'text/html',body:'<a href="/group?id=Example.org/Conference/Authors">Sample Authors</a>'});
 if(u.hostname==='ieee.submission.researchexchange.com')return r.fulfill({contentType:'text/html',body:'<h1>My Submissions</h1>'+['Publication','Submission Status','Author Role'].map((k,i)=>'<div><label for=s'+i+'>'+k+'</label><select id=s'+i+'><option>One</option><option>All '+k+(i===1?'es':'s')+'</option></select></div>').join('')+'<ul><li>IEEE TMM<h2>Journal fixture</h2><div>Manuscript ID: 123</div><div>Submission Status: Submitted</div></li></ul>'});
 if(!['paperdeck.pilab.work','paperdeck.local','ios.local'].includes(u.hostname)||u.pathname.endsWith('.mp4'))return r.abort();
 const f=path.join(u.hostname==='ios.local'?ios:u.hostname==='paperdeck.local'?src:root,u.pathname)+(u.pathname.endsWith('/')?'index.html':'');
 return fs.existsSync(f)?r.fulfill({path:f}):r.abort();
 });
 return p;
}
const p=await page('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1');
for(const code of 'zh en de fr hi ja ko ru'.split(' ')){
 await p.goto(base+'/'+code+'/?platform=ios');
 assert.equal(await p.locator('#platforms button').count(),3);
 assert.equal(await p.locator('.mac-download').last().getAttribute('href'),'#platforms');
 assert.equal(await p.locator('#device-guide').isVisible(),false);
 assert.equal(await p.locator('[href*="/app/"]').count(),0);
 await p.locator('[data-device=android]').click();
 assert.match(await p.locator('.mac-download').last().getAttribute('href'),/android.apk$/);

 await p.goto(base+'/poster/?lang='+code);
 await p.click('#get');assert.equal(await p.locator('#platforms a:visible').count(),3);
 assert.equal(await p.locator('[href*="/app/"]').count(),0);
 const filmURL=new URL(await p.locator('video').getAttribute('src'),'https://paperdeck.pilab.work');
   assert.equal(filmURL.origin,'https://paperdeck.pilab.work');
   const hash=require('node:crypto').createHash('sha256').update(fs.readFileSync(path.join(root,filmURL.pathname))).digest('hex');
   assert.equal(filmURL.search,'?v='+hash.slice(0,12));
   assert.equal(filmURL.pathname,'/poster/paperdeck'+(code==='zh'?'':'-en')+'.mp4');
}
console.log('PASS 8 locales, iPhone, poster, Android switch');
await p.goto(base+'/app/');assert.equal(await p.locator('#backup').isVisible(),false);
const raw=JSON.stringify({version:1,author:'Demo',papers:[{title:'Paper',note:'Private'}]});
await p.evaluate(data=>localStorage.setItem('paperdeck.local.v1',data),raw);
await p.reload();const dl=p.waitForEvent('download');await p.click('#backup');
assert.equal(fs.readFileSync(await (await dl).path(),'utf8'),raw);
assert.equal(await p.evaluate(()=>localStorage.getItem('paperdeck.local.v1')),raw);
console.log('PASS local backup export, no mutation');
const a=await page('Mozilla/5.0 (Linux; Android 16; Pixel 9) AppleWebKit/537.36 Chrome/144.0 Mobile');
await a.goto(base+'/');assert.match(await a.locator('.mac-download').last().getAttribute('href'),/android.apk$/);
await a.goto(base+'/poster/');assert.match(await a.locator('#get').getAttribute('href'),/android.apk$/);
await a.addInitScript(()=>{window.queue=[];window.PaperDeck={post:msg=>window.queue.push(JSON.parse(msg))}});
await a.goto('https://paperdeck.local/ui/index.html');
await a.evaluate(()=>window.portableEvent({kind:'init',accounts:{OpenReview:true,IEEE:true,Elsevier:false}}));
const ip=await page('iPhone');
await ip.goto('https://ios.local/ui/index.html');
assert.equal(await ip.locator('#begin').count(),0);
assert.equal(await ip.locator('#sync-all').isVisible(),true);
assert.match(await ip.locator('#empty-copy').textContent(),/刷新.*连接投稿账号/);
const ready=fs.readFileSync(ios+'/ready.js','utf8');
assert.equal(fs.readFileSync(ios+'/reader.js','utf8'),read('reader.js'));
for(const name of ['OpenReview','IEEE']){
 assert.equal(await a.evaluate(()=>window.queue.filter(m=>m.cmd==='sync').at(-1).name),name);
 await p.goto(name==='OpenReview'?or:ieee);
 if(name==='OpenReview')await p.evaluate(()=>{
 document.cookie='openreview.user='+encodeURIComponent(JSON.stringify({profile:{id:'~Demo1'}}))+';path=/;secure';
 window.fetch=async u=>({ok:true,status:200,json:async()=>({groups:[u.searchParams.get('id')==='demo'?{content:{submission_id:{value:'demo/sub'}}}:{domain:'demo'}],notes:[{number:1,id:'a',forum:'a',content:{title:{value:'Conference fixture'},authors:{value:['Demo']}}}]})});
 });
 assert.equal(await p.evaluate(read('probe.js').replace('__PROVIDER__',name)),'read');
 if(name==='OpenReview')assert.equal(await p.evaluate(ready),'wait');
 assert.equal(await p.evaluate(ready),'ready');
 let data;
 for(let i=0;i<15&&!data;i++){
 data=await p.evaluate(read('reader.js').replace('__RUN_ID__','fixture'));if(!data)await p.waitForTimeout(420);
 }
 assert.ok(data);assert.equal(JSON.parse(data).rows[0].source,name);
 if(name==='IEEE')assert.deepEqual(await p.locator('select').evaluateAll(nodes=>nodes.map(n=>n.selectedIndex)),[1,1,1]);
 await a.evaluate(event=>window.portableEvent(event),{kind:'result',name,reason:'ok',data});
 assert.equal(await ip.evaluate(payload=>window.receivePapers(payload),data),true);
 console.log('PASS APK reader and import',name,JSON.parse(data).rows.length);
}
await ip.reload();
assert.equal(await ip.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.local.v1')).papers.length),2);
await ip.click('#compact');
assert.equal(await ip.locator('.paper').count(),0);
const orGroup=ip.locator('[data-source="OpenReview"]');
await orGroup.locator('.source-toggle').click();
assert.equal(await orGroup.locator('.venue-toggle').count(),1);
await orGroup.locator('.venue-toggle').click();
assert.equal(await ip.locator('.paper').count(),1);
console.log('PASS iOS portal readiness, reader, save and reload');
assert.equal(await a.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.local.v1')).papers.length),2);
await a.evaluate(()=>{const now=Date.now();Date.now=()=>now+31*60000;window.dispatchEvent(new Event('focus'))});
assert.deepEqual(await a.evaluate(()=>window.queue.filter(m=>m.cmd==='sync').map(m=>m.name)),['OpenReview','IEEE']);
await a.evaluate(()=>{const now=Date.now();Date.now=()=>now+30*60000;window.dispatchEvent(new Event('focus'))});
assert.deepEqual(await a.evaluate(()=>window.queue.filter(m=>m.cmd==='sync').map(m=>m.name)),['OpenReview','IEEE','OpenReview']);
assert.deepEqual(errors,[]); console.log('PASS Android no early refresh at 31 min and automatic refresh at 61 min');
}finally{await b.close()}
})();
