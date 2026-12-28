// Verify local demo behaviour without sending requests to real submission platforms.
const {chromium}=require('playwright'),fs=require('node:fs'),assert=require('node:assert/strict'),path=require('node:path');
(async()=>{
  const root=path.resolve(process.argv[2]||'site');
  const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true});
  try {
    const page=await browser.newPage({reducedMotion:'reduce'});
    page.setDefaultTimeout(4000);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    await page.route('**/*',r=>{
      const u=new URL(r.request().url()), file=path.resolve(root,'.'+u.pathname+(u.pathname.endsWith('/')?'index.html':''));
      return u.hostname==='paperdeck.pilab.work' && file.startsWith(root+path.sep) && fs.existsSync(file)?r.fulfill({path:file}):r.abort();
    });
    const click=selector=>page.locator(selector).click();
    const toggle=key=>click('#platform-options input[value="'+key+'"]');
    for(const lang of ['zh','en','ja','ko','hi','de','fr','ru']){
      for(const width of [320,1280]) {
        await page.setViewportSize({width,height:900});
        await page.goto('https://paperdeck.pilab.work/'+lang+'/');
        assert.deepEqual(errors,[]);
        assert.equal(await page.locator('#sync-times>div').count(),2);
        assert.equal(await page.locator('#row-springer').count(),0);
        assert.ok(await page.locator('.summary [data-filter=""]').evaluate(e=>getComputedStyle(e).backgroundColor!=='rgba(0, 0, 0, 0)'));
        assert.equal(await page.locator('#paper-4 .score').evaluate(e=>getComputedStyle(e).color),'rgb(156, 214, 255)');
        assert.equal(await page.locator('#paper-4 .score small').evaluate(e=>getComputedStyle(e).color),'rgb(255, 142, 186)');
        await click('#sidebar-mode');
        assert.equal(await page.locator('.nc-row').count(),5);
        await click('#nc-medium');
        assert.equal(await page.locator('.nc-row').count(),2);
        await click('#nc-edit');
        for(const id of [7,4,1]) await click('#nc-choices input[value="'+id+'"]');
        await click('button[data-up="1"]');
        await click('#nc-save');
        assert.match(await page.locator('.nc-row strong').first().innerText(),/Reasoning with Short Contexts/);
        await click('#nc-large');
        assert.equal(await page.locator('.nc-row').count(),3);
        await click('#nc-edit');
        await click('#nc-auto');
        await click('#nc-cancel');
        assert.equal(await page.locator('.nc-row').count(),3);
        await click('#nc-edit');
        await click('#nc-auto');
        await click('#nc-save');
        assert.equal(await page.locator('.nc-row').count(),5);
        await click('#desktop-mode');
        assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth <= innerWidth+1),lang+' overflow');
        await click('#platform-picker');
        await toggle('springer');
        await toggle('elsevier');
        await click('#demo-platforms button');
        assert.equal(await page.locator('#sync-times .more-sources').innerText(),'+2');
        assert.equal(await page.locator('#paper-14').isVisible(),true);
        assert.match(await page.locator('.summary').innerText(),/13/);
        await click('#compact');
        assert.equal(await page.locator('.mini-source').count(),2);
        await click('#mini .more-sources');
        for(const key of ['conference','ieee','elsevier','springer']) await toggle(key);
        await page.keyboard.press('Escape');
        assert.equal(await page.locator('#refresh').isDisabled(),true);
        await click('#mini .more-sources, #platform-picker');
        for(const key of ['cmt','taylor','wiley']) await toggle(key);
        await page.keyboard.press('Escape');
        await click('#compact');
        assert.match(await page.locator('#row-cmt').innerText(),/CMT/);
        assert.match(await page.locator('#body-cmt').innerText(),/DemoConf 2027/);
        assert.match(await page.locator('#row-taylor').innerText(),/Taylor & Francis/);
        assert.match(await page.locator('#row-wiley').innerText(),/Wiley/);
        assert.match(await page.locator('.summary [data-filter=""]').innerText(),/3/);
        await click('#platform-picker');
        for(const key of ['cmt','taylor','wiley']) await toggle(key);
        await page.keyboard.press('Escape');
        await click('#compact');
        await click('#compact');
        await click('#submissions .more-sources');
        await toggle('springer');
        await click('#demo-platforms button');
        assert.equal(await page.locator('#sync-times>div').count(),1);
        const before=await page.locator('#paper-14').innerText();
        await click('#refresh');
        await page.waitForSelector('#refresh:enabled');
        assert.notEqual(await page.locator('#paper-14').innerText(),before);
        await click('#reset');
        assert.match(await page.locator('.summary').innerText(),/10/);
        assert.equal(await page.locator('#row-springer').count(),0);
        assert.ok(await page.locator('.demo .bar').evaluate(e=>e.scrollWidth<=e.clientWidth+1),lang+' '+width);
        assert.deepEqual(errors,[]);
      }
      console.log('Demo PASS',lang);
    }
  } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
