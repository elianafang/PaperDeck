// Run after prepare.py with the paths to each target's ui/ directory.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),path=require('node:path');
async function test(browser,dir,width){
  const page=await browser.newPage({viewport:{width,height:790},locale:'zh-CN'});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',route=>{
    const url=new URL(route.request().url());
    return url.hostname==='paperdeck.local' ? route.fulfill({path:path.join(dir,path.basename(url.pathname))}) : route.abort();
  });
  await page.addInitScript(()=>{
    window.PaperDeck={post(){}};
    window.chrome=window.chrome||{};
    window.chrome.webview={postMessage(){}};
    window.webkit={messageHandlers:{deck:{postMessage(){}}}};
  });
  await page.goto('https://paperdeck.local/index.html');
  const platform=await page.locator('html').getAttribute('data-platform');
  const report=await page.evaluate(()=>{
    const bar=document.querySelector('.auto-card,.sync-status');
    const names=platform==='ios'?['OpenReview','IEEE','Elsevier']:['OpenReview','IEEE','Elsevier','Springer Nature','Taylor & Francis','Wiley'];
    const sync=(name,ok)=>platform==='ios'?window.updateSource(name,ok?'已刷新':'请在官网完成验证',ok,Date.now()):
       window.portableEvent({kind:'result',name,reason:ok?'ok':'unavailable',data:'{"rows":[]}'});
    const papers=names.map((source,i)=>({id:'test-'+i,source,venue:'Demo',title:'Demo '+i,status:'pending'}));
    const set=rows=>save(Deck.merge([],rows),'Example','AoE',true);
    const statuses=()=>Array.from(bar.querySelectorAll('b'),b=>b.textContent);
    const sections=()=>Array.from(document.querySelectorAll('.source-section'),g=>g.dataset.source);
    if(platform!=='ios')window.portableEvent({kind:'init',accounts:{}});
    const warningSite=platform==='ios'?'Elsevier':'Springer Nature';
    sync(warningSite,true);
    const hidden=bar.hidden && bar.offsetHeight===0;
    set(papers.slice(0,2));
    const two=statuses();
    sync(warningSite,false);
    const warning=statuses(), notAdded=sections();
    if(bar.scrollWidth>bar.clientWidth+1)throw Error('warning overflow');
    sync(warningSite,true);
    const recovered=statuses();
    set(papers);
    const capped=statuses();
    bar.querySelector('.sync-more').click();
    const all=statuses();
    if(bar.scrollWidth>bar.clientWidth+1)throw Error('expanded overflow');
    bar.querySelector('.sync-more').click();
    set([papers[1],{...papers[2],status:'rejected'}]);
    const main=sections(),remaining=statuses();
    $('counts').children[3].click();
    const history=sections();
    set([]);
    return {hidden,two,warning,notAdded,recovered,capped,all,main,remaining,history,removed:bar.hidden&&bar.offsetHeight===0,names};
  });
  assert.equal(report.hidden,true);
  assert.deepEqual(report.two,['OpenReview','IEEE']);
  assert.deepEqual(report.warning,[platform==='ios'?'Elsevier':'Springer Nature','OpenReview']);
  for(const key of ['notAdded','recovered','capped'])assert.deepEqual(report[key],report.two);
  assert.deepEqual(report.all,report.names);
  assert.deepEqual(report.main,['IEEE']);
  assert.deepEqual(report.remaining,['IEEE']);
  assert.deepEqual(report.history,['Elsevier']);
  assert.equal(report.removed,true);
  assert.deepEqual(errors,[]);
  console.log('PASS',platform,width,'empty, warning, recovery, overflow, archive and last removal');
  await page.close();
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-extensions','--disable-sync']});
 try{
   assert.ok(process.argv.length>2);
   for(const dir of process.argv.slice(2))for(const width of [320,390,1024])await test(browser,dir,width);
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
