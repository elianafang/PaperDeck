// Run after prepare.py. Check the packaged probe with synthetic page text only.
const fs=require('node:fs'), vm=require('node:vm'), assert=require('node:assert/strict');
const path=require('node:path');
const probe=new vm.Script(fs.readFileSync(path.join(__dirname,'../DeckAssets/probe.js'),'utf8')
  .replaceAll('__PROVIDER__','IEEE'));
const cases=[
  ['Unable to sign in?', 'wait'],
  ['Login    Unable to sign in? Need help?', 'wait'],
  ['Unable to sign in', 'wait', 'Unable to sign in'],
  ['Unable to sign in. Try again.', 'failed'],
  ['Authentication failed. Unable to sign in?', 'failed'],
  ['Account locked', 'locked'],
  ['Email and password combination does not match', 'denied'],
  ['Verification code', 'verify'],
  ['Too many requests', 'limit'],
  ['Unable to sign in? Invalid credentials', 'denied'],
  ['Unable to sign in.\nUnable to sign in', 'failed', 'Unable to sign in'],
  ['Access denied', 'blocked']
];
for(const [innerText, expected, helper] of cases){
  const window={};window.top=window;
  const document={ body:{innerText}, querySelector:()=>null, querySelectorAll:selector=>
    helper && selector.includes('[role="link"]') ?
      [{innerText:helper, getClientRects:()=>[{}], closest:()=>null}] : [] };
  assert.equal(probe.runInNewContext({window,location:new URL('https://www.ieee.org/'),document}),expected,innerText);
}
console.log('PASS',cases.length,'login message cases');
// A browser advisory alongside the dashboard is not an authorization failure.
const heading={innerText:'My Submissions',getClientRects:()=>[{}]};
for(const [path,notice,list,expected] of [
  ['/submission/dashboard','Your browser is not supported',true,'read'],
  ['/submission/dashboard','Your browser is not supported',false,'wait'],
  ['/submission/dashboard','Access denied. Your browser is not supported',true,'blocked'],
  ['/submission/dashboard','Your browser is not supported. Verification code',true,'verify'],
  ['/submission/dashboard','Your browser is not supported. Too many requests',true,'limit'],
  ['/login','Your browser is not supported',true,'blocked']
]){
  const window={};window.top=window;
  const document={body:{innerText:notice},querySelector:()=>null,querySelectorAll:s=>list && s.startsWith('h1,')?[heading]:[]};
  assert.equal(probe.runInNewContext({window,location:new URL('https://ieee.submission.researchexchange.com'+path),document}),expected,notice)
}
console.log('PASS IEEE browser advisory, missing list, denial, verification, rate limit and login path');
