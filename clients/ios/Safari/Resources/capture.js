'use strict';
(()=>{
 const source={'openreview.net':'OpenReview','ieee.submission.researchexchange.com':'IEEE','track.authorhub.elsevier.com':'Elsevier'}[location.hostname];
 if(!source || window!==top || location.protocol!=='https:'||location.port||location.username||location.password)return;
 const wait=ms=>new Promise(r=>setTimeout(r,ms));
 let active=false, message='等待导入';
 const until='limit.'+source;
 async function run(){
   if(active)return;
   active=true;
   try{
     if((await browser.storage.local.get(until))[until]>Date.now()){message='官网限流，请稍后重试';return;}
     const job=crypto.randomUUID(),page=location.href;
     for(let i=0;i<90;i++){
       if(location.href!==page || document.hidden){message='请在投稿列表页重新导入';return;}
       const state=portalReady(job);
       if(state==='stop'){message='请在官方投稿页操作';return;}
       if(state==='limit'){await browser.storage.local.set({[until]:Date.now()+300000});message='官网限流，请稍后重试';return;}
       if(state==='ready'){
         message='正在读取投稿…';
         const raw=readPortal(job);
         if(raw){
           const result=JSON.parse(raw);
           if(result.limited)await browser.storage.local.set({[until]:Date.now()+Math.max(300000,(Number(result.retry)||0)*1000)});
           if(result.error){message=result.error;return;}
           const reply=await browser.runtime.sendMessage({type:'import',source,rows:result.rows});
           message=reply?.ok?'已读取 '+reply.count+' 篇，请打开 PaperDeck 查看。':'请打开 PaperDeck 完成导入后重试';
           return;
         }
       }else message='等待登录及投稿列表…';
       await wait(1000);
     }
     message='等待超时，请登录后重新导入';
   }catch{message='无法导入，请检查网站权限和 App 设置';}
   finally{active=false;}
 }
 browser.runtime.onMessage.addListener(async msg=>{
   if(msg.type==='read')void run();
   return {active,message,source};
 });
 browser.storage.local.get('automatic').then(v=>{if(v.automatic===true)void run()});
})();
