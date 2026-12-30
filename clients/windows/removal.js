'use strict';
// Windows stores exclusions in the same local snapshot as the papers. Do not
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
  function block(p){
    const removed=new Set([...removalTokens,...keys(p)]);
    // A provisional ID may have become final while the prompt was open.
    for(const [old,id] of draftIDs)if(id===p.id){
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
    const cancel=modal.querySelector('.removal-panel .subtle');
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
  return {block,filter,prompt};
})();
