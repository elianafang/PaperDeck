// Test static page language routing without a browser profile or network access.
const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict');
const code = fs.readFileSync(require('node:path').resolve(__dirname,'../../site/language.js'),'utf8');
const prefs = new Map();
const localStorage = {getItem:k=>prefs.get(k), setItem:(k,v)=>prefs.set(k,v)};
function run(path, languages, chosen, deny=false) {
  let result = null;
  const menu = {addEventListener(type,fn){if (chosen && type==='change') {this.value=chosen;fn();}}};
  const context = {URL, navigator:{languages}, localStorage:deny ? null : localStorage,
    document:{getElementById:()=>menu,body:{dataset:{os:'android'}}},
    location:{href:'https://paperdeck-mac.vercel.app'+path,assign:url=>result=url,replace:url=>result=url},
    addEventListener:(event,fn)=>{if(event==='DOMContentLoaded')fn();}};
  vm.runInNewContext(code,context);
  return result ? result.slice(context.location.href.indexOf('/',8)) : menu.value;
}
for (const tag of ['ko-KR','en-GB','ru-RU','fr-CA','de-DE','hi-IN','ja-JP'])
  assert.equal(run('/',[tag]),'/'+tag.slice(0,2)+'/');
assert.equal(run('/',['zh-CN']),'zh');
assert.equal(run('/',['es-MX']),'/en/');
assert.equal(run('/?platform=ios#install',['es-MX','fr-FR']),'/fr/?platform=ios#install');
assert.equal(run('/de/',['zh-CN']),'de');
assert.equal(run('/en/#install',['en-US'],'ko'),'/ko/?platform=android#install');
assert.equal(run('/',['en-US']),'/ko/');
assert.equal(run('/?lang=hi#questions',['en-US']),'/hi/#questions');
assert.equal(run('/',['ja-JP'],null,true),'/ja/');
assert.equal(run('/fr/',['en-US'],'zh',true),'/zh/?platform=android');
console.log('PASS language selection, fallback, persistence, privacy mode and deep links');
