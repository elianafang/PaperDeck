// Pass prepared Windows, Android and iOS UI directories. All requests are intercepted.
const {chromium}=require('playwright');
const path=require('node:path'),assert=require('node:assert/strict');
async function verify(browser,dir,width,density) {
  const page=await browser.newPage({viewport:{width,height:870},deviceScaleFactor:density});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',route=>{
    const url=new URL(route.request().url());
    return url.hostname==='paperdeck.local'?route.fulfill({path:path.join(dir,path.basename(url.pathname))}):route.abort();
  });
  await page.addInitScript(()=>{
    window.events=[];
    const post=v=>events.push(JSON.parse(v));
    window.PaperDeck={post};window.chrome=window.chrome||{};window.chrome.webview={postMessage:post};
    window.webkit={messageHandlers:{deck:{postMessage:x=>events.push(x)}}};
    localStorage.setItem('paperdeck.auto.1',JSON.stringify({period:0,install:false}));
  });
  await page.goto('https://paperdeck.local/index.html');
  const result=await page.evaluate(()=>{
    const sites=['OpenReview','IEEE','Springer Nature','Taylor & Francis','Wiley'],counts=[];
    if(platform!=='ios')sites.push('CMT');
    const groups={},accounts={};
    const second=site=>site+'~'+String(sites.indexOf(site)+1).repeat(32);
    for(const site of sites){
      groups[site]=[{key:site,label:'主账号'},{key:second(site),label:'Lab'}];
      accounts[site]=accounts[second(site)]=true;
    }
    if(platform==='ios')profileChoices(groups);
    else portableEvent({kind:'init',accounts,hasPin:true});
    function deliver(source,key,ids){
      const rows=ids.map(number=>({source,number,title:source+' manuscript '+number,venue:'Example',status:'Under Review'}));
      const data=JSON.stringify({rows});
      if(platform==='ios')mergeDelivery(source,data,Date.now(),'已刷新',key);
      else portableEvent({kind:'result',name:key,reason:'ok',data});
    }
    for(const site of sites){
      deliver(site,site,['a','b']);
      deliver(site,second(site),['b','c']);
    }
    const read=()=>counts.push(Number($('counts').querySelector('b').textContent));
    read();
    const filters=document.querySelectorAll('#profile-filters select');
    for(const sel of filters){
      sel.selectedIndex=2;sel.onchange();read();
    }
    for(const sel of filters){sel.selectedIndex=0;sel.onchange()}
    read();
    if(platform!=='ios'){
      $('refresh-now').click();
      const next=()=>events.filter(e=>e.cmd==='sync').map(e=>e.name);
      const first=next();
      portableEvent({kind:'result',name:first[0],reason:'limit'});
      const after=next();
      for(const k of sites.slice(1).flatMap(s=>[s,second(s)]))
        portableEvent({kind:'result',name:k,reason:'offline'});
      read();
      if(first.length!==1||after.length!==2||after[1]!=='IEEE'||next().length!==11)throw Error('queue '+JSON.stringify(next()));
    }else{
      read();
      updateSource(second('IEEE'),'需要验证',false);
      const digest=events.findLast(e=>e.cmd==='summary').value;
      if(digest.health.IEEE!=='warning'||Object.keys(digest.updated).some(k=>k.includes('~')))throw Error('widget summary');
    }
    return {counts,platform};
  });
  assert.deepEqual(result.counts,result.platform==='ios'?[15,14,13,12,11,10,15,15]:[18,17,16,15,14,13,12,18,18]);
  await page.locator('#more').click();
  const sizes=await page.evaluate(()=>{
    const slider=$('font-size'),out=[];
    for(const n of [80,100,150]){
      slider.value=String(n);slider.oninput();slider.onchange();
      out.push(parseFloat(getComputedStyle($('counts').querySelector('b')).fontSize));
    }
    return out;
  });
  assert.ok(sizes[0]<sizes[1] && sizes[1]<sizes[2],String(sizes));
  if(result.platform!=='ios'){
    assert.equal(await page.locator('.add-login').count(),6);
    await page.locator('.add-login').nth(1).click();
    await page.locator('#account-lock input').first().fill('fixture-only');
    await page.locator('#account-lock [type=submit]').click();
    await page.evaluate(()=>{
      const req=events.findLast(e=>e.cmd==='authorize');
      if(!/^IEEE~[a-f0-9]{32}$/.test(req.name))throw Error('invalid profile key');
      portableEvent({kind:'editor',name:req.name,ticket:req.ticket,hasPin:true});
    });
    assert.equal(await page.locator('input[placeholder*="实验室"]').count(),1);
  }
  await page.reload();
  const saved=await page.evaluate(()=>[records.length,records.filter(p=>p.profiles?.length===2).length,document.documentElement.style.getPropertyValue('--text-scale')]);
  assert.deepEqual(saved,result.platform==='ios'?[15,5,'1.5']:[18,6,'1.5']);
  if(result.platform==='ios'){
    assert.equal(await page.evaluate(()=>events.findLast(e=>e.cmd==='summary').value.health.IEEE),'warning');
  }
  assert.deepEqual(errors,[]);
  console.log('PASS',result.platform,width,density,'multiple accounts, ownership, dedup, filters, persistence, text sizes',sizes);
  await page.close();
}
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-extensions','--disable-sync']});
  try{
    for(const dir of process.argv.slice(2)){
      await verify(browser,dir,390,2);
      await verify(browser,dir,1024,1.25);
      await verify(browser,dir,720,1.5);
    }
  }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
