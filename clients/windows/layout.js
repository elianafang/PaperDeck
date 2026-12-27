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
       const link=button('↗',()=>connect(provider),'portal');
       link.title=provider===2?'查询 Elsevier 投稿':'打开 '+source+' 官网';
       link.setAttribute('aria-label',link.title);
       group.append(link);
       row.classList.add('with-link');
     }
     if(compact){
       const labels=new Map();
       for(const p of visible){
         const label=Deck.journalLabel(p).replace(/^IEEE /,'').replace(/^ACM WWW (\d{4}).*/, 'WWW $1').replace(/ Conference$/,'');
         labels.set(label,(labels.get(label)||0)+1);
       }
       const line=E('div','','breakdown');
       for(const [label,n] of labels){
         const tag=E('span',label);
         tag.append(E('b','×'+n));
         line.append(tag);
       }
       if(labels.size)row.append(line);
     }else if(open && source==='OpenReview' && filter!==3){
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
 }
 window.desktopUI={section,paper,summary};
 render();
})();
