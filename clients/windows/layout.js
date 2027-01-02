// Keep sorting, duplicate suppression and editing in the shared dashboard.
// Only the presentation of each group and paper changes for a desktop window.
(()=>{
 const band=E('div','','desktop-band'),head=document.querySelector('header');
 head.before(band);
 const search=$('search').parentElement;
 band.append(head,$('counts'),$('roles'),search);
 head.prepend($('compact'));
 head.insertBefore($('expand'),$('refresh-now'));
 head.append($('refresh-now'));
 $('add').setAttribute('aria-label','添加投稿');
 $('add').title='添加投稿';
 $('refresh-now').title='刷新投稿';
 function section(group,row,rows,source,open){
   const visible=filter===3?rows:rows.filter(p=>p.active);
   if(source){
     const provider=Deck.sources.indexOf(source);
     if(provider>=0&&provider<urls.length){
       const link=button('↗',()=>window.openAccountPortal(profileFilters.get(source)||source),'portal');
       link.title=provider===2?'查询 Elsevier 投稿':'打开 '+source+' 官网';
       link.setAttribute('aria-label',link.title);
       group.append(link);
       row.classList.add('with-link');
     }
     if(compact){
       const labels=new Map();
       for(const p of visible){
         const label=Deck.journalLabel(p).replace(/^IEEE (?:· )?/,'').replace(/^ACM WWW (\d{4}).*/, 'WWW $1').replace(/ Conference$/,'');
         labels.set(label,(labels.get(label)||0)+1);
       }
       const line=E('div','','breakdown');
       for(const [label,n] of labels){
         const tag=E('span');tag.append(E('em',label));
         tag.append(E('b','×'+n));
         line.append(tag);
       }
       if(labels.size)row.append(line);
       if(inWidget)compactRow(row,visible,source,line,labels);
     }else if(open && ['OpenReview','CMT'].includes(source) && filter!==3){
       const columns=E('div','','venue-columns');
       for(const text of ['会议','稿件','待定','录用'])columns.append(E('span',text));
       group.append(columns);
     }
   }else if(filter!==3){
     row.lastChild.remove();
     for(const [n,label] of [[visible.length,'稿件'],[visible.filter(p=>p.status==='pending').length,'待定'],[visible.filter(p=>p.status==='accepted').length,'录用']]){
       const count=E('span',n,'venue-count');
       count.setAttribute('aria-label',label+' '+n);
       row.append(count);
     }
   }
   if(!source && rows.some(p=>p.assessment || /^OA\s/.test(p.score)||/^(ACL )?ARR\b/i.test(p.venue)))group.classList.add('with-oa');
 }
 function paper(group,b,p,journal){
   b.addEventListener('contextmenu',event=>{
     event.preventDefault();
     if(!modal.open)window.submissionRemoval.prompt(p);
   });
   b.setAttribute('aria-haspopup','dialog');
   if(journal){b.classList.add('journal');return;}
   const oa=group.classList.contains('with-oa');
   if(!b.previousElementSibling.classList.contains('paper')){
     const cols=E('div','','paper-columns');
     for(const text of ['编号','论文标题','Average Rating',...(oa?['Overall Assessment']:[]),'状态'])cols.append(E('span',text));
     group.insertBefore(cols,b);
   }
   const ref=b.querySelector('.paper-ref');
   ref.title=ref.textContent;
   ref.replaceChildren(E('span',ref.title,'id-date'),E('span',p.number||'—','id-only'));
   for(const kind of oa?['rating','assessment']:['rating']){
     if(!b.querySelector('.'+kind))b.append(E('span','—','blank '+kind));
   }
 }
 function summary(mini){
   document.body.classList.toggle('mini',mini);
   if(mini)window.scrollTo(0,0);
   const btn=$('compact');
   btn.title=mini?'展开投稿详情':'缩为总览';
   btn.setAttribute('aria-label',btn.title);
   // Vector diagonals point inwards for collapse and outwards for restore.
   const icon=document.createElementNS('http://www.w3.org/2000/svg','svg');
   const lines=document.createElementNS(icon.namespaceURI,'path');
   icon.setAttribute('viewBox','0 0 24 24');
   lines.setAttribute('d',mini?'M4 10V4H10 M4 4L10 10 M20 14V20H14 M20 20L14 14':'M10 4V10H4 M4 4L10 10 M14 20V14H20 M20 20L14 14');
   lines.setAttribute('stroke','currentColor');lines.setAttribute('fill','none');
   lines.setAttribute('stroke-width','2');lines.setAttribute('stroke-linecap','round');
   icon.append(lines);btn.replaceChildren(icon);
   compactSummary(mini);
 }

 // The WebView stays mounted in both modes. The native host only receives
 // dimensions, user actions and view options; never send it rendered text.
 $('search').placeholder='搜索标题、刊物或稿号';
 const host=platform==='linux'?window.linuxHost:window.chrome?.webview;
 const send=(action,data={})=>host?.postMessage(JSON.stringify({cmd:'widget',action,...data}));
 let connected=false,inWidget=false,opacity=75,lastSize='',frame=0,pulses=[];
 const title=(b,label)=>{b.title=label;b.setAttribute('aria-label',label);return b};
 const totals=E('div','','widget-totals'), meter=E('div','','widget-meter');
 meter.append(E('i'));
 const moreSites=title(button('',()=>{$('compact').click()},'widget-sites'),'展开查看所有平台');
 const hide=title(button('−',()=>send('hide'),'widget-hide'),'隐藏到系统托盘');
 const grip=E('div','','widget-grip');
 grip.title='拖动调整大小，双击恢复自动大小';
 grip.ondblclick=()=>send('auto');
 head.querySelector('.brand').after(totals,moreSites);
 head.append(hide);
 head.after(meter);
 document.body.append(grip);
 const restore=()=>$('compact').click();
 function compactSummary(mini){
   if(inWidget && mini && !records.length){
     compact=false;queueMicrotask(render);return;
   }
   if(inWidget && !mini){
     const total=$('counts').children[0],pending=$('counts').children[1];
     total.lastChild.textContent=' 篇';
     total.prepend('共');
     total.title='在投与录用';
     pending.lastChild.textContent='在投';
   }
   if(inWidget && mini){
     const counts=Array.from($('counts').querySelectorAll('b'),b=>Number(b.textContent));
     const all=title(button('共 '+counts[0]+' 篇',restore),'展开投稿详情，保留筛选');
     const pending=button('在投 '+counts[1],()=>$('counts').children[1].click());
     const accepted=button('录用 '+counts[2],()=>$('counts').children[2].click());
     totals.replaceChildren(all,pending,accepted);
     totals.children[filter]?.setAttribute('aria-pressed','true');
     if(filter===3){
       all.textContent='历史 '+counts[3];all.setAttribute('aria-pressed','true');
       all.title='展开历史投稿';
     }
     meter.firstChild.style.width=(counts[0]?100*counts[1]/counts[0]:0)+'%';
     meter.classList.toggle('empty',!counts[0]);
     const roles=['一作','二作','通讯','尾作','通讯或尾作'];
     $('roles').querySelectorAll('button:not(.reset-role)').forEach((b,i)=>{
       b.setAttribute('aria-label',b.textContent);
       b.lastChild.textContent=roles[i]+' '+b.textContent.split(' ').pop();
     });
     const sections=$('list').querySelectorAll('.source-section');
     sections.forEach((s,i)=>s.classList.toggle('widget-extra',i>=2));
     moreSites.dataset.extra=String(Math.max(0,sections.length-2));
     search.classList.toggle('has-query',!!$('search').value);
     $('profile-filters')?.classList.toggle('filtered',[...profileFilters.values()].some(Boolean));
     paintHealth();
   }
   measure();
 }
 function compactRow(row,visible,source,line,labels){
   const isConf=['OpenReview','CMT'].includes(source);
   const name=source==='OpenReview'?'会议':source;
   const b=row.querySelector('b');
   b.textContent=name+' '+visible.length;
   const rated=visible.filter(p=>p.rating||p.score||p.assessment).length;
   const reviewing=visible.filter(p=>/under review|in review|审稿中/i.test(p.detail||'')).length;
   const hint=isConf?('有评分 '+rated):reviewing?('审稿中 '+reviewing):'';
   if(hint)b.append(E('span',hint,'widget-hint'));
   const status=row.querySelector('small');
   status.className='widget-health';
   status.replaceChildren(E('i'),E('span'),E('time'));
   row.onclick=()=>{
     compact=false;
     folded=new Set(Deck.sources.filter(site=>site!==source));
     render();
   };
   row.title=source+' · '+Array.from(labels,([k,n])=>k+' ×'+n).join(' · ');
   if(labels.size>2){
     const first=Array.from(labels.values()).slice(0,2);
     while(line.children.length>2)line.lastChild.remove();
     line.append(E('span','另 '+(visible.length-first[0]-first[1])+' 篇','widget-rest'));
   }
 }
 const time=stamp=>new Date(stamp).toTimeString().slice(0,8);
 function paintHealth(){
   if(!inWidget||!compact)return;
   const flagged=new Set(pulses.filter(x=>x.warning).map(x=>x.source));
   for(const group of $('list').querySelectorAll('.source-section:not(.widget-extra)')){
     const box=group.querySelector('.widget-health');
     if(!box)continue;
     const source=group.dataset.source;
     flagged.delete(source);
     const items=pulses.filter(x=>x.source===source);
     const busy=items.some(x=>x.busy),warn=items.some(x=>x.warning);
     const stamp=Math.max(0,...items.map(x=>x.updated));
     const status=busy?'刷新中':warn?'需检查':stamp?'正常':'本机';
     box.dataset.status=busy?'busy':warn?'warn':stamp?'ok':'offline';
     box.children[1].textContent=status;
     box.children[2].textContent=stamp?time(stamp):'';
   }
   const extra=Number(moreSites.dataset.extra)||0;
   moreSites.hidden=!extra&&!flagged.size;
   moreSites.textContent=flagged.size?'!':'+'+extra;
   title(moreSites,flagged.size?'有平台刷新异常，展开查看':'另有 '+extra+' 个平台，展开查看');
   moreSites.classList.toggle('warn',!!flagged.size);
 }
 function measure(){
   if(!connected||frame)return;
   frame=requestAnimationFrame(()=>{
     frame=0;
     const scale=Math.round(parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--text-scale')||1)*100);
     const report={height:String(Math.ceil(document.body.getBoundingClientRect().height)+1),
       scale:String(scale),compact:compact?'1':'0',dialog:document.querySelector('dialog[open]')?'1':'0'};
     const key=JSON.stringify(report);
     if(lastSize!==key){lastSize=key;send('layout',report)}
   });
 }
 function updateOptions(){
   const mode=$('desktop-mode'), strength=$('desktop-opacity');
   if(!mode)return;
   mode.checked=inWidget;
   strength.closest('label').hidden=!inWidget;
   strength.value=String(opacity);
 }
 $('more').addEventListener('click',()=>{
   if(!connected||!$('settings'))return;
   const group=E('div','','widget-settings'),opt=E('label','桌面小组件','switch');
   const check=E('input');check.type='checkbox';check.id='desktop-mode';
   check.onchange=()=>send(check.checked?'desktop':'window');
   opt.append(check);
   const strength=E('label','缩略不透明度'),select=E('select');
   select.id='desktop-opacity';
   for(const n of [60,75,90,100])select.add(new Option(n+'%',n));
   select.onchange=()=>send('opacity',{value:select.value});
   strength.append(select);
   group.append(opt,strength);
   $('view').prepend(group);updateOptions();
 });
 function desktopEvent({data:m}){
   if(m?.kind!=='widget')return;
   if(m.action==='state'){
     const first=!connected,changed=inWidget!==m.desktop;
     connected=true;inWidget=m.desktop;opacity=m.opacity;
     if(first)compact=m.compact && records.length>0;
     document.body.classList.toggle('widget',inWidget);
     if(first||changed){lastSize='';render()}
     updateOptions();measure();
   }else if(m.action==='refresh')$('refresh-now').click();
   else if(!modal.open && m.action==='settings')$('more').click();
   else if(!modal.open && m.action==='toggle' && records.length)$('compact').click();
 }
 function startPointer(e){
   if(!inWidget||e.button!==0||e.target.closest('button,input,select,a,dialog,textarea'))return;
   e.preventDefault();
   send(e.currentTarget===grip?'resize':'move');
 }
 head.addEventListener('pointerdown',startPointer);
 head.querySelector('.brand').addEventListener('dblclick',()=>{
   if(inWidget && records.length && !modal.open)restore();
 });
 meter.addEventListener('pointerdown',startPointer);
 grip.addEventListener('pointerdown',startPointer);
 for(const [event,action] of [['pointerenter','hover'],['pointerleave','leave']])
   document.documentElement.addEventListener(event,()=>{if(inWidget)send(action)});
 const observer=new ResizeObserver(measure);
 observer.observe(document.body);
 new MutationObserver(measure).observe(document.body,{subtree:true,attributes:true,attributeFilter:['open']});
 new MutationObserver(measure).observe(document.documentElement,{attributes:true,attributeFilter:['style']});
 window.desktopUI={section,paper,summary,health:items=>{pulses=items;paintHealth()}};
 render();
 if(host?.addEventListener){host.addEventListener('message',desktopEvent);send('ready')}
})();
