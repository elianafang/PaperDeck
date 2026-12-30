'use strict';
const get=id=>document.getElementById(id);
browser.storage.local.get('automatic').then(v=>get('auto').checked=v.automatic===true);
get('auto').onchange=()=>browser.storage.local.set({automatic:get('auto').checked});
async function check(type){
 try{
  const [tab]=await browser.tabs.query({active:true,currentWindow:true});
  const r=await browser.tabs.sendMessage(tab.id,{type},{frameId:0});
  get('state').textContent=r.source+' · '+r.message;
  get('read').disabled=r.active;
  if(r.active)setTimeout(()=>check('status'),750);
 }catch{get('state').textContent='请在 Safari 打开 OpenReview、IEEE、Frontiers、BMJ 的投稿列表或 Elsevier 中国稿件详情页，并允许访问该网站。';get('read').disabled=true;}
}
get('read').onclick=()=>check('read');
check('status');
