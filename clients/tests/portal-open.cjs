// Run against each prepared UI. No real accounts, profile data or network requests.
const {chromium}=require('playwright');
const path=require('node:path'),assert=require('node:assert/strict');

async function test(browser,dir,width){
  const page=await browser.newPage({viewport:{width,height:790},locale:'zh-CN',hasTouch:width===320});
  page.setDefaultTimeout(3500);
  const errors=[],key='IEEE~'+'a'.repeat(32);
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',route=>{
    const url=new URL(route.request().url());
    if(url.hostname!=='paperdeck.local'||url.pathname.startsWith('/connect/')){
      errors.push(url.href);return route.abort();
    }
    return route.fulfill({path:path.join(dir,path.basename(url.pathname))});
  });
  await page.addInitScript(key=>{
    window.sent=[];
    const post=value=>sent.push(JSON.parse(value));
    window.PaperDeck={post};window.chrome=window.chrome||{};
    window.chrome.webview={postMessage:post};
    window.webkit={messageHandlers:{paperdeck:{postMessage:post}}};
    localStorage.setItem('paperdeck.auto.1',JSON.stringify({
      period:0,install:false,profiles:{[key]:{alias:'实验室'}},
      pause:{IEEE:'请打开官网完成登录和读取',[key]:'需要安全验证，请打开官网'}
    }));
  },key);
  await page.goto('https://paperdeck.local/index.html');
  const platform=await page.locator('html').getAttribute('data-platform');
  const send=ev=>page.evaluate(ev=>portableEvent(ev),ev);
  const status=(name,status)=>send({kind:'portal',name,status});
  const actions=()=>page.evaluate(()=>sent.filter(e=>['openProfile','sync'].includes(e.cmd)));
  const tap=node=>width===320?node.tap():node.click();
  const main=page.locator('.sync-cell').filter({hasText:'主账号'});
  const second=page.locator('.sync-cell').filter({hasText:'实验室'});
  const ok=name=>send({kind:'result',name,reason:'ok',data:'{"rows":[]}'});
  const accounts={OpenReview:true,IEEE:true,[key]:true,CMT:true};
  await send({kind:'init',accounts});
  assert.match(await main.innerText(),/打开官网/);
  assert.equal(await second.evaluate(b=>b.scrollWidth<=b.clientWidth+1),true);
  await tap(main.locator('strong'));
  assert.deepEqual(await actions(),[{cmd:'openProfile',name:'IEEE'}]);
  await status('IEEE','opened');
  await status('IEEE','closed');
  assert.match(await main.innerText(),/需登录/); // Closing alone does not mean success.
  await tap(page.locator('#refresh-now'));
  assert.equal((await actions()).at(-1).name,'OpenReview');
  await tap(second.locator('span'));
  assert.match(await page.locator('#view').innerText(),/正在刷新 OpenReview/);
  await tap(page.locator('#view').getByRole('button',{name:'取消'}));
  assert.equal((await actions()).length,2);
  await tap(second);
  await ok('OpenReview');
  assert.deepEqual((await actions()).slice(1),[{cmd:'sync',name:'OpenReview'},{cmd:'openProfile',name:key}]);
  await status(key,'opened');
  await page.evaluate(key=>receivePapers(JSON.stringify({rows:[{title:'Demo',source:'IEEE',number:'DEMO-1',status:'Under Review'}]}),key),key);
  assert.equal((await actions()).length,3);
  await status(key,'closed');
  assert.deepEqual((await actions()).at(-1),{cmd:'sync',name:'CMT'});
  await tap(main);
  await tap(page.locator('#close'));
  await ok('CMT');
  assert.equal((await actions()).length,4);
  const pause=await page.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.auto.1')).pause);
  assert.deepEqual(Object.keys(pause),['IEEE']);
  await tap(main);
  await status('IEEE','busy');
  assert.match(await page.locator('#view').innerText(),/请先关闭/);
  await tap(page.locator('#close'));
  await send({kind:'result',name:'IEEE',reason:'manual'});
  await tap(main);
  assert.deepEqual((await actions()).at(-1),{cmd:'openProfile',name:'IEEE'});
  await status('IEEE','opened');await status('IEEE','closed');
  if(platform!=='android'){
    await page.locator('#profile-filters select').selectOption(key);
    await tap(page.locator('.source-section .portal').first());
    assert.deepEqual((await actions()).at(-1),{cmd:'openProfile',name:key});
    await status(key,'opened');await status(key,'closed');
  }
  await page.clock.install();
  await tap(main);
  await page.clock.fastForward(8100);
  assert.match(await page.locator('#view').innerText(),/登录窗口未响应/);
  assert.equal(await page.locator('#refresh-now').isEnabled(),true);
  await page.locator('#close').click();
  const before=await actions();
  await send({kind:'init',accounts,multiProfile:false});
  await send({kind:'result',name:key,reason:'verify'});
  await tap(second);
  assert.match(await page.locator('#view').innerText(),/升级 Android System WebView/);
  assert.deepEqual(await actions(),before);
  assert.deepEqual(errors,[]);
  console.log('PASS',platform,width,'manual + verification, queue, cancel, profile, busy, unsupported');
  await page.close();
}
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args:['--disable-background-networking','--disable-extensions','--disable-sync']});
  try{
    for(const dir of process.argv.slice(2))for(const width of [320,840])await test(browser,dir,width);
  }finally{await browser.close();}
})().catch(err=>{console.error(err);process.exitCode=1;});
