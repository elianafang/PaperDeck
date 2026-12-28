// Only local fixture objects. Never connect or call the keychain.
const fs = require('node:fs'), assert=require('node:assert/strict');
const src=fs.readFileSync(process.argv[2]||'source/PortalLogin.swift','utf8');
const classifier=src.split('static let classify = #"""')[1].split('"""#')[0];
const classify=new Function('document','location',classifier);
function state(innerText) {
    return classify({body:{innerText},querySelectorAll:()=>[],querySelector:()=>null},{origin:'https://example.invalid'});
}
for(const text of ['Rate limit exceeded','Too many attempts. Invalid username','Too many login requests','访问次数过多','try again later']) assert.equal(state(text),'limit');
assert.equal(state("The email address and password combination does not match our records"),'denied');
assert.equal(state("Invalid username"),'denied');
assert.equal(state("Verification code"),'verify');
assert.equal(state(""),'blank');
const AsyncFunction = (async()=>{}).constructor;
const formCheck=src.split('static let validate = #"""')[1].split('"""# + "\\n" + classify + "\\n" + #"""');
const validation=formCheck[0]+classifier+formCheck[1].split('"""#')[0];
const fill=src.split('static let fill = #"""')[1].split('"""#')[0];
const attempt=new AsyncFunction("provider","location","window","document","account","password","HTMLInputElement","Event",validation+fill);
async function simulate(provider,override,expected) {
    const or=provider==='OpenReview', cmt=provider==='CMT';
    const location={origin:cmt?'https://cmt3.research.microsoft.com':or?'https://openreview.net':'https://services10.ieee.org',pathname:cmt?'/User/Login':or?'/login':'/idp/SSO.saml2',...override};
    const win={};win.top=win;
    const form=or?null:{method:'post',action:override.action||location.origin+'/login'};
    if(cmt) Object.assign(form,{id:'loginForm',getAttribute:k=>k==='action'?override.action:null});
    let clicks=0;
    const button={type:or?'button':'submit',form,isConnected:true,innerText:cmt?'Log In':or?'Login to OpenReview':'Sign In',disabled:or,
                  getClientRects:()=>[1],hasAttribute:()=>false,click:()=>clicks++};
    if(override.image) Object.assign(button,{type:'image',innerText:'',alt:'Sign in'});
    class Field {
        constructor(type){this.type=type;this.form=form;this.isConnected=true;this.value=''}
        set value(v){this._v=v}
        get value(){return this._v}
        getClientRects(){return [1]}
        dispatchEvent(){if(this.type==='password')button.disabled=false}
    }
    const user=new Field('text'),pass=new Field('password');
    if(override.edited)user.value='unfinished';
    const doc={body:{innerText:override.msg||''},querySelectorAll:s=>s.startsWith('button')?[button]:[],
               querySelector:s=>s.includes('username')||s.includes('email')?user:s.includes('pass')?pass:null};
    if(form)form.querySelectorAll=s=>s==='input[type=password]'?[pass]:doc.querySelectorAll(s);
    await attempt(provider,location,win,doc,"fixture","sample",Field,class{});
    assert.equal(clicks,expected);
    if(!expected)assert.equal(pass.value,'');
}
(async()=>{
    for(const platform of ['OpenReview','IEEE','CMT']) {
        await simulate(platform,{},1);
        await simulate(platform,{origin:'https://example.invalid'},0);
        await simulate(platform,{msg:'Too many attempts'},0);
        await simulate(platform,{msg:'Two-factor authentication'},0);
    }
    await simulate('CMT',{pathname:'/User/ResetPassword'},0);
    await simulate('CMT',{action:'https://example.invalid/'},0);
    await simulate('CMT',{edited:true},0);
    await simulate('IEEE',{image:true},1);
    await simulate('IEEE',{edited:true},0);
    await simulate('IEEE',{msg:'Incorrect password'},0);
    await simulate('IEEE',{msg:'Enter CAPTCHA'},0);
    await simulate('IEEE',{pathname:'/elsewhere'},0);
    await simulate('IEEE',{action:'https://example.invalid/'},0);
    console.log('Offline form, challenge and rate limit checks passed');
})().catch(error=>{console.error(error);process.exitCode=1})
