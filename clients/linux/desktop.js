'use strict';
// The native handler is registered on the local view only.
window.linuxHost=(()=>{
  // The portable desktop regression harness provides the same transport as WebView2.
  const port=window.webkit?.messageHandlers?.paperdeck ?? window.chrome.webview;
  const postMessage=value=>port.postMessage(value);
  const send=msg=>postMessage(JSON.stringify(msg));
  const events=new EventTarget();
  const remembered='paperdeck.pin.v1';
  let pins=[],sender;
  try{pins=JSON.parse(localStorage.getItem(remembered)||'[]').filter(x=>typeof x==='string')}catch{}
  const alerts=()=>localStorage.getItem('linux.alerts')!=='off';
  const normalized=s=>String(s||'').trim().toLowerCase().replace(/\s+/g,' ');
  const seen=new Set();
  function changes(previous,next,assigned,profile,rows){
    const source=profile?.split('~')[0] || rows[0]?.source;
    if(!source||source==='Elsevier')return;
    const old=new Map(previous.filter(p=>p.source===source).map(p=>[assigned.get(p.id)||p.id,p]));
    const baseline=seen.has(profile)||[...old.values()].some(p=>!profile||p.profiles?.includes(profile)||
      (!p.profiles?.length&&source===profile));
    if(profile)seen.add(profile);
    const diff=new Set();
    if(baseline&&alerts())for(const p of next){
      if(p.source!==source)continue;
      const before=old.get(p.id);
      if(!before){
        if(['pending','accepted'].includes(p.status)&&!hidden.delete(p.id))diff.add('new');
        continue;
      }
      if(before.status!==p.status||normalized(before.detail)!==normalized(p.detail))diff.add('status');
      if(['rating','assessment','score'].some(k=>p[k]&&normalized(before[k])!==normalized(p[k])))diff.add('score');
      if(source==='ScholarOne' && before.revision===p.revision &&
        ['reviewsInvited','reviewsAccepted','reviewsCompleted'].some(k=>before[k]!=null&&p[k]!=null&&before[k]!==p[k]))diff.add('reviews');
      if(Number.isInteger(before.reviews)&&Number.isInteger(p.reviews)&&before.reviews!==p.reviews)diff.add('reviews');
    }
    if(diff.size)send({cmd:'notify',name:source,reason:diff.size===1?[...diff][0]:'multiple'});
    if(pins.some(id=>assigned.has(id))){
      pins=pins.map(id=>assigned.get(id)||id);
      localStorage.setItem(remembered,JSON.stringify(pins));snapshot();
    }
  }
  const hidden=new Set();
  function snapshot(){
    const visible=Deck.describe(records,author).filter(p=>p.active);
    const conferences=visible.filter(p=>['CMT','OpenReview'].includes(p.source)).length;
    const timestamps=Object.values(JSON.parse(localStorage.getItem('paperdeck.auto.1')||'{}').last||{}).filter(Number.isFinite);
    const last=timestamps.length?new Date(Math.max(...timestamps)).toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'}):'';
    const lookup=new Map(visible.map(p=>[p.id,p]));
    const selected=pins.length?pins.map(id=>lookup.get(id)).filter(Boolean):visible;
    send({cmd:'snapshot',total:visible.length,conferences,last,accepted:visible.filter(p=>p.status==='accepted').length,
      pinned:pins.length>0,rows:selected.slice(0,5).map(p=>({
        title:p.title,ref:[p.venue,p.number].filter(Boolean).join('  '),
        status:p.detail||Deck.states[p.status],score:[Deck.points(p,p.rating),Deck.points(p,p.assessment,true)].filter(Boolean).join('  ·  '),
        accepted:p.status==='accepted'
      }))});
  }
  function settings(area){
    const line=E('label','投稿进展桌面通知（总开关）','switch'),check=E('input');
    check.type='checkbox';check.checked=alerts();check.id='linux-alerts';
    check.onchange=()=>localStorage.setItem('linux.alerts',check.checked?'on':'off');
    line.prepend(check);
    const box=E('details','','transfer-controls'),choices=E('div');
    const heading=E('summary','侧栏小组件 · 选择稿件');
    const size=E('select'),label=E('label','投稿明细尺寸');
    for(const [n,text] of [[2,'中 · 2 篇'],[5,'大 · 5 篇']])size.add(new Option(text,n));
    size.value=String(sender?.size||2);size.onchange=()=>send({cmd:'side',size:Number(size.value)});
    label.append(size);
    const visible=Deck.describe(records,author).filter(p=>p.active);
    const draw=()=>{
      choices.replaceChildren();
      for(const p of visible){
        const pick=E('label',p.title,'switch'),input=E('input');
        input.type='checkbox';input.checked=pins.includes(p.id);
        input.onchange=()=>{
          if(input.checked && pins.length>=5){input.checked=false;notice('最多选择 5 篇');return;}
          pins=pins.filter(k=>k!==p.id&&visible.some(q=>q.id===k));
          if(input.checked)pins.push(p.id);
          localStorage.setItem(remembered,JSON.stringify(pins));snapshot();
        };
        pick.prepend(input);choices.append(pick);
      }
    };
    draw();
    box.append(heading,E('p','按勾选顺序显示，留空时自动选择。'),button('恢复自动选择',()=>{
      pins=[];localStorage.removeItem(remembered);draw();snapshot();
    },'subtle'),choices);
    const linux=E('section','','linux-controls');
    const summary=E('label','投稿总览尺寸'),summarySize=E('select');
    summarySize.add(new Option('小 · 数量','small'));summarySize.add(new Option('中 · 会议与期刊','medium'));
    summarySize.value=sender?.summarySize||'medium';
    summarySize.onchange=()=>send({cmd:'side',summarySize:summarySize.value});
    summary.append(summarySize);
    linux.append(line,E('h3','侧栏小组件'),summary,button('显示 / 隐藏投稿总览',()=>send({cmd:'side',overview:true}),'wide'),
      label,box,button('显示 / 隐藏投稿明细',()=>send({cmd:'side',toggle:true}),'wide'));
    area.prepend(linux);
    const exportJSON=button('导出文件…',()=>{
      $('export').click();send({cmd:'export',data:$('transfer').value});
    });
    $('export').parentElement.after(exportJSON,button('选择备份文件…',()=>send({cmd:'import'})));
  }
  function dispatch(data){
    if(data.action==='state')sender=data;
    if(data.action==='backup'&&modal.open&&$('transfer')){
      $('transfer').value=data.text;$('import').click();return;
    }
    if(data.action==='history'&&!modal.open){$('more').click();$('linux-history')?.click()}
    if(data.action==='lock'&&modal.open&&($('account-lock')||document.querySelector('.credential-line')))modal.close();
    if(data.action==='tick'){window.linuxHost.tick?.();return;}
    events.dispatchEvent(new MessageEvent('message',{data}));
  }
  document.addEventListener('DOMContentLoaded',snapshot);
  window.addEventListener('paperdeck-cleared',()=>{seen.clear();pins=[];localStorage.removeItem(remembered);snapshot()});
  return {postMessage,addEventListener:(port.addEventListener?.bind(port) || events.addEventListener.bind(events)),dispatch,snapshot,settings,changes,
          removed:id=>hidden.add(id),alerts};
})();
