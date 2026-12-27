'use strict';
function phoneTextSize(report=()=>{}){
 const fontKey='paperdeck.fontPercent';
 let fontPercent=100;
 try{
   const saved=Number(localStorage.getItem(fontKey));
   if(saved>=80&&saved<=150&&saved%5===0)fontPercent=saved;
 }catch{}
 function applySize(){
   const root=document.documentElement;
   root.style.setProperty('--text-scale',fontPercent/100);
   root.classList.toggle('large-text',fontPercent>110);
   root.classList.toggle('largest-text',fontPercent>130);
 }
 applySize();
 function textSizeControl(){
   const panel=E('div','','text-size-control');
   const heading=E('div','','text-size-heading');
   const title=E('label','调整字体大小');title.htmlFor='font-size';
   const value=E('output');value.htmlFor.add('font-size');
   const reset=button('恢复默认',()=>setSize(100,true),'subtle');
   reset.id='font-reset';
   heading.append(title,value,reset);
   const slider=E('input');slider.id='font-size';slider.type='range';
   slider.min='80';slider.max='150';slider.step='5';
   const smaller=button('A',()=>setSize(fontPercent-5,true),'smaller');
   const larger=button('A',()=>setSize(fontPercent+5,true),'larger');
   smaller.setAttribute('aria-label','缩小字号');
   larger.setAttribute('aria-label','放大字号');
   const row=E('div','','text-size-row');row.append(smaller,slider,larger);
   const help=E('small','立即生效，自动保存');
   panel.append(heading,row,help);
   function display(){
     slider.value=String(fontPercent);
     value.value=fontPercent+'%';
     slider.setAttribute('aria-valuetext',value.value);
     smaller.disabled=fontPercent<=80;larger.disabled=fontPercent>=150;
     reset.disabled=fontPercent===100;
   }
   function setSize(percent,commit){
     fontPercent=Math.min(150,Math.max(80,percent));
     applySize();display();
     try{localStorage.setItem(fontKey,String(fontPercent))}
     catch{help.textContent='当前字号仅本次有效，无法保存到本机'}
     if(commit)report();
   }
   slider.oninput=()=>setSize(slider.valueAsNumber,false);
   slider.onchange=()=>report();
   display();
   return panel;
 }
 return {control:textSizeControl,get percent(){return fontPercent}};
}

// Keep the original controls in flow. The small header takes over only after
// the list reaches it, so switching headers never shifts the paper being read.
function pinDashboard(refresh){
 const list=$('list'),search=$('search');
 const bar=E('aside','','scroll-summary');
 bar.setAttribute('aria-label','投稿缩略总览');
 const top=button('',()=>window.scrollTo(0,0),'summary-top');
 top.setAttribute('aria-label','返回顶部，展开完整总览');
 top.append(document.querySelector('.brand img').cloneNode());
 const sync=button('↻',()=>refresh.click(),'summary-sync');
 const find=button('',()=>{
   window.scrollTo(0,0);
   search.focus({preventScroll:true});
 },'summary-find');
 find.setAttribute('aria-label','返回顶部搜索投稿');
 find.append(document.querySelector('.search svg').cloneNode(true));
 const stats=E('div','','summary-stats'),roles=E('div','','summary-roles');
 bar.append(top,stats,sync,roles,find);
 document.body.prepend(bar);

 function follow(group,i){
   $(group).children[i]?.click();
   // A shorter result set can clamp the scroll position automatically.
   window.scrollTo(0,Math.max(0,scrollY+list.getBoundingClientRect().top-bar.offsetHeight));
   updatePosition();
 }
 const counters=['总计','待定','录用','历史'].map((label,i)=>{
   const b=button('',()=>follow('counts',i));
   b.append(label,E('b'));stats.append(b);
   return b;
 });
 const filters=['一作','二作','通讯','尾作'].map((label,i)=>{
   const b=button('',()=>follow('roles',i));
   b.append(roleDot(Deck.roles[i]),label,E('b'));roles.append(b);
   return b;
 });
 function updatePosition(){
   const active=records.length>0 && scrollY>0 && list.getBoundingClientRect().top<=bar.offsetHeight+1;
   bar.classList.toggle('is-pinned',active);
 }
 function update(){
   for(const [buttons,group] of [[counters,'counts'],[filters,'roles']]){
     buttons.forEach((b,i)=>{
       const full=$(group).children[i];
       const value=full.querySelector('b')?.textContent||full.textContent.split(' ').at(-1);
       b.lastElementChild.textContent=value;
       b.setAttribute('aria-pressed',full.getAttribute('aria-pressed'));
       b.setAttribute('aria-label',(group==='counts'?full.lastChild.textContent:Deck.roles[i])+' '+value+' 篇');
     });
   }
   sync.disabled=refresh.disabled;
   sync.setAttribute('aria-label',refresh.disabled?'刷新中':'刷新投稿');
   find.classList.toggle('has-query',!!search.value);
   updatePosition();
 }
 const changed=new MutationObserver(update);
 for(const el of [$('counts'),$('roles'),refresh,$('notice')])changed.observe(el,{childList:true,attributes:true});
 new ResizeObserver(()=>{
   document.documentElement.style.setProperty('--summary-height',bar.offsetHeight+'px');
   updatePosition();
 }).observe(bar);
 window.addEventListener('scroll',updatePosition,{passive:true});
 window.addEventListener('resize',updatePosition);
 window.addEventListener('pageshow',update);
 update();
}
