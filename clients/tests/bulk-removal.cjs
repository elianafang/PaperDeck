// Run with prepared Windows, Android and Linux assets/ui directories.
// Nothing here reads real accounts, connects to portals or uses a user profile.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),path=require('node:path');
async function check(browser,dir){
  const page=await browser.newPage({viewport:{width:390,height:844},serviceWorkers:'block',locale:'zh-CN'});
  page.setDefaultTimeout(4000);
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.on('dialog',d=>d.accept());
  await page.route('**/*',r=>{
    const url=new URL(r.request().url());
    if(url.host==='paperdeck.local')return r.fulfill({path:path.join(dir,path.basename(url.pathname))});
    return r.abort();
  });
  await page.addInitScript(()=>{
    const noop=()=>{};
    window.PaperDeck={post:noop};
    window.chrome=window.chrome||{};
    window.chrome.webview={postMessage:noop,addEventListener:noop};
    window.webkit={messageHandlers:{paperdeck:{postMessage:noop}}};
    localStorage.setItem('paperdeck.auto.1',JSON.stringify({period:0,install:false}));
  });
  await page.goto('https://paperdeck.local/index.html');
  const platform=await page.evaluate(()=>{
    portableEvent({kind:'init',accounts:{}});
    save([],'Demo Author');
    return document.documentElement.dataset.platform||platform;
  });
  const current={source:'IEEE',publication:'IEEE TMM',title:'Video retrieval with sparse labels',number:'TMM-01',status:'Under Review',submittedAt:1750000000};
  const rows=[current,{...current,title:'Peer review models',number:'TMM-02',status:'Accepted'},
    {...current,title:'Efficient image retrieval',number:'TMM-03',status:'Rejected'},
    {...current,number:'TMM-04',submittedAt:1730000000}];
  const withdrawn=[{source:'CMT',console:'Conference-A',venue:'Conference A',number:'123',title:'Adaptive graph learning',status:'Withdrawn'}];
  const sync=async()=>{for(const items of [rows,withdrawn])await page.evaluate(items=>receivePapers(JSON.stringify({rows:items}),items[0].source),items)};
  const counts=()=>page.locator('#counts b').evaluateAll(nodes=>nodes.map(n=>Number(n.textContent)));
  const data=()=>page.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.local.v1')));
  const button=name=>page.getByRole('button',{name,exact:true});
  const boxes=page.locator('.cleanup-list input');
  const open=()=>page.locator('#history-cleanup').click();
  await sync();
  const original=await data();
  assert.deepEqual(await counts(),[2,1,1,3]);
  await page.locator('#counts button').nth(3).click();
  await page.locator('#search').fill('TMM-03');
  await open();
  assert.equal(await boxes.count(),1);
  await page.keyboard.press('Escape');
  await page.locator('#search').fill('');
  await open();
  assert.equal(await boxes.count(),3);
  assert.equal(await page.locator('.cleanup-list input:checked').count(),3);
  assert.match(await page.locator('.cleanup-list').innerText(),/TMM-04.*旧稿/);
  assert.doesNotMatch(await page.locator('.cleanup-list').innerText(),/TMM-0[12]/);
  assert.ok(await page.locator('#modal').evaluate(m=>m.scrollWidth<=m.clientWidth+1));
  if(process.env.PD_PREVIEW)await page.screenshot({path:path.join(process.env.PD_PREVIEW,platform+'.png')});
  await button('全不选').click();
  assert.ok(await button('临时删除').isDisabled() && await button('永久删除…').isDisabled());
  await button('全选').click();
  await boxes.first().uncheck();
  await button('取消').click();
  assert.deepEqual(await data(),original);
  // A newer result may move an item out of history before confirmation.
  await open();
  await page.evaluate(()=>save(records.map(p=>p.number==='TMM-03'?{...p,status:'accepted'}:p)));
  await button('临时删除').click();
  assert.match(await page.locator('#error').innerText(),/已变化/);
  assert.equal((await data()).papers.length,5);
  await button('取消').click();
  await sync();
  await open();
  await page.locator('.cleanup-list label').filter({hasText:'TMM-03'}).locator('input').uncheck();
  await button('临时删除').click();
  assert.deepEqual(await counts(),[2,1,1,1]);
  assert.deepEqual((await data()).papers.map(p=>p.number).sort(),['TMM-01','TMM-02','TMM-03']);
  await sync();
  assert.deepEqual(await counts(),[2,1,1,3]);
  await page.locator('#more').click();
  await page.locator('#settings input[name=author]').fill('Unsaved');
  await page.locator('#cleanup').click();
  await button('永久删除…').click();
  await button('取消').click();
  assert.equal(await page.locator('#settings input[name=author]').inputValue(),'Unsaved');
  await page.locator('#cleanup').click();
  await button('永久删除…').click();
  const snapshot=await data();
  await page.evaluate(()=>{window.realSave=Storage.prototype.setItem;Storage.prototype.setItem=()=>{throw Error('quota')}});
  await button('确认永久删除').click();
  assert.match(await page.locator('#error').innerText(),/无法保存/);
  assert.deepEqual(await data(),snapshot);
  await page.evaluate(()=>{Storage.prototype.setItem=window.realSave});
  await button('确认永久删除').click();
  assert.deepEqual(await counts(),[2,1,1,0]);
  await page.reload();
  await page.evaluate(()=>portableEvent({kind:'init',accounts:{}}));
  await sync();
  assert.deepEqual(await counts(),[2,1,1,0]);
  await page.locator('#more').click();
  await page.locator('#transfer').fill(JSON.stringify(original));
  await page.locator('#import').click();
  assert.deepEqual((await data()).papers.map(p=>p.number).sort(),['TMM-01','TMM-02']);
  await page.locator('#more').click();
  await page.locator('#cleanup').click();
  assert.match(await page.locator('#view').innerText(),/暂无可清理/);
  assert.deepEqual(errors,[]);
  console.log('PASS',platform,'history scope, cancellation, stale preview, temporary restoration, failed save, permanent refresh and import');
  await page.close();
}
(async()=>{
  assert.ok(process.argv.length>2,'pass prepared assets/ui paths');
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'});
  try{for(const dir of process.argv.slice(2))await check(browser,dir)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
