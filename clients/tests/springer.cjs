// Run against the assets unpacked from a test APK or Windows package.
// Every HTTP request is intercepted. No account or network access is used.
const {chromium}=require('playwright');
const path=require('node:path'), fs=require('node:fs'), assert=require('node:assert/strict');
const name='Springer Nature', home='https://link.springernature.com/home/';
const account='fixture@example.invalid', pass='not-a-password';
const login='https://idp.springernature.com/auth/personal/springernature';
async function check(browser,dir){
  const file=f=>fs.readFileSync(path.join(dir,f),'utf8');
  const script=f=>file(f+'.js').replace('__PROVIDER__',name);
  const probe=script('probe'), reader=script('reader');
  const fill=password=>script('fill').replace('__CREDENTIAL__',JSON.stringify({username:account,password}));
  const p=await browser.newPage({viewport:{width:390,height:844}});
  const errors=[];p.on('pageerror',e=>errors.push(e.message));
  let markup='';
  await p.route('**/*',r=>{
    const u=new URL(r.request().url());
    if(u.hostname==='paperdeck.local'){
      const f=path.basename(u.pathname);
      if(!['index.html','automation.js','automation.css','model.js','deck.js','deck.css','icon.png','touch.png'].includes(f))return r.abort();
      return r.fulfill({path:path.join(dir,'ui',f)});
    }
    return r.fulfill({contentType:'text/html',body:markup});
  });
  const load=async(url,html)=>{markup=html;await p.goto(url);};
  const form=(inputs,label='Log in',action='/auth/personal')=>'<h1>Log in</h1><form method="post" action="'+action+'">'+inputs+'<button>'+label+'</button></form>'+
   '<script>window.count=0;document.forms[0].onsubmit=e=>{e.preventDefault();window.count++}</script>';
  const email='<input type="email">',password='<input type="password">';
  for(const [u,html,mode] of [
    [login,form(email+password),'credentials'],
    [login,form(email,'Continue'),'identify'],
    [login+'/password',form('<input type=hidden name=email value="'+account+'">'+password),'credentials'],
    [login,form(email+password,'Log in','https://example.invalid/'),'manual'],
    [login,'Verification code'+form(email+password),'verify'],
    [login,'Incorrect password'+form(email+password),'denied'],
    [login,'429 Too many requests','limit'],
    [login+'/register',form(email+password),'manual']
  ]){
    await load(u,html);
    assert.equal(await p.evaluate(probe),mode);
    if(mode==='credentials'||mode==='identify'){
      assert.equal(await p.evaluate(fill(mode==='identify'?'':pass)),'sent');
      await p.waitForFunction(()=>window.count===1,undefined,{timeout:2200});
      if(mode==='credentials')assert.equal(await p.locator('input[type=password]').inputValue(),pass);
    }else assert.ok(!await p.evaluate(()=>window.count));
  }
  await load('https://idp.springernature.com.example.invalid/auth/personal',form(email+password));
  assert.equal(await p.evaluate(fill(pass)),'manual');
  const profile='https://my-profile.springernature.com/';
  for(const [url,link,label] of [[profile,login,'Log in'],[profile,home,'Your research'],[home,login,'Sign in']]){
    await load(url,'<main><h1>Your research</h1><a href="'+link+'">'+label+'</a></main>');
    await Promise.all([p.waitForURL(link,{timeout:3500}),p.evaluate(reader)]);
  }
  await load(profile,'<main><h1>Your research</h1><a href="https://example.invalid/">Log in</a></main>');
  assert.equal(await p.evaluate(reader),'');
  assert.equal(p.url(),profile);
  const panel=(body,count=2)=>'<main><h2>Your research</h2><button aria-controls="submitted" role="tab" aria-selected="true">Submitted ('+count+')</button>'+
   '<section id="submitted">'+body+'</section><section id="published"><article><h3>Other publication</h3><p>Journal: Another</p><p>Accepted</p></article></section></main>';
  const cards='<article><h3>Older study</h3><div>Journal: Sample journal</div><p>Manuscript ID: X-01</p><p>Submission status: Under review</p><p>Submitted on: 2025-02-01</p></article>'+
   '<article data-submission-id="X-01"><h3>Recent study</h3><p data-test="journal-name">Other journal</p><p data-test="status">Accepted</p><time datetime="2025-03-01"></time></article>';
  await load(home,panel(cards));
  assert.equal(await p.evaluate(probe),'read');
  const data=await p.evaluate(reader);
  const rows=JSON.parse(data).rows;
  assert.deepEqual(rows.map(r=>[r.source,r.title,r.number,r.publication,r.status]),[
    [name,'Recent study','X-01','Other journal','Accepted'],[name,'Older study','X-01','Sample journal','Under review']]);
  await load(home,panel(cards,3));
  assert.match(JSON.parse(await p.evaluate(reader)).error,/未完整/);
  await load(home,panel('<p>No submissions</p>',0));
  assert.deepEqual(JSON.parse(await p.evaluate(reader)).rows,[]);
  await load(home,'<h1>Service unavailable</h1>');
  assert.equal(await p.evaluate(reader),'');
  await p.addInitScript(()=>{
    window.sent=[];
    window.PaperDeck={post:s=>window.sent.push(JSON.parse(s))};
    window.chrome=window.chrome||{};
    window.chrome.webview={postMessage:s=>window.sent.push(JSON.parse(s))};
  });
  await p.goto('https://paperdeck.local/index.html');
  await p.evaluate(name=>window.portableEvent({kind:'init',accounts:{[name]:true}}),name);
  const version=await p.locator('html').getAttribute('data-platform');
  if(version==='windows')await p.setViewportSize({width:1024,height:700});
  assert.equal(await p.locator('#sources .source').filter({hasText:name}).count(),1);
  assert.ok(await p.evaluate(name=>window.sent.some(m=>m.cmd==='sync'&&m.name===name),name));
  const result=async(reason,data)=>p.evaluate(e=>window.portableEvent(e),{kind:'result',name,reason,data});
  await result('ok',data);
  const group=p.locator('[data-source="Springer Nature"]');
  assert.equal(await group.locator('.paper').count(),2);
  await p.locator('#refresh-now').click();
  await result('ok',data);
  await p.locator('#refresh-now').click();
  await result('unavailable',null);
  assert.match(await p.locator('body').textContent(),/官网服务暂不可用（HTTP 503）/);
  assert.equal(await group.locator('.paper').count(),2);
  const requests=()=>p.evaluate(name=>window.sent.filter(m=>m.cmd==='sync'&&m.name===name).length,name);
  const n=await requests();
  await p.locator('#refresh-now').click();
  assert.equal(await requests(),n+1);
  await result('offline',null);
  assert.equal(await group.locator('.paper').count(),2);
  await p.reload();
  assert.equal(await group.locator('.paper').count(),2);
  assert.deepEqual(errors,[]);
  console.log('PASS',version,'packaged login, forms, limits, domains, Submitted, grouping, refresh, persistence and failure retention');
  await p.close();
}
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-sync','--disable-extensions']});
  try{assert.ok(process.argv.length>2);for(const dir of process.argv.slice(2))await check(browser,dir);}
  finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
