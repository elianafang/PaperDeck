'use strict';
// Desktop and Android store exclusions in the same local snapshot as the papers. Do not
// keep a second copy of titles (some provisional portal IDs contain one).
window.submissionRemoval=(()=>{
  // Synchronous, non-security fingerprints for local identity comparisons.
  function token(id){
    let a=0x811c9dc5,b=0x9e3779b9;
    for(let i=0;i<id.length;i++){
      a=Math.imul(a^id.charCodeAt(i),0x01000193);
      b=Math.imul(b^id.charCodeAt(i),0x85ebca6b);
    }
    return (a>>>0).toString(36)+'-'+(b>>>0).toString(36);
  }
  function keys(p){
    const ids=[token(p.id)];
    if(!p.id.startsWith(p.source+'|'))return ids; // Manually entered or legacy backup.
    if(p.source==='IEEE'){
      const board=p.ieeeBoard || p.id.match(/\|pending:([A-Za-z0-9_-]+)$/)?.[1];
      if(board)ids.push(token('board:'+board));
      // The two IEEE portals may spell the same journal differently.
      if(p.number && p.number!=='待分配稿号' && p.id.endsWith('|'+p.number)){
        const journal=Deck.norm(Deck.journalLabel(p).replace(/^IEEE (?:· )?/,''));
        ids.push(token('ieee:'+journal+'|'+p.number.toUpperCase()));
      }
    }else if(p.source==='Elsevier' && p.number){
      ids.push(token('elsevier:'+p.number+'|'+Deck.norm(p.title)));
    }
    return ids;
  }
  function blockAll(papers){
    const removed=new Set(removalTokens);
    const ids=new Set();
    for(const p of papers){
      ids.add(p.id);
      for(const key of keys(p))removed.add(key);
    }
    // A provisional ID may have become final while the prompt was open.
    for(const [old,id] of draftIDs)if(ids.has(id)){
      removed.add(token(old));
      removed.add(token('assigned:'+old));
    }
    return removed;
  }
  function filter(rows,online){
    if(!Array.isArray(rows)||online && rows.length>5000)throw Error('投稿列表无效或超过上限。');
    const removed=new Set(removalTokens);
    const known=new Set(records.map(p=>p.id));
    const candidates=new Map(),skip=new Set();
    const papers=rows.map(online?Deck.fromSite:Deck.clean);
    for(const [i,p] of papers.entries()){
      // Never suppress a different record already on the dashboard via an alias.
      if(known.has(p.id))continue;
      const ids=keys(p);
      if(ids.some(k=>removed.has(k))){
        skip.add(i);
        for(const k of ids)removed.add(k);
      }else if(online && ['Springer Nature','Taylor & Francis','Wiley','Frontiers'].includes(p.source) && p.number!=='待分配稿号'){
        const provisional=[p.source,p.venue,'pending:'+p.title].join('|');
        if(!removed.has(token(provisional))||removed.has(token('assigned:'+provisional)))continue;
        if(!candidates.has(provisional))candidates.set(provisional,new Map());
        const group=candidates.get(provisional);
        if(!group.has(p.id))group.set(p.id,[]);
        group.get(p.id).push(i);
      }
    }
    // Bind a deleted provisional card only to an unambiguous new ID. Later
    // submissions of the same title with another number remain independent.
    for(const [provisional,group] of candidates){
      if(group.size!==1)continue;
      removed.add(token('assigned:'+provisional));
      for(const i of group.values().next().value){
        skip.add(i);
        removed.add(token(papers[i].id));
      }
    }
    return {rows:rows.filter((_,i)=>!skip.has(i)),removed};
  }
  // Escape cancels the removal without discarding an editor's unsaved changes.
  modal.addEventListener('cancel',event=>{
    const cancel=modal.querySelector('.removal-panel > .subtle');
    if(cancel){event.preventDefault();cancel.click();}
  });
  function prompt(p){
    const form=modal.open?$('form'):null,previousTitle=$('modal-title').textContent;
    if(form)form.hidden=true;
    else show('删除投稿');
    const panel=E('section','','removal-panel');
    const title=E('strong',p.title);
    const venue=p.source==='IEEE'?Deck.journalLabel(p):[...new Set([p.source,p.venue])].join(' · ');
    const reference=E('small',[venue,p.number].filter(Boolean).join(' · '));
    const copy=E('p');
    const cancel=button('取消',()=>{
      if(!form){modal.close();return;}
      panel.remove();
      form.hidden=false;
      $('modal-title').textContent=previousTitle;
      $('error').textContent='';
      $('remove').focus();
    },'subtle');
    const temporary=button('临时删除',attempt(()=>removeSubmission(p.id)));
    const permanent=button('永久删除，不再添加…',()=>draw(true),'danger');
    const confirm=button('确认永久删除',attempt(()=>removeSubmission(p.id,true)),'danger');
    const manual=p.id.startsWith('manual-');
    function draw(final){
      $('modal-title').textContent=final?'永久删除这条稿件？':'删除投稿';
      $('error').textContent='';
      const scope=p.profiles?.length>1?'本机多个账号共用这条记录。':'';
      const hint=manual?'临时删除后可从备份恢复。':'临时删除后，下次从官网读到时会重新加入。';
      copy.textContent=scope+(final?'本机刷新和导入备份都会跳过这条记录，无法撤销。':hint)+'不会删除官网稿件。';
      panel.replaceChildren(title,reference,copy,...(final?[confirm]:[temporary,permanent]),cancel);
      modal.scrollTop=0;
      cancel.focus({preventScroll:true});
    }
    $('view').append(panel);
    draw(false);
  }
  function cleanup(scope){
    const allowed=scope?new Set(scope):null;
    const rows=Deck.describe(records,author).filter(p=>!p.active && (!allowed||allowed.has(p.id)));
    const picked=new Set(rows.map(p=>p.id));
    const view=$('view'), heading=$('modal-title');
    const settings=modal.open?{title:heading.textContent,nodes:[...view.childNodes],offset:modal.scrollTop}:null;
    if(!settings)show('清理无效稿件');
    const cancel=button('取消',()=>{
      if(!settings){modal.close();return}
      heading.textContent=settings.title;
      view.replaceChildren(...settings.nodes);
      $('error').textContent='';
      modal.scrollTop=settings.offset;
      $('cleanup')?.focus({preventScroll:true});
    },'subtle');
    const panel=E('section','','removal-panel cleanup-panel');
    const total=E('strong');total.setAttribute('aria-live','polite');
    const list=E('div','','cleanup-list');
    const all=button('全不选',()=>{
      const select=picked.size!==rows.length;
      for(const input of list.querySelectorAll('input')){
        input.checked=select;
        if(select)picked.add(input.value);else picked.delete(input.value);
      }
      update();
    },'subtle');
    const toolbar=E('div','','cleanup-heading');toolbar.append(total,all);
    for(const p of rows){
      const input=E('input');input.type='checkbox';input.value=p.id;input.checked=true;
      input.onchange=()=>{if(input.checked)picked.add(p.id);else picked.delete(p.id);update()};
      const row=E('label'), info=E('span');
      const reason=['rejected','withdrawn'].includes(p.status)?Deck.states[p.status]:'旧稿 · '+(p.detail||Deck.states[p.status]);
      const source=[...new Set([p.source,p.venue])].join(' · ');
      info.append(E('b',p.title),E('small',[source,p.number,reason].filter(Boolean).join(' · ')));
      row.append(input,info);
      list.append(row);
    }
    const stamp=p=>JSON.stringify([p.id,p.title,p.source,p.venue,p.number,p.status,p.detail,p.profiles]);
    const apply=permanent=>attempt(()=>{
      // Refresh, editor and other windows may have changed the history while
      // the user was reviewing it. Never delete a new or newly active row.
      const current=new Map(Deck.describe(records,author).filter(p=>!p.active).map(p=>[p.id,p]));
      const selected=rows.filter(p=>picked.has(p.id));
      if(!selected.length || selected.some(p=>!current.has(p.id)||stamp(p)!==stamp(current.get(p.id))))
        throw Error('稿件列表已变化，请重新打开清理窗口核对。');
      removeSubmissions(selected,permanent);
    });
    const temporary=button('临时删除',apply(false));
    const permanent=button('永久删除…',()=>{
      heading.textContent='永久删除这 '+picked.size+' 篇稿件？';
      panel.replaceChildren(E('p','以后刷新或导入备份时，本机将跳过这些稿件。此操作无法撤销，不会更改官网投稿。'),
        button('确认永久删除',apply(true),'danger'),cancel);
      modal.scrollTop=0;cancel.focus({preventScroll:true});
    },'danger');
    function update(){
      total.textContent='已选 '+picked.size+' / '+rows.length+' 篇';
      all.textContent=picked.size===rows.length?'全不选':'全选';
      temporary.disabled=permanent.disabled=!picked.size;
    }
    heading.textContent='清理无效稿件';
    $('error').textContent='';
    if(rows.length){
      const hint=allowed?'当前列表的划线稿件':'本机所有账号的划线稿件';
      panel.append(E('p',hint+'，包括转投前的旧稿。不会更改官网投稿。'),toolbar,list,
        E('p','临时删除后，再次同步或导入时可恢复。永久删除后，本机将跳过这些稿件。'),temporary,permanent);
      update();
    }else panel.append(E('p','暂无可清理的划线历史记录。'));
    panel.append(cancel);
    view.replaceChildren(panel);modal.scrollTop=0;cancel.focus({preventScroll:true});
  }
  return {blockAll,filter,prompt,cleanup};
})();
