'use strict';
const $ = id=>document.getElementById(id);
const platform=document.documentElement.dataset.platform, web=platform==='web';
const key='paperdeck.local.v1', modal=$('modal');
const E=(tag,txt='',cls='')=>{
  const e=document.createElement(tag);e.textContent=txt;e.className=cls;return e;
};
function button(label,action,cls){
  const b=E('button',label,cls);b.type='button';b.onclick=action;return b;
}
const notice=t=>$('notice').textContent=t;
let compact=false;
$('compact').onclick=()=>{compact=!compact;render()};
let roleFilter='', normalFolds;
function selectRole(next){
  if(!roleFilter && next) normalFolds=folded;
  folded=next?new Set():(normalFolds||folded);
  roleFilter=next;
  if(next && filter===3) filter=0;
  render();
}
const roleDot=role=>E('i','','dot r'+(role===Deck.roles[0]?1:role===Deck.roles[1]?2:3));
let conferenceZone='AoE';
let records=[],author='',filter=0,folded=new Set(),storageOK=true;
try{
  const data=JSON.parse(localStorage.getItem(key)||'{"papers":[]}');
  records=Deck.merge([],data.papers);
  author=String(data.author||'');
  conferenceZone=Deck.zoneID(data.conferenceZone);
  if(data.secondAuthors)records=Deck.migrate(records,author,String(data.secondAuthors));
}catch{
  storageOK=false;notice('无法读取本机数据，已暂停写入。请检查存储权限。');
}
function save(next,name=author,zone=conferenceZone){
  try{
    if(!storageOK)throw Error();
    localStorage.setItem(key,JSON.stringify({version:1,author:name,conferenceZone:zone,papers:next}));
  }catch{throw Error('无法保存，请检查本机存储空间和权限。');}
  if(name!==author && roleFilter){roleFilter='';folded=normalFolds||folded;}
  records=next;author=name;conferenceZone=zone;
  if(author) $('author-start').hidden=true;
  render();
}
function render(){
  const papers=Deck.describe(records,author).reverse(), active=papers.filter(p=>p.active);
  const scoped=roleFilter?active.filter(p=>p.authorRoles.includes(roleFilter)):active;
  const sets=[scoped,scoped.filter(p=>p.status==='pending'),scoped.filter(p=>p.status==='accepted'),papers.filter(p=>!p.active)];
  $('counts').replaceChildren(...['在投与录用','待定','录用','历史'].map((label,i)=>{
    const b=button('',()=>{filter=i===filter?0:i;
      if(roleFilter && (i===0 || i===3)) selectRole('');
      else render();});
    b.append(E('b',sets[i].length),label);b.setAttribute('aria-pressed',filter===i);return b;
  }));
  const choices=[...Deck.roles];
  if(roleFilter===Deck.legacyRole || active.some(p=>p.role===Deck.legacyRole)) choices.push(Deck.legacyRole);
  const buttons=choices.map(role=>{
    const picked=roleFilter===role;
    const count=active.filter(p=>p.authorRoles.includes(role)).length;
    const b=button('',()=>selectRole(picked?'':role));
    b.setAttribute('aria-pressed',String(picked));
    b.title=picked?'再次点击取消筛选':'只看'+role+'的在投和录用论文';
    b.append(roleDot(role),role+' '+count);
    return b;
  });
  if(roleFilter) buttons.push(button('清除筛选 ×',()=>selectRole(''),'reset-role'));
  $('roles').replaceChildren(...buttons);
  $('compact').hidden=!records.length;
  $('compact').textContent=compact?'详情':'总览';
  $('compact').setAttribute('aria-pressed',compact);
  const query=Deck.norm($('search').value), groups=new Map();
  for(const p of (filter||roleFilter?sets[filter]:papers)){
    if(query && ![p.title,p.number,p.venue,p.source,p.note].some(s=>Deck.norm(s).includes(query))) continue;
    const label=p.venue+' · '+p.source;
    if(!groups.has(label))groups.set(label,[]);
    groups.get(label).push(p);
  }
  $('empty').hidden=!!records.length;$('search').parentElement.hidden=!records.length;
  $('list').replaceChildren();
  if(records.length && !groups.size)$('list').append(E('p','没有符合条件的投稿。'));
  for(const [label,rows] of groups){
    const group=E('section','','group');
    const show=!compact&&!folded.has(label);
    const row=button('',()=>{
      if(compact){compact=false;folded=new Set(groups.keys())}
      show?folded.add(label):folded.delete(label);render();},'row');
    row.append(E('b',label),E('small',filter===3?rows.length+' 条':rows.filter(p=>p.active).length+' 篇'));
    row.setAttribute('aria-expanded',show);group.append(row);
    const schedule=Deck.conference(rows[0],conferenceZone);
    const journal=['IEEE','Elsevier'].includes(rows[0].source);
    if(journal){
      const name=row.querySelector('b');
      name.title=label;
      const short=rows[0].number||'待分配稿号';
      name.replaceChildren(E('span',label,'journal-full'),E('span',show?rows[0].source:short,'journal-brief'));
    }
    if(compact){
      const counts=rows.filter(p=>p.active);
      const summary=filter===3?rows.length+' 条历史':'待定 '+counts.filter(p=>p.status==='pending').length+' · 录用 '+counts.filter(p=>p.status==='accepted').length;
      row.querySelector('small').textContent=summary;
      $('list').append(group);
      continue;
    }
    if(schedule){
      row.classList.add('scheduled');
      const info=E('details','','conference-dates'),head=E('summary');
      const line=(r,n)=>'Rebuttal '+r+' | Notification '+n;
      const full=line(schedule.rebuttal,schedule.notification);
      const range=schedule.rebuttal.slice(5).replace(' → ','→');
      const dates=schedule.notification.slice(5).split(' – ');
      const notice=dates.length===2?dates[0].slice(0,5)+'–'+dates[1].slice(dates[0].slice(0,3)===dates[1].slice(0,3)?3:0,5):dates[0];
      head.title=full;
      head.setAttribute('aria-label',full);
      head.append(E('span',full,'date-full'),E('span',line(range,notice).replace(/\b0(?=\d\/)/g,''),'date-short'));
      info.append(head,E('p',full,'date-detail'),E('p',schedule.note));
      row.querySelector('b').append(E('small',schedule.zone));
      group.append(info);
    }
    if(show)for(const p of rows.sort((a,b)=>Number(b.active)-Number(a.active)||b.date.localeCompare(a.date))){
      const b=button('',()=>edit(records.find(x=>x.id===p.id)),'paper'+(p.active?'':' old'));
      const line=E('div','','item-head');
      for(const role of p.authorRoles)line.append(roleDot(role));
      line.append(E('strong',p.title),E('span',!p.active&&['pending','accepted'].includes(p.status)?'旧稿':Deck.states[p.status],p.status));
      const meta=E('small');
      const number=p.number||(journal?'待分配稿号':'');
      const score=p.source==='OpenReview' && /^OA\s/.test(p.score)
        ? ['Overall Assessment',p.score.slice(3)] : ['评分',p.score];
      for(const part of [number,p.detail,p.rating&&['Average Rating',Deck.points(p,p.rating)],p.assessment&&['Overall Assessment',Deck.points(p,p.assessment)],!p.rating&&!p.assessment&&p.score&&score,p.date,p.authorRoles.join('、')].filter(Boolean)){
        if(meta.childNodes.length)meta.append(' · ');
        if(Array.isArray(part))meta.append(E('span',part[0],'score-label'),' '+part[1]);
        else meta.append(part);
      }
      b.append(line,meta);
      if(p.note)b.append(E('small',p.note));group.append(b);
    }
    $('list').append(group);
  }
  const allOpen=[...groups.keys()].every(k=>!folded.has(k));
  $('expand').hidden=compact||!groups.size;$('expand').textContent=allOpen?'全部收起':'全部展开';
  $('expand').onclick=()=>{folded=allOpen?new Set(groups.keys()):new Set();render();};
}
const hasDraft=()=>Boolean(!$('author-start').hidden && $('author-start').elements.author.value);
function feedback(){
  if(web){show('反馈','feedback-form');return;}
  location.href=bridge+'feedback';
}
function show(title,id){
  $('modal-title').textContent=title;$('error').textContent='';
  $('view').replaceChildren(...(id?[$(id).content.cloneNode(true)]:[]));
  modal.showModal();modal.scrollTop=0;
}
function attempt(fn){
  return e=>{e.preventDefault();try{fn();}catch(ex){$('error').textContent=ex.message;}};
}
function done(msg){
  modal.close();notice(msg);window.scrollTo(0,0);
}
function edit(p){
  show(p?'编辑投稿':'添加投稿','editor');
  const f=$('form');
  if(p?.role===Deck.legacyRole)f.elements.role.add(new Option(Deck.legacyRole,Deck.legacyRole));
  if(p)for(const el of f.elements)if(el.name)el.value=p[el.name]||'';
  const byline=(p?.authors||[]).join('\n').trim();
  f.elements.authorList.value=byline;
  $('remove').hidden=!p;
  $('remove').onclick=attempt(()=>{
    if(confirm('从本机删除这条记录？')){save(records.filter(r=>r.id!==p.id));done('已删除本机记录');}
  });
  f.onsubmit=attempt(()=>{
    const row=Object.fromEntries(new FormData(f));
    if(row.authorList.trim()!==byline){
      row.authors=row.authorList.split(/\r?\n/).map(n=>n.trim()).filter(Boolean);
      if(row.authors.length>300 || row.authors.some(n=>n.length>120))throw Error('最多 300 位作者，每个姓名最多 120 字');
      row.partial=false;
    }
    if(p && row.score!==p.score){row.rating=row.score;row.assessment="";}
    const next=Deck.clean({...p,...row,detail:p && p.status===row.status?p.detail:'',id:p?p.id:'manual-'+Date.now()});
    if(p && row.role!==p.role && [p.role,row.role].includes(Deck.roles[2]))delete next.correspondenceOverride;
    if(!p){roleFilter='';normalFolds=undefined;filter=0;$('search').value='';folded.clear();}
    save(Deck.merge(records,[next]));done('已保存到本机');
  });
}
$('more').onclick=()=>{
  show('设置与备份','prefs');
  const menu=E('nav','','support-links');
  menu.setAttribute('aria-label','软件与支持');
  const support=route=>{
    if(web)window.open('https://paperdeck.pilab.work/#'+route,'_blank','noopener,noreferrer');
    else location.href=bridge+route;
  };
  if(web||platform==='ios'){
    const update=button('检查更新',async()=>{
      if(!web){ location.href=bridge+'updates';return; }
      update.disabled=true;update.textContent='检查中…';
      try{
        const reg=await navigator.serviceWorker.getRegistration();if(!reg)throw Error();
        await reg.update();
        if(reg.installing || reg.waiting){
          $('error').textContent='新版已发布，关闭设置后自动更新。';
          update.textContent='有新版';
        }else update.textContent='已是最新版';
      }catch{update.textContent='重试更新';}
      finally{update.disabled=false;}
    });
    menu.append(update);
  }
  menu.append(button('帮助',()=>support('questions')),button('反馈',feedback));
  $('view').prepend(menu);
  const f=$('settings');f.elements.author.value=author;
  const picker=f.elements.conferenceZone;
  for(const [value,title] of Deck.zones)picker.add(new Option(title,value));
  picker.value=conferenceZone;
  $('correspondence').onclick=showCorrespondence;
  updateMarked();
  const groups=Deck.transferOptions(records);
  const edits=new Map();
  if(groups.length){
    const box=E('details','','transfer-controls');
    box.append(E('summary','同题投稿 · '+groups.length+' 组'),E('p','转投时只统计当前稿件。同名的不同论文可选择「分别计数」。'));
    groups.forEach((group,i)=>{
      const label=E('label',group.title);
      const select=E('select');
      group.choices.forEach((text,j)=>select.add(new Option(text,String(j))));
      select.value=String(group.selected);
      select.onchange=()=>edits.set(i,{ids:group.ids,selected:Number(select.value)});
      label.append(E('small','当前统计 · '+group.current),select);
      box.append(label);
    });
    f.querySelector('button[type=submit]').before(box);
  }
  f.onsubmit=attempt(()=>{saveAuthor(f,Deck.applyTransfers(records,[...edits.values()]));done('设置已保存，投稿统计已更新');});
  $('export').onclick=()=>{
    const t=$('transfer');t.value=JSON.stringify({version:1,author,conferenceZone,papers:records});t.focus();t.select();
  };
  $('import').onclick=attempt(()=>{
    let data;
    try{data=JSON.parse($('transfer').value);}catch{throw Error('请输入有效的 JSON 备份。');}
    if(data?.version!==1)throw Error('仅支持 PaperDeck 便携版备份。');
    const next=Deck.merge(records,data.papers);
    if(records.length && !confirm('合并备份？相同编号的本机记录将由备份覆盖。'))return;
    save(next,author||String(data.author||'').slice(0,260),records.length?conferenceZone:Deck.zoneID(data.conferenceZone));done('已导入 '+data.papers.length+' 条记录');
  });
  $('clear').onclick=attempt(()=>{if(confirm('清空本机全部论文与备注？此操作无法撤销。')){save([]);done('本机论文记录已清空');}});
  $('about').textContent='PaperDeck 1.2.14 Beta · '+(web?'Web App':platform)+' · 数据仅保存在此设备，请定期备份。';
};
$('close').onclick=()=>modal.close();
modal.onclose=()=>$('view').replaceChildren();
$('add').onclick=$('begin').onclick=()=>edit();
$('search').oninput=render;
function saveAuthor(form,next=records){
  const name=form.elements.author.value.trim();
  if((name || form.id==='author-start') && !/\p{L}/u.test(name))throw Error('请填写有效的作者姓名');
  save(next,name,form.elements.conferenceZone?.value||conferenceZone);
  dismissAuthorGuide();
}
function dismissAuthorGuide(){
  $('author-start').hidden=true;
  try{localStorage.setItem('paperdeck.authorGuide','done');}catch{}
}
const guide=$('author-start');
try{guide.hidden=!!author || !storageOK || localStorage.getItem('paperdeck.authorGuide')==='done';}catch{}
$('later').onclick=dismissAuthorGuide;
guide.onsubmit=e=>{
  e.preventDefault();
  try{saveAuthor(guide);notice('设置已保存，作者统计已更新');}
  catch(error){guide.elements.author.setCustomValidity(error.message);guide.elements.author.reportValidity();}
};
guide.elements.author.oninput=()=>guide.elements.author.setCustomValidity('');
const urls=['https://openreview.net/','https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all','https://track.authorhub.elsevier.com/'];
const bridge=platform==='ios'?'paperdeck://connect/':'https://paperdeck.local/connect/';
function connect(i){
  if(web){window.open(urls[i],'_blank','noopener,noreferrer');return;}
  if(i<2){location.href=bridge+''+['openreview','ieee'][i];return;}
  show('追踪 Elsevier 稿件');
  const input=E('input');input.type='url';input.placeholder='https://track.authorhub.elsevier.com/?uuid=…';
  const label=E('label','粘贴邮件中的 Track your submission 链接');label.append(input);
  $('view').append(label,button('打开官方页面',attempt(()=>{
    let url;try{url=new URL(input.value);}catch{}
    const uuid=url?.searchParams.get('uuid')||'';
    if(url?.origin!=='https://track.authorhub.elsevier.com'||!/^[a-f\d]{8}(-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(uuid))
      throw Error('请检查链接，需包含有效的 uuid。');
    modal.close();location.href=bridge+'elsevier/'+uuid;
  }),'primary wide'));
}
Deck.sources.slice(0,3).forEach((s,i)=>{
  const row=E('div','','source'),info=E('div');
  info.append(E('b',s),E('small',['会议投稿','期刊投稿','追踪稿件'][i]));
  row.append(info,button(web?'官网 ↗':i===2?'粘贴链接':'连接',()=>connect(i)));$('sources').append(row);
});
window.receivePapers=payload=>{
  try{
    const data=JSON.parse(payload);
    if(data.error){notice(data.error);return;}
    save(Deck.merge(records,data.rows,true));
    notice('已读取 '+data.rows.length+' 条投稿 · '+new Date().toLocaleTimeString()+'。未返回的本机记录已保留。');
    window.scrollTo(0,0);
    return true;
  }catch{notice('导入失败，请检查投稿页面和本机存储空间。');return false;}
};
$('empty-copy').textContent=web?'手动记录投稿进度，或在右上角「···」导入备份。':'在下方连接投稿平台，也可以手动添加。';
$('foot').textContent=web?'网页 App · 手动记录，不会读取平台账号。数据仅在本机，清理网站数据前请先备份。':'在官方页面登录后点「读取投稿」。本机保留会话，可在官网退出账号。';
if(platform==='ios'){
  $('empty-copy').textContent='选择投稿平台，在官网登录后自动导入投稿。';
  $('begin').textContent='连接投稿平台';
  $('begin').onclick=()=>$('connections').scrollIntoView({block:'center'});
  $('foot').textContent='登录后自动读取投稿。下次点「连接」可复用官网会话。Elsevier 需提供单篇追踪链接。';
}
render();
if(web && 'serviceWorker' in navigator){
  const sw=navigator.serviceWorker;
  let previous=sw.controller, needsReload=false;
  sw.addEventListener('controllerchange',()=>{
    if(previous && previous!==sw.controller)needsReload=true;
    previous=sw.controller;applyWhenIdle();
  });
  let reg,lastCheck=Date.now();
  function applyWhenIdle(){
    if(document.hidden || modal.open || hasDraft())return;
    if(needsReload){needsReload=false;location.reload();return;}
    reg?.waiting?.postMessage('APPLY_UPDATE');
  }
  function tick(){
    if(!reg||document.hidden)return;
    if(Date.now()-lastCheck>=12*3600000 || Date.now()<lastCheck){
      lastCheck=Date.now();reg.update().catch(()=>{lastCheck=Date.now()-11*3600000;});
    }
    applyWhenIdle();
  }
  sw.register('./sw.js',{updateViaCache:'none'}).then(r=>{
    reg=r;
    function watch(){r.installing?.addEventListener('statechange',applyWhenIdle);}
    r.addEventListener('updatefound',watch);watch();tick();
    modal.addEventListener('close',applyWhenIdle);
    document.addEventListener('visibilitychange',tick);window.addEventListener('pageshow',tick);
    setInterval(tick,60000);
  }).catch(()=>notice('离线缓存未启用，请联网使用。'));
}

function updateMarked(){
  const count=Deck.describe(records,author).filter(p=>p.active && p.authorRoles.includes(Deck.roles[2])).length;
  $('marked').textContent='已选 '+count+' 篇';
}
function showCorrespondence(){
  const sheet=$('correspondence-sheet'),query=$('paper-query'),history=$('paper-history');
  const papers=Deck.describe(records,author).sort((a,b)=>Number(b.active)-Number(a.active));
  const draft=new Map(papers.map(p=>[p.id,p.correspondenceOverride]));
  const selected=p=>draft.get(p.id)??p.detected;
  const count=()=>{$('paper-count').textContent='在投与录用中已选 '+papers.filter(p=>p.active && selected(p)).length+' 篇';};
  function populate(){
    const list=$('paper-options'),q=Deck.norm(query.value);
    list.replaceChildren();
    for(const p of papers){
      if(!p.active && !history.checked)continue;
      const detail=[p.venue,p.source,p.number && (p.number==='待分配稿号'?p.number:'#'+p.number),!p.active && '历史，不计入统计'].filter(Boolean).join(' · ');
      if(q && !Deck.norm(p.title+' '+detail).includes(q))continue;
      const label=E('label'),box=E('input'),info=E('span',p.title);
      box.type='checkbox';box.checked=selected(p);
      box.onchange=()=>{
        draft.set(p.id,box.checked===p.detected?undefined:box.checked);
        count();
      };
      info.append(E('small',detail));label.append(box,info);list.append(label);
    }
    if(!list.childElementCount)list.append(E('p',papers.length?'没有匹配的论文':'同步或添加投稿后，可在这里勾选论文'));
    list.scrollTop=0;count();
  }
  $('mark-error').textContent='';query.value='';history.checked=false;
  query.oninput=history.onchange=populate;
  $('paper-reset').onclick=()=>{for(const p of papers)draft.set(p.id,undefined);populate();};
  $('paper-cancel').onclick=()=>sheet.close();
  $('paper-save').onclick=()=>{
    try{
      save(records.map(p=>{
        if(!draft.has(p.id))return p;
        const next={...p}, override=draft.get(p.id);
        if(override===undefined)delete next.correspondenceOverride;
        else next.correspondenceOverride=override;
        return next;
      }));
      updateMarked();sheet.close();notice('标记已保存，统计已更新');
    }catch(err){$('mark-error').textContent=err.message;}
  };
  populate();sheet.showModal();
}
