const fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict');
const dir=__dirname+'/../ios/Safari/Resources/';
const script=file=>fs.readFileSync(dir+file+'.js','utf8');
const manifest=require(dir+'manifest.json');
assert(!manifest.permissions.includes('cookies'));
new vm.Script(script('portal'));
(async()=>{
 let onMessage,send,reply={ok:true,count:1};
 const runtime={id:'demo',onMessage:{addListener:fn=>onMessage=fn},sendNativeMessage:async(id,data)=>{send=data;return reply}};
 vm.runInNewContext(script('background'),{browser:{runtime},URL});
 const background=onMessage;
 const sender={tab:{},id:'demo',frameId:0,url:'https://openreview.net/'};
 const row={source:'OpenReview',title:'Synthetic paper',authors:['Example'],password:'bad',token:'bad',overview:'bad'};
 const request={type:'import',source:row.source,rows:[row]};
 for(const mod of [{frameId:3},{id:'foreign'},{url:'http://openreview.net/'},{url:'https://openreview.net.invalid/'},{url:'https://ieee.submission.researchexchange.com/submission/dashboard'}]){
   assert.equal((await background(request,{...sender,...mod})).ok,false);
 }
 assert.equal((await background({...request,rows:[{...row,title:'  '}]},sender)).reason,'invalid');
 assert.equal(send,undefined);
 assert.doesNotMatch(JSON.stringify(manifest),/authorhub/);
 const journal={type:'import',source:'Elsevier',rows:[{source:'Elsevier',title:'Demo',number:'T-7',status:'With Editor'}]};
 for(const url of ['https://track.authorhub.elsevier.com/?uuid=retired','https://webapps.elsevier.cn/st-wechat/manuscript-query']){
   assert.equal((await background(journal,{...sender,url})).ok,false);
 }
 assert.ok((await background(journal,{...sender,url:'https://webapps.elsevier.cn/st-wechat/manuscript-status?id=private'})).ok);
 assert.doesNotMatch(send.payload,/private/);
 const storage={};let reads=0,mode='ready';
 const context={window:{},location:new URL(sender.url),document:{hidden:false},crypto,URL,
   portalReady:()=>mode,readPortal:()=>{reads++;return JSON.stringify(request)},
   browser:{runtime:{...runtime,sendMessage:x=>background(x,sender)},storage:{local:{get:async key=>storage,set:async val=>Object.assign(storage,val)}}}};
 context.top=context.window;vm.runInNewContext(script('capture'),context);
 const tick=()=>new Promise(r=>setImmediate(r));
 await tick();assert.equal(reads,0);
 await onMessage({type:'read'});await tick();
 assert.equal(reads,1);assert.match((await onMessage({type:'status'})).message,/1 篇/);
 assert.doesNotMatch(send.payload,/bad/);
 mode='limit';await onMessage({type:'read'});await tick();mode='ready';
 await onMessage({type:'read'});await tick();assert.equal(reads,1);
 assert.match((await onMessage({type:'status'})).message,/限流/);
 delete storage['limit.OpenReview'];
 for(const [answer,pattern] of [[{ok:false,reason:'full'},/已满/],[{ok:false,reason:'storage'},/未保存/],
        [{ok:false,reason:'invalid'},/不完整/],[{ok:true,count:0},/没有稿件/]]){
   reply=answer;
   await onMessage({type:'read'});await tick();
   const status=await onMessage({type:'status'});
   assert.match(status.message,pattern);assert(!status.active);
 }
 console.log('PASS Safari queue full, storage failure, blank titles and empty list feedback');
 console.log('PASS Safari simulated runtime: origin, top frame, default off, import, metadata allowlist, cooldown');
})();
