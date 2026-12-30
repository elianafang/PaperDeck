// Exercise the generated scripts for all three clients on offline documents only.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path');
const tf='Taylor & Francis',wi='Wiley',email='fixture@example.invalid',secret='fixture-only';
const identity='https://accounts.taylorfrancis.com/identity/#/login',connect='https://wiley.scienceconnect.io/login';
const fr='Frontiers',front='https://www.frontiersin.org/people/login';
const frontForm='<h1>Login</h1><form><input name="emailAddress"><input type="password" name="password"><button id="button-login">Log in with email</button><button>Continue with ORCID</button></form>';
const login='<form><input name="inputEmail" id="inputEmail"><input name="password" type="password"><button id="loginBtn" type="submit">Login</button></form>';
const first='<iframe hidden></iframe><form action="#"><input type="email" name="email" id="email-input"><button id="sign-in-btn" type="submit">继续</button></form>';
const second='<form action="#"><input name="email" type="hidden" value="'+email+'"><input type="password"><button type="submit">Sign in</button></form>';
async function check(browser,dir) {
  const page=await browser.newPage({serviceWorkers:'block'});
  let html, p;
  const script=file=>fs.readFileSync(path.join(dir,file+'.js'),'utf8').replace('__PROVIDER__',p);
  const probe=()=>page.evaluate(script('probe'));
  const fill=password=>page.evaluate(script('fill').replace('__CREDENTIAL__',JSON.stringify({username:email,password})));
  await page.route('**/*',route=>route.fulfill({contentType:'text/html; charset=utf-8',body:html}));
  async function open(provider,url,form){
    p=provider;html=form;
    await page.goto('about:blank');await page.goto(url);
    await page.evaluate(()=>{
      window.clicks=0;
      document.addEventListener('submit',e=>{window.prevented=e.defaultPrevented;e.preventDefault();window.clicks++});
    });
  }
  for(const [provider,url,form,identify] of [[fr,front,frontForm,false],[tf,identity,login,false],[wi,connect,first,true],[wi,connect,second,false]]){
    await open(provider,url,form);
    assert.equal(await probe(),identify?'identify':'credentials');
    if(identify) assert.equal(await fill(secret),'manual');
    assert.ok(['sent',identify?'identified':'submitted'].includes(await fill(identify?'':secret)));
    await page.waitForFunction(()=>window.clicks===1,null,{timeout:2200});
    assert.deepEqual(await page.evaluate(()=>[window.prevented,...Array.from(document.querySelectorAll('input'),e=>e.value)]),identify?[true,email]:[true,email,secret]);
  }
  for(const [provider,url,form] of [
    [fr,front.replace('login','register'),frontForm],
    [fr,front.replace('.org/', '.org.invalid/'),frontForm],
    [fr,front,frontForm.replace('<form>','<form action="https://example.invalid/">')],
    [fr,front,frontForm.replace('id="button-login"','formaction="/other" id="button-login"')],
    [fr,front,frontForm.replace('Log in with email','Continue with ORCID')],
    [fr,front,frontForm+'<input autocomplete="one-time-code">'],
    [fr,front,frontForm+'<p>Invalid email or password</p>'],
    [tf,identity,login.replace('<form>','<form action="https://outside.invalid/">')],
    [tf,identity,login.replace('id="loginBtn"','id="loginBtn" formaction="/elsewhere"')],
    [tf,identity.replace('login','register'),login],
    [tf,identity,login+'<input autocomplete="one-time-code">'],
    [tf,identity,login+'<p>Too many requests</p>'],
    [wi,connect,second.replace(email,'another@example.invalid')],
    [wi,connect+'#reset',second],
    [wi,connect,second+'<h1>Reset your password</h1>'],
    [wi,connect,second+'<p>Incorrect password</p>'],
    [wi,'https://orcid.org/signin',second],
    [tf,'https://orcid.org/oauth/authorize',login],
    [wi,'https://scienceconnect.io/proxy/api/oauth/2/orcid/callback?code=demo',second],
    [tf,'https://api.taylorfrancis.com/v2/auth/user/auth/orcid/callback',login],
    [tf,'https://new-api.taylorfrancis.com/user-auth/authorize',login],
    [wi,'https://different.invalid/login',second],
    [wi,'https://authors.wiley.com/dashboard',second]
  ]){
    await open(provider,url,form);
    await fill(secret);
    await page.waitForTimeout(390);
    assert.deepEqual(await page.evaluate(()=>[window.clicks,document.querySelector('[type=password]').value]),[0,'']);
  }
  await page.close();
  console.log('PASS',path.basename(path.dirname(dir)),path.basename(dir),'publisher login, two-step email, redirects, form targets, account mismatch, challenge and refusal');
}
(async()=>{
  assert.ok(process.argv.length>2);
  const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-sync','--disable-extensions']});
  try {for(const dir of process.argv.slice(2))await check(browser,dir)} finally {await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
