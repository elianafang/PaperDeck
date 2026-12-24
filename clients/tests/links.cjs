const {chromium}=require('playwright'),fs=require('fs'),assert=require('assert/strict'),path=require('path');
(async()=>{
 const b=await chromium.launch({headless:true,executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-extensions']});
 const root=process.argv[2];
 try{
 const p=await b.newPage({reducedMotion:'reduce'});
 await p.route('**/*',r=>{const u=new URL(r.request().url()),file=path.join(root,u.pathname)+(u.pathname.endsWith('/')?'index.html':'');
 return u.hostname==='paperdeck.pilab.work'&&fs.existsSync(file)&&!file.endsWith('.mp4')?r.fulfill({path:file}):r.abort()});
 for(const lang of ['zh','en','ja','ko','de','fr','ru','hi'])for(const loc of ['/'+lang+'/','/poster/?lang='+lang]){
 await p.goto('https://paperdeck.pilab.work'+loc);
 assert.equal(await p.locator('header .source-link').getAttribute('href'),'https://github.com/elianafang/PaperDeck');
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
 if(!process.exitCode)console.log('PASS GitHub nav and link hit testing in 96 layouts');
 }finally{await b.close()}
})();
