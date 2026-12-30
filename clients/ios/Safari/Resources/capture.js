'use strict';
(()=>{
 const source={'whereismypaper.bmj.com':'BMJ','www.frontiersin.org':'Frontiers','openreview.net':'OpenReview','ieee.submission.researchexchange.com':'IEEE','webapps.elsevier.cn':'Elsevier'}[location.hostname];
 if(source==='BMJ' && !/^\/manuscript-details(?:\/[a-z0-9][a-z0-9._-]{1,79})?\/?$/i.test(location.pathname))return;
 if(source==='Elsevier' && location.pathname!=='/st-wechat/manuscript-status')return;
 if(!source || window!==top || location.protocol!=='https:'||location.port||location.username||location.password)return;
 const wait=ms=>new Promise(r=>setTimeout(r,ms));
 let active=false, message='等待导入';
 const until='limit.'+source;
 async function run(){
   if(active)return;
   if(source==='Frontiers' && !/^\/my-frontiers\/(?:my-)?submissions\/?$/.test(location.pathname) &&
      ![...document.querySelectorAll('h1,h2,[aria-selected=true],[aria-current=page],.active')].some(n=>
        n.getClientRects().length && /^my submissions(?:\s*\(\d+\))?$/i.test(n.innerText.trim()))){
     message='请先打开 My Submissions，再导入投稿。';return;
   }
   active=true;
   try{
     if((await browser.storage.local.get(until))[until]>Date.now()){message='官网限流，请稍后重试';return;}
     const job=crypto.randomUUID(),page=new URL(location.href);
     // IEEE updates the URL as its three filters switch to All.
     const dashboard=()=>source==='IEEE' && location.origin===page.origin &&
       !location.username && !location.password && /^\/submission\/dashboard\/?$/.test(location.pathname) &&
       /^\/submission\/dashboard\/?$/.test(page.pathname);
     for(let i=0;i<90;i++){
       if((location.href!==page.href && !dashboard()) || document.hidden){message='请在投稿列表页重新导入';return;}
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
           if(reply?.ok){
             message=reply.count?'已读取 '+reply.count+' 篇，打开 PaperDeck 后合并。':'列表中没有稿件，已保留本机记录。';
           }else if(reply?.reason==='full')message='待导入列表已满，请先打开 PaperDeck 合并，再回来重试。';
           else if(reply?.reason==='invalid')message='投稿数据不完整，请刷新官网列表后重试。';
           else message='未保存投稿，请检查本机存储空间并打开 PaperDeck 后重试。';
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
