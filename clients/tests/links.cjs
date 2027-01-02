const {chromium}=require('playwright'),fs=require('fs'),assert=require('assert/strict'),path=require('path');
(async()=>{
 const b=await chromium.launch({headless:true,executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-extensions']});
 const root=path.resolve(process.argv[2]);
 const release=JSON.parse(fs.readFileSync(path.join(root,'release.js'),'utf8').split(' = ')[1].trim().replace(/;$/,''));
 const version=release.artifact||release.version;
 const files={mac:'mac.zip',windows:'windows-x64.zip',android:'android.apk'};
 const pkg=k=>'/releases/PaperDeck-'+version+'-'+files[k];
 for(const k in files)assert(fs.statSync(path.join(root,pkg(k))).size>0);
 const played=new Set();
 try{
 const p=await b.newPage({reducedMotion:'reduce'});
 await p.route('**/*',r=>{const u=new URL(r.request().url()),file=path.join(root,u.pathname)+(u.pathname.endsWith('/')?'index.html':'');
 return u.hostname==='paperdeck.pilab.work'&&file.startsWith(root+path.sep)&&fs.existsSync(file)?r.fulfill({path:file}):r.abort()});
 for(const lang of ['zh','en','ja','ko','de','fr','ru','hi'])for(const loc of ['/'+lang+'/','/poster/?lang='+lang]){
 await p.goto('https://paperdeck.pilab.work'+loc);
 assert.equal(await p.locator('header .source-link').getAttribute('href'),'https://github.com/elianafang/PaperDeck');
 if(loc.startsWith('/poster/')){
   const suffix=lang==='zh'?'':'-en';
   const filmURL=new URL(await p.locator('video').getAttribute('src'),'https://paperdeck.pilab.work');
   assert.equal(filmURL.origin,'https://paperdeck.pilab.work');
   const hash=require('node:crypto').createHash('sha256').update(fs.readFileSync(path.join(root,filmURL.pathname))).digest('hex');
   assert.equal(filmURL.search,'?v='+hash.slice(0,12));
   assert.equal(filmURL.pathname,'/poster/paperdeck'+suffix+'.mp4');
   assert.equal(await p.locator('video').getAttribute('poster'),'/poster/cover'+suffix+'.jpg'+filmURL.search);
   assert.equal(await p.locator('.watch time').getAttribute('datetime'),'PT1M10S');
   assert.equal(await p.locator('.watch time').textContent(),'01:10');
   assert.equal(await p.locator('video').getAttribute('lang'),suffix?'en':'zh-CN');
   assert.deepEqual(await p.locator('.sources span').allTextContents(),['OpenReview','IEEE','Springer Nature','Elsevier','Taylor & Francis','Wiley']);
   assert.equal(await p.locator('#fallback').getAttribute('href'),filmURL.href);
   assert.equal(await p.locator('a[data-os]').count(),3);
   for(const k in files)assert.equal(await p.locator('a[data-os='+k+']').getAttribute('href'),pkg(k));
   if(!played.has(suffix)){
     await p.locator('video').evaluate(v=>v.muted=true);
     await p.locator('#art').click();
     await p.waitForFunction(()=>document.querySelector('video').currentTime>0.1,null,{timeout:10000});
     assert(await p.locator('#cinema').isVisible());
     assert(Math.abs(await p.locator('video').evaluate(v=>v.duration)-70)<0.2);
     await p.locator('#close').click();
     await p.waitForFunction(()=>document.querySelector('video').paused);
     played.add(suffix);
   }
 }else{
   assert.equal(await p.locator('[data-device]').count(),3);
   const linux=await p.locator('.linux-download a[download]').evaluateAll(links=>links.map(a=>a.getAttribute('href')));
   assert.deepEqual(linux,['deb','tar.gz'].map(ext=>'/releases/PaperDeck-'+version+'-linux-all.'+ext));
   for(const file of linux)assert(fs.statSync(path.join(root,file)).size>0);
   const click=id=>p.locator('#'+id).evaluate(e=>e.click());
   assert.match(await p.locator('.release-notes').first().innerText(),/Windows.*Android.*Linux.*Mac/s);
   await p.locator('.show-refresh').first().evaluate(button=>button.click());
   assert.equal(await p.locator('#demo-refresh-details time').count(),2);
   await click('demo-retry');
   const state=p.locator('#demo-refresh-details p');
   assert.ok((await state.textContent()).includes('1'));
   await state.locator('..').locator('p.success').waitFor({state:'attached',timeout:6000});
   await click('close-refresh');
   const historyCount=()=>p.locator('.paper.historical').count();
   const before=await p.locator('.summary [data-filter=""]').innerText();
   assert.equal(await historyCount(),2);
   await click('history-cleanup');
   assert.equal(await p.locator('#demo-cleanup input:checked').count(),2);
   await p.locator('#demo-cleanup input').first().uncheck();
   await click('cleanup-temp');
   assert.equal(await historyCount(),1);
   await click('history-cleanup');
   await click('cleanup-perm');
   assert.equal(await historyCount(),1);
   await click('cleanup-perm');
   assert.equal(await historyCount(),0);
   assert.equal(await p.locator('.summary [data-filter=""]').innerText(),before);
   await click('refresh');
   await p.waitForFunction(()=>!document.getElementById('refresh').disabled);
   assert.equal(await historyCount(),1);
   await click('reset');
   assert.equal(await historyCount(),2);
   await p.locator('#platform-picker').evaluate(e=>e.click());
   assert.equal(await p.locator('#platform-options input').count(),10);
   for(const key of ['frontiers','bmj','scholarone']){
     await p.locator('#platform-options input[value='+key+']').evaluate(e=>e.click());
     assert(await p.locator('#row-'+key).count());
   }
   await p.locator('#demo-platforms form button').evaluate(e=>e.click());
   await p.locator('#row-scholarone').evaluate(e=>{if(e.getAttribute('aria-expanded')!=='true')e.click()});
   await p.locator('#body-scholarone [data-paper]').evaluate(e=>e.click());
   const details=await p.locator('#body-scholarone .meta').innerText();
   assert(details.includes('DEMO-320.R1') && details.includes('2026-12-30'));
   assert((await p.locator('.faq-list').textContent()).includes('Submitted Manuscripts'));
   assert((await p.locator('.faq-list').textContent()).includes(release.version));
   for(const k in files){
     await p.locator('[data-device='+k+']').evaluate(n=>n.click());
     assert.equal(await p.locator('body').getAttribute('data-os'),k);
     assert.deepEqual(await p.locator('.mac-download').evaluateAll(all=>all.map(a=>a.getAttribute('href'))),[pkg(k),pkg(k)]);
   }
 }
 for(const width of [320,375,430,768,1024,1440]){
 await p.setViewportSize({width,height:870});
 const ok=await p.evaluate(()=>{
 const header=document.querySelector('header'),nav=header.querySelector('nav').getBoundingClientRect();
 const link=header.querySelector('.source-link').getBoundingClientRect();
 return link.width>0&&nav.right<=innerWidth+1&&nav.left>=header.querySelector('.brand').getBoundingClientRect().right-1&&document.elementFromPoint(link.left+link.width*.5,link.top+link.height*.5)?.closest('.source-link')!=null;
 });
 if(!ok){console.log('header issue',lang,loc,width);process.exitCode=1}
 }
 }
 assert.equal(played.size,2);
 if(!process.exitCode)console.log('PASS 96 GitHub navigation layouts, 8 localized download selectors, poster links and playback of both films');
 }finally{await b.close()}
})();
