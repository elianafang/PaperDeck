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
let removalTokens=new Set();
// Device-only, populated only by official page imports. An ordinary backup
// must not opt someone into sending article IDs to a remote service.
// Only successful local author reads may add a journal to scheduled refresh.
const scholarJournals=new Map([['bmj','The BMJ'],['bmjopen','BMJ Open'],['bmjcasereports','BMJ Case Reports'],['heart','Heart'],['thorax','Thorax'],['gut','Gut']]);
let scholarSites=new Set();
function scholarPlan(){
  return [...new Set(records.filter(p=>p.source==='ScholarOne' && scholarSites.has(p.scholarSite)).map(p=>p.scholarSite))];
}
function scholarPicker(){
  show('ScholarOne · 选择期刊');
  const view=$('view'),select=E('select'),input=E('input'),form=E('form');
  const add=(key,title)=>{const item=E('option',title);item.value=key;select.append(item);};
  const current=scholarPlan();
  for(const [key,title] of new Map([...current.map(s=>[s,s]),...scholarJournals]))
    add(key,title+(current.includes(key)?' · 已连接':''));
  add('','其他期刊…');
  select.setAttribute('aria-label','选择期刊');
  input.placeholder='https://mc.manuscriptcentral.com/期刊代码';
  input.setAttribute('aria-label','期刊代码或 ScholarOne 网址');
  input.hidden=true;input.autocapitalize='none';input.autocomplete='off';
  select.onchange=()=>{input.hidden=!!select.value;input.setCustomValidity('');if(!input.hidden)input.focus();};
  input.oninput=()=>input.setCustomValidity('');
  const submit=E('button','打开期刊官网','wide');submit.type='submit';
  form.className='scholar-picker';
  form.append(select,input,E('p','登录后进入 Author → Submitted Manuscripts，再点「读取投稿」。'),E('small','只读取当前页。刷新时复用官网会话，未公开的数据用「—」表示。'),submit);
  form.onsubmit=e=>{
    e.preventDefault();
    const code=(select.value||input.value.trim()).match(/^(?:https:\/\/mc\.manuscriptcentral\.com\/)?([a-z0-9][a-z0-9_-]{0,63})\/?$/i)?.[1]?.toLowerCase();
    if(!code){input.setCustomValidity('请填写期刊代码或不含登录参数的 mc.manuscriptcentral.com 期刊地址');input.reportValidity();return;}
    modal.close();location.href=bridge+'scholarone/'+code;
  };
  view.append(form);
}
let bmjTracking={};
window.bmjRefreshPlan=()=>{
  const active=new Set(records.filter(p=>p.source==='BMJ').map(p=>p.id));
  const values=Object.entries(bmjTracking).filter(([id])=>active.has(id)).map(([,value])=>value);
  return [...new Set(values)].sort((a,b)=>Number(!!a)-Number(!!b));
};
let records=[],author='',filter=0,folded=new Set(),storageOK=true;
try{
  const data=JSON.parse(localStorage.getItem(key)||'{"papers":[]}');
  records=Deck.restore(data.papers);
  if(Array.isArray(data.scholarSites))scholarSites=new Set(data.scholarSites.filter(s=>typeof s==='string'&&/^[a-z0-9][a-z0-9_-]{0,63}$/.test(s)));
  for(const [id,value] of Object.entries(data.bmj||{})){
    if(typeof value==='string' && id.startsWith('BMJ|') && (!value ||
       (value.length<=80 && /^[a-z0-9]+(?:[-._][a-z0-9]+)+$/i.test(value) && id==='BMJ|'+value.toLowerCase())))bmjTracking[id]=value;
  }
  if(['windows','linux','android'].includes(platform) && data.removed!==undefined){
    if(!Array.isArray(data.removed)||data.removed.some(t=>typeof t!=='string'))throw Error();
    removalTokens=new Set(data.removed);
  }
  author=String(data.author||'');
  conferenceZone=Deck.zoneID(data.conferenceZone);
  if(data.secondAuthors)records=Deck.migrate(records,author,String(data.secondAuthors));
}catch{
  storageOK=false;notice('无法读取本机数据，已暂停写入。请检查存储权限。');
}
function save(next,name=author,zone=conferenceZone,resetView=false,removed=removalTokens,bmj=bmjTracking,sites=scholarSites){
  let data;
  try{
    if(!storageOK)throw Error();
    // Commit the removal and its local exclusion together, including on quota failure.
    data={version:1,author:name,conferenceZone:zone,papers:next};
    const connected=[...sites].filter(s=>next.some(p=>p.source==='ScholarOne'&&p.scholarSite===s));
    if(connected.length)data.scholarSites=connected;
    const keep=next.filter(p=>p.source==='BMJ' && Object.hasOwn(bmj,p.id));
    if(keep.length)data.bmj=Object.fromEntries(keep.map(p=>[p.id,bmj[p.id]]));
    window.elsevier?.persist(data,next);
    if(removed.size)data.removed=[...removed];
    localStorage.setItem(key,JSON.stringify(data));
  }catch{throw Error('无法保存，请检查本机存储空间和权限。');}
  if(resetView){
    roleFilter='';normalFolds=undefined;filter=0;compact=false;folded.clear();$('search').value='';
  }
  if(name!==author && roleFilter){roleFilter='';folded=normalFolds||folded;}
  removalTokens=removed;
  scholarSites=new Set(data.scholarSites||[]);
  bmjTracking=data.bmj||{};
  records=next;author=name;conferenceZone=zone;
  window.elsevier?.reconcile(data);
  window.linuxHost?.snapshot();
  if(author) $('author-start').hidden=true;
  render();
}
// Status visibility follows actual submissions, independently of list filters.
// Keep failures actionable even if the very first import failed.
function renderSyncRows(container,items){
  const overflow=items.length>2;
  if(overflow)items.sort((a,b)=>a.priority-b.priority);
  else container.classList.remove('expanded');
  const expanded=container.classList.contains('expanded');
  container.hidden=!items.length;
  container.replaceChildren(...items.slice(0,expanded?items.length:2).map(i=>i.node));
  if(overflow){
    const more=button(expanded?'收起':'+'+(items.length-2),()=>{
      container.classList.toggle('expanded');
      renderSyncRows(container,items);
      container.scrollTop=0;
    },'sync-more');
    more.setAttribute('aria-expanded',String(expanded));
    more.setAttribute('aria-label',expanded?'收起刷新状态':'查看全部平台刷新状态');
    container.firstElementChild.append(more);
  }
}
// Profile filters affect the dashboard only. Exports and widgets use all submissions.
const profileFilters=new Map();
function accountFilters(groups){
  let box=$('profile-filters');
  if(!box){
    box=E('div','','profile-filters');box.id='profile-filters';
    $('search').parentElement.before(box);
  }
  box.replaceChildren();
  for(const [site,options] of Object.entries(groups)){
    if(!options.some(o=>o.key!==site)){profileFilters.delete(site);continue;}
    const list=E('select');
    list.setAttribute('aria-label',site+' 账号筛选');
    list.add(new Option(site+' · 全部账号',''));
    for(const o of options)list.add(new Option(site+' · '+o.label,o.key));
    if(!options.some(o=>o.key===profileFilters.get(site)))profileFilters.delete(site);
    list.value=profileFilters.get(site)||'';
    list.onchange=()=>{profileFilters.set(site,list.value);render()};
    box.append(list);
  }
  box.hidden=!box.children.length;
  render();
}
function render(){
  const papers=Deck.describe(records,author).filter(p=>!profileFilters.get(p.source)||(p.profiles||[p.source]).includes(profileFilters.get(p.source))).reverse(), active=papers.filter(p=>p.active);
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
  const query=Deck.norm($('search').value);
  const bySource=new Map(),keys=new Set();
  const activeSources=new Set(active.map(p=>p.source));
  window.refreshStatusPanel?.(activeSources);
  for(const p of (filter||roleFilter?sets[filter]:papers)){
    if(!web && filter===0 && !query && !activeSources.has(p.source))continue;
    if(query && ![p.title,p.number,p.venue,p.source,p.note,Deck.journalLabel(p)].some(s=>Deck.norm(s).includes(query))) continue;
    if(!bySource.has(p.source))bySource.set(p.source,{rows:[],venues:new Map()});
    const source=bySource.get(p.source);
    source.rows.push(p);
    keys.add(p.source);
    if(['OpenReview','CMT','其他'].includes(p.source)){
      if(!source.venues.has(p.venue))source.venues.set(p.venue,[]);
      source.venues.get(p.venue).push(p);
      keys.add(p.source+'|'+p.venue);
    }
  }
  $('empty').hidden=!!records.length;$('search').parentElement.hidden=!records.length;
  $('list').replaceChildren();
  $('history-cleanup')?.remove();
  if(filter===3 && bySource.size && window.submissionRemoval){
    const scope=[...bySource.values()].flatMap(group=>group.rows.map(p=>p.id));
    const clean=button('清理无效稿件 · '+scope.length+' 篇',()=>window.submissionRemoval.cleanup(scope),'subtle');
    clean.id='history-cleanup';
    $('list').before(clean);
  }
  if(records.length && !bySource.size)$('list').append(E('p',!web&&!active.length&&!filter&&!query&&!roleFilter?'暂无在投或录用稿件，点击「历史」查看过往记录。':'没有符合条件的投稿。'));
  function disclosure(group,key,title,rows,source){
    const open=!compact&&!folded.has(key);
    const row=button('',()=>{
      if(compact){compact=false;folded=new Set(keys)}
      open?folded.add(key):folded.delete(key);render();
    },source?'row source-toggle':'row venue-toggle');
    const active=rows.filter(p=>p.active);
    let summary=filter===3?rows.length+' 条':active.length+' 篇';
    if(compact)summary=filter===3?rows.length+' 条历史':'待定 '+active.filter(p=>p.status==='pending').length+' · 录用 '+active.filter(p=>p.status==='accepted').length;
    const history=rows.length-active.length;
    if(!compact && !filter && history)summary+=' · 历史 '+history;
    const name=E('b',title);
    if(source&&source!==title)name.append(E('span',source,'source-name'));
    row.setAttribute('aria-expanded',open);
    row.append(name,E('small',summary));
    group.append(row);
    window.desktopUI?.section(group,row,rows,source,open);
    return {row,open};
  }
  for(const source of Deck.sources){
    const bucket=bySource.get(source);
    if(!bucket)continue;
    const section=E('section','','group source-section');
    section.dataset.source=source;
    const title=['OpenReview','CMT'].includes(source)?'会议投稿':source==='其他'?source:'期刊投稿';
    const {open}=disclosure(section,source,title,bucket.rows,source);
    $('list').append(section);
    if(!open)continue;
    if(!bucket.venues.size){
      // The input list is reversed for the conference view. Restore dashboard
      // order for tied or absent journal dates, including historical records.
      const ordered=bucket.rows.slice().reverse().sort((a,b)=>b.date.localeCompare(a.date) ||
         (a.portalOrder??Number.MAX_SAFE_INTEGER)-(b.portalOrder??Number.MAX_SAFE_INTEGER));
      for(const p of ordered)appendPaper(section,p,true);
      continue;
    }
    for(const [venue,rows] of bucket.venues){
      const group=E('div','','group venue-group');
      section.append(group);
      const label=venue.replace(/^ACM WWW (\d{4}) Conference Long Papers$/i,'WWW $1 · 长文')
        .replace(/^CVPR (\d{4}) Conference$/i,'CVPR $1')
        .replace(/^KDD (\d{4}) Research Track Cycle (\d+)$/i,'KDD $1 · R$2');
      const {row,open:show}=disclosure(group,source+'|'+venue,label,rows);
      const schedule=Deck.conference(rows[0],conferenceZone);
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
      if(show)for(const p of rows.sort((a,b)=>Number(b.active)-Number(a.active)||b.date.localeCompare(a.date)))appendPaper(group,p,false);
    }
  }
  window.desktopUI?.summary(compact);
  const allOpen=[...keys].every(k=>!folded.has(k));
  $('expand').hidden=compact||!keys.size;$('expand').textContent=allOpen?'全部收起':'全部展开';
  $('expand').onclick=()=>{for(const key of keys)allOpen?folded.add(key):folded.delete(key);render();};
}
function appendPaper(group,p,journal){
  const b=button('',()=>edit(records.find(x=>x.id===p.id)),'paper'+(p.active?'':' old'));
  const line=E('div','','item-head');
  for(const role of p.authorRoles){
    const dot=roleDot(role);
    dot.setAttribute('role','img');
    dot.setAttribute('aria-label',role);
    line.append(dot);
  }
  line.append(E('strong',p.title));
  const number=p.number||(journal?'待分配稿号':'');
  const previous=!p.active && ['pending','accepted'].includes(p.status);
  const state=previous?'旧稿':journal && p.detail?p.detail:Deck.states[p.status];
  const top=E('div','','paper-summary');
  top.append(E('span',[number,['Elsevier','ScholarOne'].includes(p.source)?'':p.date].filter(Boolean).join(' · '),'paper-ref'),
    E('span',state,'paper-state '+(previous?'historical':p.status)));
  if(journal){
    const ref=top.firstElementChild;
    const full=p.venue, short=Deck.journalLabel(p).replace(/^IEEE /,'');
    const badge=E('span','','journal-tag');
    badge.title=full;
    badge.append(E('span',full,'journal-full'),E('span',short,'journal-brief'));
    ref.prepend(badge,' ');
  }
  b.append(top,line);
  if(['Elsevier','ScholarOne'].includes(p.source)){
    b.classList.add('elsevier-paper');
    const dates=E('div','','elsevier-dates');
    if(p.revision)dates.append(E('span','修订版 '+p.revision));
    if(p.reviewRound)dates.append(E('span','第 '+p.reviewRound+' 轮评审'));
    dates.append(E('span','提交日期 '+(p.date||'—')),E('span','更新时间 '+(p.statusUpdatedOn||'—')));
    const progress=E('div','','elsevier-progress');
    progress.title='邀请数仅供参考，所需评审份数由期刊决定。横线表示官网未提供数据。';
    for(const [label,value] of [['评审完成',p.reviewsCompleted],['接受评审邀请',p.reviewsAccepted],['发出评审邀请',p.reviewsInvited]]){
      const item=E('span',label);
      item.append(E('b',value??'—',value==null?'unreported':''));
      progress.append(item);
    }
    b.append(dates,progress);
    if(p.source==='Elsevier')window.elsevier?.paper(b,p);
  }
  const scores=E('div','','paper-scores');
  const metric=(label,value,kind)=>{
    if(!value)return;
    const item=E('span','','metric '+kind);
    item.append(E('span',label,'score-label'),E('b',value,'score-value'));
    scores.append(item);
  };
  metric('Average Rating',Deck.points(p,p.rating),'rating');
  metric('Overall Assessment',Deck.points(p,p.assessment,true),'assessment');
  if(!p.rating && !p.assessment && p.score){
    const oa=p.source==='OpenReview' && /^OA\s/.test(p.score);
    metric(oa?'Overall Assessment':'评分',Deck.points(p,oa?p.score.slice(3):p.score,oa),oa?'assessment':'rating');
  }
  if(scores.childElementCount)b.append(scores);
  const detail=p.detail!==state && p.detail;
  if(detail)b.append(E('small',detail));
  if(p.note)b.append(E('small',p.note));group.append(b);
  window.desktopUI?.paper(group,b,p,journal);
}
const hasDraft=()=>Boolean(!$('author-start').hidden && $('author-start').elements.author.value);
function feedback(){
  if(web){show('反馈','feedback-form');return;}
  location.href=bridge+'feedback';
}
// Only retain board-to-number changes during this editor's lifetime.
const draftIDs=new Map();
const liveID=id=>draftIDs.get(id)||id;
function removeSubmission(id,permanent=false){
  const paper=records.find(r=>r.id===liveID(id));
  if(!paper)throw Error('这篇稿件已变更，请关闭后重新打开。');
  removeSubmissions([paper],permanent);
}
function removeSubmissions(papers,permanent){
  const ids=new Set(papers.map(p=>p.id));
  const removed=permanent?window.submissionRemoval.blockAll(papers):removalTokens;
  // A separate-count rule lives on only one member. Reassign it once even
  // when other members of the same group are deleted in this batch.
  const keep=records.filter(p=>!ids.has(p.id));
  const live=new Set(keep.map(p=>p.id));
  const rules=new Map();
  for(const p of papers){
    if(p.transferMode!=='separate')continue;
    const rest=p.transferIDs.filter(k=>live.has(k));
    if(rest.length>1)rules.set(rest[0],rest);
  }
  const remaining=keep.map(r=>{
    if(rules.has(r.id))return {...r,transferMode:'separate',transferIDs:rules.get(r.id)};
    if(!r.transferIDs?.some(id=>ids.has(id)))return r;
    const {transferMode,transferIDs,...rest}=r;
    const members=transferIDs.filter(k=>live.has(k));
    return members.length>1?{...rest,transferMode,transferIDs:members}:rest;
  });
  const rows=Deck.describe(remaining,author);
  const active=rows.filter(r=>r.active).length;
  // Commit papers and exclusions together before notifying any observer.
  save(remaining,author,conferenceZone,!remaining.length || (filter===3 && active===rows.length),removed);
  for(const paper of papers){
    window.linuxHost?.removed(paper.id);
    if(paper.source==='Elsevier')window.elsevier?.removed(paper.id);
  }
  const action=permanent?'已永久删除，不再自动添加':'已从本机删除';
  done(action+(papers.length>1?' '+papers.length+' 篇':'')+' · 在投与录用 '+active+' 篇 · 历史 '+(rows.length-active)+' 条');
}
function show(title,id){
  draftIDs.clear();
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
  if(p){
    f.dataset.paperId=p.id;
    const score=p.score||p.rating||'';
    f.elements.score.value=score.startsWith('OA ')?'OA '+Deck.points(p,score.slice(3),true):Deck.points(p,score);
  }
  const byline=(p?.authors||[]).join('\n').trim();
  f.elements.authorList.value=byline;
  // A refresh may finish while the editor is open. Only apply fields the user changed.
  const initial=new FormData(f);
  const current=()=>{
    const item=p && records.find(r=>r.id===f.dataset.paperId);
    if(p&&!item)throw Error('这篇稿件已变更，请关闭后重新打开。');
    return item;
  };
  $('remove').hidden=!p;
  $('remove').onclick=attempt(()=>{
    const paper=current();
    if(window.submissionRemoval)return window.submissionRemoval.prompt(paper);
    if(confirm('从本机删除这条记录？下次从官网读到时会重新加入。'))removeSubmission(paper.id);
  });
  f.onsubmit=attempt(()=>{
    const live=current();
    const row=Object.fromEntries(new FormData(f));
    if(live)for(const name of Object.keys(row)){
      if(name!=='authorList' && row[name]===initial.get(name))delete row[name];
    }
    if(row.authorList.trim()!==byline){
      row.authors=row.authorList.split(/\r?\n/).map(n=>n.trim()).filter(Boolean);
      if(row.authors.length>300 || row.authors.some(n=>n.length>120))throw Error('最多 300 位作者，每个姓名最多 120 字');
      row.partial=false;
    }
    if(live && row.score!==undefined){
      if(live.source==='OpenReview' && row.score.startsWith('OA '))row.assessment=row.score.slice(3);
      else {row.rating=row.score;if(live.score.startsWith('OA '))row.assessment='';}
    }
    const next=Deck.clean({...live,...row,detail:live && (!row.status||live.status===row.status)?live.detail:'',
      id:live?live.id:'manual-'+Date.now()});
    if(live && row.role!==undefined && [live.role,row.role].includes(Deck.roles[2]))delete next.correspondenceOverride;
    save(Deck.merge(records,[next]),author,conferenceZone,!p);done('已保存到本机');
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
  window.elsevier?.settings($('settings'));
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
  f.onsubmit=attempt(()=>{
    const changes=[...edits.values()].map(edit=>({...edit,ids:edit.ids.map(liveID)}));
    saveAuthor(f,Deck.applyTransfers(records,changes));
    done('设置已保存，投稿统计已更新');
  });
  $('export').onclick=()=>{
    const t=$('transfer');
    const papers=records.map(({ieeeBoard,profiles,...paper})=>paper);
    t.value=JSON.stringify({version:1,author,conferenceZone,papers});t.focus();t.select();
  };
  $('import').onclick=attempt(()=>{
    let data;
    try{data=JSON.parse($('transfer').value);}catch{throw Error('请输入有效的 JSON 备份。');}
    const incoming=removalTokens.size && Array.isArray(data?.papers)
      ?window.submissionRemoval.filter(data.papers,false):{rows:data?.papers,removed:removalTokens};
    const excluded=Array.isArray(data?.papers)?data.papers.length-incoming.rows.length:0;
    const {papers:next,skipped}=Deck.mergeBackup(records,{...data,papers:incoming.rows});
    if(records.length && !confirm('合并备份？相同编号的本机记录将由备份覆盖。'))return;
    save(next,author||String(data.author||'').slice(0,260),records.length?conferenceZone:Deck.zoneID(data.conferenceZone),!records.length,incoming.removed);
    done('已导入 '+(incoming.rows.length-skipped)+' 条记录'+(skipped?'，跳过 '+skipped+' 条已分配稿号的旧记录':'')+
      (excluded?'，跳过 '+excluded+' 条已永久删除的记录':''));
  });
  if(window.submissionRemoval){
    const clean=button('清理无效稿件…',()=>window.submissionRemoval.cleanup(),'wide');
    clean.id='cleanup';
    $('clear').before(clean);
  }
  $('clear').onclick=attempt(()=>{
    if(!confirm('清空本机全部论文与备注？此操作无法撤销。'))return;
    save([],author,conferenceZone,true);
    window.dispatchEvent(new Event('paperdeck-cleared'));
    done('本机论文记录已清空');
  });
  $('about').textContent='PaperDeck 1.2.29 Beta · '+(web?'Web App':platform)+' · 数据仅保存在此设备，请定期备份。';
};
$('close').onclick=()=>modal.close();
modal.onclose=()=>{if(!modal.open){draftIDs.clear();$('view').replaceChildren()}};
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
const urls=['https://openreview.net/','https://publishingportal.ieee.org/app/dashboard','https://webapps.elsevier.cn/st-wechat/manuscript-query','https://link.springernature.com/home/','https://rp.tandfonline.com/dashboard/','https://authors.wiley.com/dashboard','https://cmt3.research.microsoft.com/','https://www.frontiersin.org/my-frontiers/overview','https://whereismypaper.bmj.com/'];
const bridge=platform==='ios'?'paperdeck://connect/':'https://paperdeck.local/connect/';
function connect(i){
  if(Deck.sources[i]==='ScholarOne')return scholarPicker();
  if(web){window.open(urls[i],'_blank','noopener,noreferrer');return;}
  if(i>=3 && i<urls.length){location.href=bridge+['springer','taylor','wiley','cmt','frontiers','bmj'][i-3];return;}
  if(i<2){location.href=bridge+''+['openreview','ieee'][i];return;}
  show('查询 Elsevier 稿件');
  trackerForm($('view'),()=>modal.close());
}
function trackerForm(container,finish){
  return window.elsevier.form(container,finish);
}
Deck.sources.slice(0,platform==="ios"?3:web?urls.length:urls.length+1).forEach((s,i)=>{
  const row=E('div','','source'),info=E('div');
  info.append(E('b',s),E('small',['会议投稿','期刊投稿','按稿号查询','期刊投稿 · Submitted','官网登录后读取投稿','官网登录后读取投稿','Microsoft CMT · 会议投稿（试用）','期刊投稿 · My Submissions','输入稿号或用 ORCID 登录','按期刊登录 · BMJ 等'][i]));
  row.append(info,button(web?'官网 ↗':i===2?'查询投稿':'连接',()=>connect(i)));$('sources').append(row);
});
// Both automatic refresh and official-page imports may assign a final
// manuscript ID while the editor or a removal prompt is still open.
function applySyncedRows(rows,profile){
  const assigned=new Map();
  const incoming=removalTokens.size?window.submissionRemoval.filter(rows,true):{rows,removed:removalTokens};
  const previous=records,next=Deck.merge(records,incoming.rows,true,assigned,profile);
  const bmj={...bmjTracking};
  for(const row of incoming.rows)if(row.source==='BMJ'){
    const id=Deck.fromSite(row).id;
    if(bmj[id]!=='' || !row.bmjDirect)bmj[id]=row.bmjDirect?row.number:'';
  }
  const sites=new Set(scholarSites);
  for(const p of incoming.rows)if(p.source==='ScholarOne')sites.add(p.scholarSite);
  save(next,author,conferenceZone,false,incoming.removed,bmj,sites);
  updateDraftIDs(assigned);
  window.linuxHost?.changes(previous,next,assigned,profile,incoming.rows);
  if(incoming.rows.some(p=>p.source==='Elsevier'))window.elsevier?.notify(previous,next,assigned);
  return incoming.rows.length;
}
function updateDraftIDs(assigned){
  const form=$('form'),editedId=form?.dataset.paperId;
  if(modal.open){
    for(const [oldID,newID] of assigned)draftIDs.set(oldID,newID);
    if(editedId)form.dataset.paperId=liveID(editedId);
  }
}
window.receivePapers=(payload,profile)=>{
  try{
    const data=JSON.parse(payload);
    if(data.error){notice(data.error);return;}
    const keepScroll=document.querySelector('.scroll-summary.is-pinned');
    const count=applySyncedRows(data.rows,profile);
    const journal=data.rows[0]?.source==='ScholarOne'?data.rows[0].publication:'';
    window.manualSaved?.(profile||data.rows[0]?.source,count,journal);
    const skipped=data.rows.length-count;
    notice((journal?journal+' · 本次读取 ':'已读取 ')+count+' 条投稿 · '+new Date().toLocaleTimeString()+'。'+
      (skipped?'已跳过 '+skipped+' 条永久删除的稿件。':'未返回的本机记录已保留。'));
    if(!keepScroll)window.scrollTo(0,0);
    return true;
  }catch(error){notice(error instanceof RangeError?error.message:'导入失败，请检查投稿页面和本机存储空间。');return false;}
};
$('empty-copy').textContent=web?'手动记录投稿进度，或在右上角「···」导入备份。':'在下方连接投稿平台，也可以手动添加。';
$('foot').textContent=web?'网页 App · 手动记录，不会读取平台账号。数据仅在本机，清理网站数据前请先备份。':'在官方页面登录后点「读取投稿」。本机保留会话，可在官网退出账号。';
if(platform==='ios'){
  $('empty-copy').textContent='选择投稿平台，在官网登录后自动导入投稿。';
  $('begin').textContent='连接投稿平台';
  $('begin').onclick=()=>$('connections').scrollIntoView({block:'center'});
  $('foot').textContent='登录后自动读取投稿。下次点「连接」可复用官网会话。Elsevier 可按稿号查询，保存后可直接复查。';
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
      const current=new Map([...draft].map(([id,override])=>[liveID(id),override]));
      save(records.map(p=>{
        if(!current.has(p.id))return p;
        const next={...p}, override=current.get(p.id);
        if(override===undefined)delete next.correspondenceOverride;
        else next.correspondenceOverride=override;
        return next;
      }));
      updateMarked();sheet.close();notice('标记已保存，统计已更新');
    }catch(err){$('mark-error').textContent=err.message;}
  };
  populate();sheet.showModal();
}
