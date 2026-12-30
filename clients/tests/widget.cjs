// Exercise the packaged UI offline with the same string/JSON message boundary
// as WebView2. No native desktop, real sign-in or live paper data is required.
const {chromium}=require('playwright');
const path=require('node:path'),assert=require('node:assert/strict');
const [, ,dir,out]=process.argv;
async function test(browser,scale){
  const page=await browser.newPage({viewport:{width:620,height:770},locale:'zh-CN',deviceScaleFactor:scale===100?2:1.25});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',route=>{
    const u=new URL(route.request().url());
    return u.hostname==='paperdeck.local'?route.fulfill({path:path.join(dir,path.basename(u.pathname))}):route.abort();
  });
  await page.addInitScript(pct=>{
    const now=new Date();now.setHours(10,25,36);
    localStorage.setItem('paperdeck.fontPercent',String(pct));
    localStorage.setItem('paperdeck.auto.1',JSON.stringify({period:0,install:false,
      messages:{OpenReview:'已刷新 · 10:25:36',IEEE:'已刷新 · 10:25:39'},last:{OpenReview:+now,IEEE:+now+3000}}));
    window.log=[];window.view={kind:'widget',action:'state',desktop:true,compact:sessionStorage.getItem('compact')==='1',opacity:75};
    window.chrome=window.chrome||{};
    window.chrome.webview={
      addEventListener(type,fn){if(type==='message')window.fromNative=(opts={})=>fn({data:{...window.view,...opts}})},
      postMessage(s){
        const event=JSON.parse(s);
        window.log.push(event);
        if(event.cmd!=='widget')return;
        if(event.action==='layout'){view.compact=event.compact==='1';window.last=event;sessionStorage.setItem('compact',event.compact)}
        if(event.action==='opacity')view.opacity=Number(event.value);
        if(['window','desktop'].includes(event.action))view.desktop=event.action==='desktop';
        if(['window','desktop','ready','opacity'].includes(event.action))queueMicrotask(()=>fromNative());
      }
    };
  },scale);
  await page.goto('https://paperdeck.local/index.html');
  page.setDefaultTimeout(4000);
  const settle=()=>page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))));
  async function fit(){
    await settle();
    for(let i=0;i<3;i++){
      const {height,compact,dialog}=await page.evaluate(()=>window.last);
      const mini=compact==='1'&&dialog!=='1';
      const w=mini?Math.trunc(348*Math.max(100,scale)/100):620;
      const h=mini?Math.min(640,Math.max(90,+height)):Math.min(850,Math.max(dialog==='1'?560:224,+height));
      if(page.viewportSize().height===h&&page.viewportSize().width===w)break;
      await page.setViewportSize({width:w,height:h});
      await settle();
    }
  }
  const shot=async name=>{
    if(out&&scale===100)await page.screenshot({path:path.join(out,'Windows-'+name+'.png')});
  };
  await page.evaluate(()=>{
    portableEvent({kind:'init',accounts:{OpenReview:true,IEEE:true}});
    const papers=[
      ['OpenReview','CVPR 2027','Learning Depth from Moving Shadows','4053',0,'','',true],
      ['OpenReview','CVPR 2027','Graph Search with Adaptive Routing','4171',1,'','',false],
      ['OpenReview','ACL ARR 2026','Efficient Reasoning with Small Models','2718',2,'4.00/5','4.5/5',false],
      ['OpenReview','ACL ARR 2026','A Closer Look at Multilingual Retrieval','3144',0,'3.67/5','4/5',false],
      ['IEEE','IEEE Transactions on Multimedia','Temporal Constraints in Scene Reconstruction','TMM-01234',3,'','',false],
      ['IEEE','IEEE Transactions on Image Processing','Local Priors for Image Restoration','TIP-05678',1,'','',false]
    ].map(([source,venue,title,number,role,rating,assessment,accepted],i)=>({id:'demo-'+i,title,source,venue,number,role:Deck.roles[role],rating,score:rating,assessment,
      date:'2026-11-0'+(7-i),status:accepted?'accepted':'pending',detail:source==='IEEE'?'Under Review':''}));
    save(Deck.merge([],papers),'Example','AoE',true);
  });
  await fit();
  assert.equal(await page.locator('.paper:visible').count(),6);
  await shot('Widget');
  await page.locator('header .brand').click();
  await page.locator('.widget-grip').click();
  await page.locator('.widget-hide').click();
  for(const action of ['move','resize','hide'])assert(await page.evaluate(k=>log.some(e=>e.action===k),action));
  await page.locator('#compact').click();await fit();
  await shot('Overview');
  assert.equal(await page.locator('.widget-totals button').first().innerText(),'共 6 篇');
  assert.equal(await page.locator('.widget-health[data-status=ok]').count(),2);
  assert.equal(await page.locator('.widget-grip:visible').count(),0);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth>innerWidth),false);
  assert.equal(await page.evaluate(()=>last.scale),String(scale));
  await page.locator('#roles button').first().click();
  assert.equal(await page.locator('.widget-totals button').first().innerText(),'共 2 篇');
  await page.locator('#roles button').first().click();
  await page.locator('#refresh-now').click();
  assert(await page.evaluate(()=>log.some(e=>e.cmd==='sync'&&e.name==='OpenReview')));
  await page.evaluate(()=>portableEvent({kind:'result',name:'OpenReview',reason:'unavailable'}));
  assert.equal(await page.locator('.widget-health[data-status=warn]').count(),1);
  await page.locator('.source-toggle').first().click();await fit();
  assert.equal(await page.locator('.paper:visible').count(),4);
  await page.locator('#more').click();await fit();
  assert.equal(await page.evaluate(()=>last.dialog),'1');
  await page.locator('#desktop-opacity').selectOption('90');
  assert.equal(await page.evaluate(()=>view.opacity),90);
  await page.locator('#desktop-mode').click();
  assert.equal(await page.locator('body.widget').count(),0);
  await page.locator('#desktop-mode').click();
  await page.locator('#close').click();await fit();
  assert.equal(await page.evaluate(()=>last.dialog),'0');
  await page.evaluate(()=>{
    save(Deck.merge(records,['Elsevier','Springer Nature','Taylor & Francis','Wiley','CMT','Frontiers','BMJ','ScholarOne'].map((source,i)=>({
      id:'publisher-'+i,source,title:'Fixture '+source,venue:'An exceptionally long journal title '.repeat(3),status:'pending'
    }))));
    fromNative({action:'toggle'});
  });await fit();
  assert.equal(await page.locator('.source-section:visible').count(),2);
  assert.equal(await page.locator('.widget-sites').innerText(),'+8');
  await page.locator('.widget-sites').click();await fit();
  assert.equal(await page.locator('.source-section:visible').count(),10);
  assert.equal(await page.locator('.source-section:visible').filter({hasText:'ScholarOne'}).count(),1);
  assert.equal(await page.locator('.source-section:visible').filter({hasText:'BMJ'}).count(),1);
  assert.equal(await page.locator('.source-section:visible').filter({hasText:'Frontiers'}).count(),1);
  assert.equal(await page.evaluate(()=>records.length),14);
  await page.locator('#compact').click();await fit();
  await page.reload();await fit();
  assert.equal(await page.locator('body.widget.mini').count(),1);
  assert.equal(await page.evaluate(()=>records.length),14);
  assert.equal(await page.locator('.source-section:visible').count(),2);
  await page.locator('#roles button').first().click();
  await page.locator('.widget-totals button').first().click();await fit();
  assert.equal(await page.locator('.paper:visible').count(),2);
  await page.locator('#roles button').first().click();
  await page.evaluate(()=>fromNative({action:'settings'}));await fit();
  assert.equal(await page.locator('#desktop-mode').isChecked(),true);
  await page.locator('#close').click();await fit();
  await page.setViewportSize({width:380,height:235});
  await settle();
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth>innerWidth),false);
  await page.evaluate(()=>save([]));await fit();
  assert.equal(await page.locator('#empty:visible').count(),1);
  assert.equal(await page.locator('#compact:visible').count(),0);
  assert.deepEqual(errors,[]);
  console.log('PASS widget',scale+'%','layout, drag/resize commands, 10 platforms, totals, filters, refresh, warning, mode and opacity');
  await page.close();
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-extensions','--disable-sync']});
 try{for(const n of [100,80,150])await test(browser,n)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
