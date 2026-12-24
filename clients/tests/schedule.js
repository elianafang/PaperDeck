'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const script=fs.readFileSync(__dirname+'/../auto/automation.js','utf8');
for(const platform of ['android','windows']) for(const opt of [undefined,false,true]){
  let now=1000,tick;
  const requests=[],node=()=>({children:[],setAttribute(){},append(){},after(){},before(){},replaceChildren(){},addEventListener(){}});
  const nodes=new Map();
  const $=key=>{if(!nodes.has(key))nodes.set(key,node());return nodes.get(key);};
  const emit=data=>requests.push(JSON.parse(data).cmd);
  const window={addEventListener(){},PaperDeck:{post:emit},chrome:{webview:{postMessage:emit}}};
  const modal={...node(),open:false};
  const env={window,modal,platform,E:node,button:node,$,notice(){},hasDraft:()=>false,Date:{now:()=>now},
    ResizeObserver:class{observe(){}},document:{body:node(),hidden:false,addEventListener(){}},localStorage:{getItem:()=>JSON.stringify({install:opt}),setItem(){}},
    setInterval:callback=>{tick=callback;}};
  vm.runInNewContext(script,env);
  window.portableEvent({kind:'init',accounts:{}});
  assert.deepEqual(requests,['init','check']);
  window.portableEvent({kind:'update',message:'current'});
  now+=12*3600000-1;tick();assert.equal(requests.length,2);
  now++;env.document.hidden=true;tick();assert.equal(requests.length,2);
  env.document.hidden=false;tick();assert.equal(requests.length,3);
  modal.open=true;window.portableEvent({kind:'update',version:'2.0.0'});tick();assert.equal(requests.length,3);
  modal.open=false;tick();assert.equal(requests.at(-1),opt===false?'check':'install');
}
console.log('PASS 12-hour clock, resume, open editor, default-on, previous opt-out on Android and Windows');
