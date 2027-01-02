'use strict';
if(location.hash==='#feedback') location.replace('/feedback/');
const el = id => document.getElementById(id);

// This preview has no network or storage access. All counts come from the same sample.
const roles = {first:'第一作者', second:'第二作者', corresponding:'通讯作者', last:'尾作者'};
const states = {pending:'在投', accepted:'录用', rejected:'拒稿', withdrawn:'撤稿'};
const venues = {
  cvpr: {name:'CVPR 2027', schedule:'Rebuttal 2027/01/25 → 02/01 08:00 | Notification 2027/02/25', brief:'Rebuttal 01/25→02/01 08:00 | Notification 02/25'},
  arr: {name:'ACL ARR 2026 年 10 月', schedule:'Rebuttal 2026/11/24 – 11/30 | Notification 2026/12/17 · 元评审', brief:'Rebuttal 11/24–11/30 | Notification 12/17'},
  ieee: {name:'IEEE'}, elsevier: {name:'Elsevier'}, springer: {name:'Springer Nature'},
  cmt: {name:'DemoConf 2027', platform:'Microsoft CMT'},
  taylor: {name:'Taylor & Francis'}, wiley: {name:'Wiley'},
  frontiers: {name:'Frontiers'}, bmj: {name:'BMJ'}, scholarone: {name:'ScholarOne'}
};
// Venue, paper, role, initial outcome, score or editorial stage, review scores or journal.
const sample = [
  ['cvpr','Depth from Moving Shadows','first','pending','4.00'],
  ['cvpr','Learning Sparse Scene Maps','corresponding','pending','3.67'],
  ['cvpr','Rain-Aware Street Segmentation','second','pending','3.00'],
  ['cvpr','Editing Light in 3D Scenes','first','accepted','4.33'],
  ['arr','Reasoning with Short Contexts','second','pending','4.00/5','4.5/5'],
  ['arr','Dialogue Across Dialects','corresponding','pending','3.67/5','4/5'],
  ['arr','Evaluating Citation Grounding','first','rejected','2.00/5','2/5'],
  ['ieee','Audio-Guided Video Retrieval','corresponding','pending','Under Review','IEEE TMM'],
  ['ieee','Low-Light Image Recovery','second','accepted','Accepted','IEEE TIP'],
  ['ieee','Streaming Spatial Audio','last','pending','With Editor','IEEE TMM'],
  ['elsevier','Adaptive Visual Tracking','first','pending','Under Review','Pattern Recognition'],
  ['elsevier','Finding Edges in Motion','last','accepted','Accepted','Image and Vision Computing'],
  ['arr','Reading Between Tables','first','pending','3.50/5','3.5/5'],
  ['cvpr','Audio-Guided Video Retrieval','corresponding','withdrawn','—'],
  ['springer','Mapping Forest Canopies','second','pending','With Editor','Scientific Reports'],
  ['cmt','Tracing Changes in Urban Networks','first','pending','—'],
  ['taylor','Learning in Community Archives','corresponding','pending','Under Review','Social History'],
  ['wiley','Seasonal Trends in River Ecology','last','pending','With Editor','Freshwater Biology'],
  ['frontiers','Forest Growth Under Drought','first','pending','With Editor','Frontiers in Plant Science'],
  ['bmj','Air Quality and Sleep','corresponding','pending','With Editor','BMJ Open'],
  ['scholarone','Exercise and Cardiac Recovery','first','pending','Under Review','Heart']
];

const initialPapers = () => sample.map(([venue,title,role,state,detail,extra],id) =>
  ({venue,title,role,state,detail,id, reviewsCompleted:venue==="elsevier" && state==="accepted"?2:0, scores:venue==='arr'?extra:null, journal:extra && !venues[venue].schedule ? extra : null}));
let papers = initialPapers();
const hiddenHistory = new Set(), skippedHistory = new Set();
const cleanupDialog = document.createElement('dialog');
cleanupDialog.id = 'demo-cleanup';
cleanupDialog.setAttribute('aria-labelledby','cleanup-title');
document.body.append(cleanupDialog);
function cleanupHistory(rows){
  cleanupDialog.innerHTML = '<h3 id="cleanup-title">清理无效稿件</h3>'+
    '<p>示例稿件。临时删除后刷新可恢复，永久删除后本次演示将跳过这些稿件。</p>'+
    '<div class="cleanup-list"></div><button id="cleanup-temp">临时删除</button>'+
    '<button id="cleanup-perm">永久删除</button><button id="cleanup-cancel" autofocus>取消</button>';
  const fields=rows.map(p=>{
    const label=document.createElement('label'), input=document.createElement('input');
    input.type='checkbox';input.checked=true;
    label.append(input,p.title+' · '+states[p.state]);
    cleanupDialog.querySelector('.cleanup-list').append(label);
    return input;
  });
  const apply=permanent=>{
    rows.forEach((p,i)=>{
      if(!fields[i].checked)return;
      hiddenHistory.add(p.id);
      if(permanent)skippedHistory.add(p.id);
    });
    selected=null;
    cleanupDialog.close();
    render();
  };
  cleanupDialog.onchange=()=>{
    el('cleanup-perm').disabled=el('cleanup-temp').disabled=!fields.some(f=>f.checked);
  };
  el('cleanup-temp').onclick=()=>apply(false);
  el('cleanup-perm').onclick=()=>{
    fields.forEach(f=>{f.disabled=true;f.parentElement.hidden=!f.checked});
    el('cleanup-temp').hidden=true;
    el('cleanup-perm').textContent='确认永久删除';
    el('cleanup-perm').onclick=()=>apply(true);
    el('cleanup-cancel').focus();
  };
  el('cleanup-cancel').onclick=()=>cleanupDialog.close();
  cleanupDialog.showModal();
}
let filter = '', selected = null, expanded = new Set(['conference','arr']);
const list = el('submissions');
const demo = document.querySelector('.demo');
// Keep closed attempts in the list, but exclude them from every metric and filter.
const current = p => p.state === 'pending' || p.state === 'accepted';
const count = (rows, key) => rows.filter(p => p.role === key || p.state === key).length;
const matches = p => !filter || (current(p) && (p.role === filter || p.state === filter));
const isOpen = key => expanded.has(key);
const compact = () => el('inventory').hidden;
const now = () => new Date().toLocaleTimeString('zh-CN',{hour12:false,hour:'2-digit',minute:'2-digit',second:'2-digit'});
const dot = role => '<i class="dot '+role+'" aria-hidden="true"></i>';

function makeFilter(key, title, label) {
  return `<button type="button" data-filter="${key}" aria-pressed="${filter===key}"
    title="${key ? '筛选'+label+'，再次点击清除' : '查看全部投稿'}">${title}</button>`;
}

function section(key, label, body, style) {
  const open = isOpen(key);
  return `<div class="section"><button class="disclosure ${style}" id="row-${key}"
    aria-expanded="${open}" aria-controls="body-${key}" data-section="${key}">${label}</button>
    <div id="body-${key}" ${open ? '' : 'hidden'}>${body}</div></div>`;
}

function paperRow(p) {
  const number = p.venue==='scholarone' ? 'DEMO-320.R1' : p.journal ? p.journal.split(' ').pop()+'-'+(1201+p.id)+'-2026' : '#'+(1201+p.id);
  const ref = p.journal ? p.journal+' · '+number : venues[p.venue].name+' '+number;
  const label = p.journal ? p.detail : (p.state==='pending'?'待定':states[p.state]);
  const title = '<span class="paper-name">'+dot(p.role)+p.title+'</span>';
  const cells = p.journal ? '<span>'+title+'<small title="'+ref+'"><span class="journal-name">'+p.journal+' · </span>'+number+'</small></span>' :
    '<span>'+(1201+p.id)+'</span>'+title+'<span class="score">'+p.detail+
    (p.scores?'<small>'+p.scores.replaceAll(' / ','/')+'</small>':'')+'</span>';
  return `<div class="paper ${current(p)?'':'historical'}"><button class="${p.journal?'editorial':'peer'}" id="paper-${p.id}" data-paper="${p.id}"
    aria-expanded="${selected===p.id}" aria-controls="meta-${p.id}">
    ${cells}<span class="${p.state}">${label}</span></button>
    <div class="meta" id="meta-${p.id}" ${selected===p.id?'':'hidden'}>
    <div>${ref} · ${roles[p.role]}</div>
    <div>投稿日期　${p.venue==='arr'?'2026-10-':'2026-11-'}${Math.min(30,12+p.id)}</div>
    ${p.venue==='scholarone'?'<div>修订版 R1 · 更新时间 2026-12-30</div><div>发出评审邀请 3 · 接受评审邀请 2 · 评审完成 1</div>':''}
    ${current(p)?'':'<div>历史投稿 · 不计入统计</div>'}</div></div>`;
}
const keys=['conference','ieee','elsevier','springer','cmt','taylor','wiley','frontiers','bmj','scholarone'];
const sources=['OpenReview','IEEE','Elsevier','Springer Nature',venues.cmt.platform,venues.taylor.name,venues.wiley.name,venues.frontiers.name,venues.bmj.name,venues.scholarone.name];
const initialTimes=['2027-02-03 10:24:36','2027-02-03 10:24:39','2027-02-03 10:24:41','2027-02-03 10:24:42','2027-02-03 10:24:43','2027-02-03 10:24:44','2027-02-03 10:24:45','2027-02-03 10:24:46','2027-02-03 10:24:47','2027-02-03 10:24:48'];
let syncTimes=initialTimes.slice();
const connected=new Set(keys.slice(0,2));
const sourceFor=p=>venues[p.venue].schedule?'conference':p.venue;
const enabled=p=>connected.has(sourceFor(p));
const activeIndices=()=>keys.map((_,i)=>i).filter(i=>connected.has(keys[i]));
// Local-only preview. Pin stable sample IDs so refresh and size changes keep the order.
let pinned=[], draft=[], limit=5;
const available=()=>papers.filter(p=>enabled(p)&&current(p));
function sidebarMode(side){
  demo.hidden=side;
  el('sidebar-demo').hidden=!side;
  el('sidebar-mode').setAttribute('aria-pressed',String(side));
  el('desktop-mode').setAttribute('aria-pressed',String(!side));
  render();
}
function renderSidebar(){
  const rows=available();
  const chosen=pinned.length ? pinned.map(id=>rows.find(p=>p.id===id)).filter(Boolean) :
      [4,7,5,0,8,...rows.map(p=>p.id)].filter((id,i,ids)=>ids.indexOf(id)===i).map(id=>rows.find(p=>p.id===id)).filter(Boolean);
  el('nc-count').textContent='共 '+rows.length+' 篇';
  el('nc-medium').setAttribute('aria-pressed',String(limit===2));
  el('nc-large').setAttribute('aria-pressed',String(limit===5));
  el('nc-rows').innerHTML=chosen.slice(0,limit).map(p=>{
    const label=p.state==='pending'?'待定':states[p.state];
    const ref=(p.journal||venues[p.venue].name)+' · '+(1201+p.id)+' · 2026-'+(p.venue==='arr'?'10':'11')+'-'+(12+p.id);
    const score=p.journal?p.detail:'Average Rating <b>'+p.detail+'</b>'+(p.scores?' <span>Overall Assessment <b>'+p.scores+'</b></span>':'');
    return '<div class="nc-row"><div><small>'+ref+'</small><em class="'+p.state+'">'+label+'</em></div>'+
      '<strong>'+dot(p.role)+p.title+'</strong><div class="nc-score">'+score+'</div></div>';
  }).join('')||'<p>选择稿件</p>';
}
el('desktop-mode').onclick=()=>sidebarMode(false);
el('sidebar-mode').onclick=()=>sidebarMode(true);
el('nc-medium').onclick=()=>{limit=2;renderSidebar()};
el('nc-large').onclick=()=>{limit=5;renderSidebar()};
el('nc-all').onclick=()=>{
  filter='';selected=null;el('inventory').hidden=false;
  expanded=new Set(['conference',...Object.keys(venues)]);sidebarMode(false);list.scrollTop=0;
};
const choose=el('nc-picker');
function renderChoices(){
  el('nc-n').textContent=draft.length+' / 5';
  const rows=available(), ordered=[...draft.map(id=>papers[id]),...rows.filter(p=>!draft.includes(p.id))];
  el('nc-choices').innerHTML=ordered.map(p=>{
    const i=draft.indexOf(p.id);
    return '<div class="nc-choice"><label><input type="checkbox" value="'+p.id+'" '+(i>=0?'checked':draft.length>=5?'disabled':'')+'>'+
      '<span>'+p.title+'<small>'+(p.journal||venues[p.venue].name)+' · '+(1201+p.id)+'</small></span></label>'+
      (i<0?'':'<button data-up="'+i+'" aria-label="上移" '+(i===0?'disabled':'')+'>↑</button><button data-down="'+i+'" aria-label="下移" '+(i===draft.length-1?'disabled':'')+'>↓</button>')+'</div>';
  }).join('');
}
el('nc-edit').onclick=()=>{
  if(!available().length){sidebarMode(false);pickSources();return}
  draft=pinned.filter(id=>enabled(papers[id])&&current(papers[id]));
  renderChoices();choose.showModal();el('nc-choices').scrollTop=0;
};
el('nc-choices').onchange=({target:t})=>{
  const id=Number(t.value);
  draft=t.checked?[...draft,id].slice(0,5):draft.filter(x=>x!==id);
  renderChoices();
  choose.querySelector('input[value="'+id+'"]')?.focus();
};
el('nc-choices').onclick=({target:t})=>{
  if(!t.matches('button:enabled'))return;
  const i=Number(t.dataset.up??t.dataset.down), j=i+(t.hasAttribute('data-up')?-1:1);
  [draft[i],draft[j]]=[draft[j],draft[i]];
  renderChoices();choose.querySelector('input[value="'+draft[j]+'"]').focus();
};
el('nc-auto').onclick=()=>{draft=[];renderChoices()};
el('nc-cancel').onclick=()=>choose.close();
el('nc-save').onclick=()=>{pinned=draft.slice();choose.close();renderSidebar()};
const picker=el('demo-platforms');
function pickSources(){
  if (el("platform-picker").disabled) return;
  el('platform-options').innerHTML=keys.map((key,i)=>{
    const active=connected.has(key);
    const n=papers.filter(p=>current(p)&&sourceFor(p)===key).length;
    return '<label><input type="checkbox" value="'+key+'" '+(active?'checked':'')+'>'+sources[i]+
      '<small>'+n+' 篇'+(active?' · '+syncTimes[i].slice(-8):'')+'</small></label>';
  }).join('');
  picker.showModal();
}
el('platform-picker').onclick=pickSources;
picker.onchange=({target})=>{
  const key=target.value;
  if (target.checked) {connected.add(key); expanded.add(key)}
  else {connected.delete(key); expanded.delete(key)}
  filter=''; selected=null;
  el('stamp').textContent='';
  render();
  const row=el('row-'+key);
  if (row && !compact()) reveal(row);
  const label=target.nextElementSibling;
  label.textContent=label.textContent.split(' · ')[0]+(target.checked?' · '+syncTimes[keys.indexOf(key)].slice(-8):'');
};
picker.onclick=e=>{
  const r=picker.getBoundingClientRect();
  if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom) picker.close();
};
function moreSources(ids){
  return ids.length>2?'<button class="more-sources" aria-label="投稿平台 +'+(ids.length-2)+'">+'+(ids.length-2)+'</button>':'';
}
const refreshDetails=document.createElement('dialog');
refreshDetails.id='demo-refresh-details';
refreshDetails.setAttribute('aria-labelledby','refresh-heading');
document.body.append(refreshDetails);
let retryExample;
refreshDetails.onclose=()=>clearTimeout(retryExample);
function showRefreshDetails(){
  refreshDetails.innerHTML='<h3 id="refresh-heading">刷新详情</h3>'+
    activeIndices().map(i=>'<div><b>'+sources[i]+'</b><time>'+syncTimes[i]+'</time></div>').join('')+
    '<p role="status"></p><button id="demo-retry" type="button">模拟网络异常</button>'+
    '<button type="button" id="close-refresh">关闭详情</button>';
  const example=el('demo-retry'), line=refreshDetails.querySelector('p');
  example.onclick=()=>{
    example.disabled=true;
    line.textContent='网络异常 · 1 分钟后自动重试（演示已加速）';
    line.classList.remove('success');
    retryExample=setTimeout(()=>{
      line.textContent='重试成功';
      line.classList.add('success');
      example.disabled=false;
    },2800);
  };
  el('close-refresh').onclick=()=>refreshDetails.close();
  refreshDetails.showModal();
}
function showTimes(){
  const ids=activeIndices();
  el('sync-times').innerHTML=ids.slice(0,2).map((i,j)=>'<div><button type="button" class="show-refresh" aria-haspopup="dialog" title="刷新详情">'+sources[i]+' <time>'+
    syncTimes[i].slice(-8)+'</time> ›</button>'+(j===1?moreSources(ids):'')+'</div>').join('');
}
const shortRoles = {first:'一作',second:'二作',corresponding:'通讯',last:'尾作'};
function miniSource(rows, i) {
  const group=rows.filter(p=>sourceFor(p)===keys[i]);
  const names=new Map();
  for(const p of group) {
    const name=p.journal ? p.journal.replace(/^IEEE /,'').replace('Pattern Recognition','PR').replace('Image and Vision Computing','IVC') :
      p.venue==='arr'?'ARR 2026.10':venues[p.venue].name;
    names.set(name,(names.get(name)||0)+1);
  }
  const ratings=keys[i]==='conference'||keys[i]==='cmt';
  const progress=ratings?'有评分':keys[i]==='elsevier'?'有审回':'审稿中';
  const n=group.filter(p=>ratings?/\d/.test(p.detail):i!==2?p.detail==='Under Review':p.reviewsCompleted>0).length;
  const busy=el('refresh').disabled&&!demo.classList.contains('checking');
  const line=[...names].sort(([a,u],[b,v])=>v-u||a.localeCompare(b)).map(([name,n])=>
    '<span>'+name+' <b class="quantity">×'+n+'</b></span>').join('<i aria-hidden="true">·</i>');
  return '<section class="mini-source"><div><strong>'+sources[i]+' <b>'+group.length+'</b></strong><span>'+progress+' '+n+
    '</span><small title="'+syncTimes[i]+'">'+(busy?'刷新中':'正常')+' '+syncTimes[i].slice(5).replace('-','/')+
    '</small></div><div class="mini-counts">'+(line||'暂无匹配稿件')+'</div></section>';
}
function overview(records) {
  const rows=records.filter(matches);
  const pending=count(rows,'pending'), accepted=count(rows,'accepted');
  demo.classList.toggle('is-mini',compact());
  el('compact-title').textContent=compact()?rows.length+' 篇':'PaperDeck';
  el('mini').hidden=!compact();
  el('mini-totals').hidden=!compact();
  el('mini-totals').innerHTML='<span>在投 '+pending+'</span><span>录用 '+accepted+'</span>';
  if (!compact()) { el('mini').replaceChildren(); showTimes(); return }
  const chips=Object.entries(shortRoles).map(([key,label])=>
    makeFilter(key,dot(key)+label+' '+count(records,key),roles[key])).join('');
  el('mini').innerHTML='<div class="meter"><span></span><span></span></div>'+
    '<div class="legend" role="group" aria-label="按作者身份筛选">'+chips+'</div>'+
    activeIndices().slice(0,2).map(i=>miniSource(rows,i)).join('')+moreSources(activeIndices());
  const meter=el('mini').querySelector('.meter');
  meter.firstElementChild.style.flex=pending;
  meter.lastElementChild.style.flex=accepted;
  showTimes();
}
function render() {
  renderSidebar();
  const active = document.activeElement;
  const focus = active?.hasAttribute('data-filter') ? '[data-filter="'+active.dataset.filter+'"]' :
    active?.id && list.contains(active) ? '#'+active.id : null;
  const scroll = list.scrollTop;
  const records=papers.filter(enabled).filter(current);
  overview(records);
  const visible = papers.filter(enabled).filter(matches).filter(p=>!hiddenHistory.has(p.id));
  const groups = Object.keys(venues).filter(key => visible.some(p=>p.venue===key));
  const hasConference = groups.some(key=>venues[key].schedule);
  const all = groups.length>0 && !compact() && groups.every(isOpen) && (!hasConference || isOpen('conference'));
  el('compact').setAttribute('aria-expanded', String(!compact()));
  el('compact').setAttribute('aria-label', compact() ? '最大化，恢复论文表格' : '最小化，显示缩略总览');
  el('expand').textContent = all ? '全部收起' : '全部展开';
  el('expand').setAttribute('aria-expanded',String(all));
  demo.querySelector('.summary').innerHTML = makeFilter('', '共 '+records.length+' 篇') +
    Object.entries(states).filter(([key])=>key==='pending'||key==='accepted').map(([key,label]) => makeFilter(key,count(records,key)+' '+label,label)).join('');
  const historyRows=visible.filter(p=>!current(p));
  if(historyRows.length){
    const action=document.createElement('button');
    action.id='history-cleanup';
    action.title='清理无效稿件';
    action.setAttribute('aria-label',action.title+' · '+historyRows.length);
    action.setAttribute('aria-haspopup','dialog');
    action.innerHTML='<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7"/></svg>'+historyRows.length;
    action.onclick=()=>{if(!el('refresh').disabled)cleanupHistory(historyRows)};
    demo.querySelector('.summary').append(action);
  }
  el('inventory').querySelector('.legend').innerHTML = Object.entries(roles).map(([key,label]) =>
    makeFilter(key,dot(key)+label+' '+count(records,key)+' 篇',label)).join('');
  const groupLabel = (name, n) => `<span>${name==='OpenReview'||name===venues.cmt.platform?'会议':'期刊'}投稿</span><small>${name}</small><b>${n} 篇</b>`;
  let conference = '', otherConferences = '', journal = '', total = 0;
  for (const key of groups) {
    const rows = visible.filter(p=>p.venue===key);
    const {name,schedule} = venues[key];
    const activeRows=rows.filter(current);
    const head=(schedule || key==='cmt') ? '<div class="peer detail-head"><span>编号</span><span>论文标题</span><span class="score">Average Rating'+(key==='arr'?'<small>Overall Assessment</small>':'')+'</span><span>状态</span></div>' :
      '<div class="editorial detail-head"><span>论文标题 / <span class="journal-name">期刊 / </span>编号</span><span>投稿状态</span></div>';
    const body=head+rows.map(paperRow).join('');
    if (key==='cmt') {
      otherConferences += section(key,groupLabel(venues.cmt.platform,activeRows.length),
        '<div class="data labels"><span>'+name+'</span></div>'+body,'group');
    } else if (!schedule) {
      journal += section(key,groupLabel(name,activeRows.length),body,'group');
    } else {
      total += activeRows.length;
      const cells = [name,activeRows.length,count(rows,'pending'),count(rows,'accepted')];
      const subtitle='<small class="schedule" title="'+schedule+'" aria-label="'+schedule+'"><span>'+schedule+'</span><span>'+venues[key].brief+'</span></small>';
      conference += section(key,cells.map(c=>'<span>'+c+'</span>').join('')+subtitle,body,'data');
    }
  }
  if (conference) conference = section('conference',groupLabel('OpenReview',total),
    '<div class="data labels"><span>会议 · AoE</span><span>稿件</span><span>在投</span><span>录用</span></div>'+conference,'group');
  const filterNote = filter ? `<button class="clear" data-filter="">${states[filter] || roles[filter]} · ${visible.length} 篇　清除筛选 ×</button>` : '';
  list.innerHTML = filterNote + conference + otherConferences + journal + (!connected.size?'<button class="more-sources">＋ 投稿平台</button>':'');
  el('expand').disabled=!connected.size;
  if (!el('check-update').disabled) el('refresh').disabled=!connected.size;
  list.scrollTop = scroll;
  const hint = !el('sidebar-demo').hidden ? '选择稿件' : compact() ? '点击左上角还原' :
    list.scrollHeight > list.clientHeight ? '滚动查看投稿' :
    groups.some(k=>isOpen(k) && (!venues[k].schedule || isOpen('conference'))) ? '点击论文查看详情' : '点击分组或数字';
  document.querySelector('.caption').textContent = '功能演示 · '+hint+' · 示例数据';
  if (focus) (compact()?el('mini'):el('inventory')).querySelector(focus)?.focus({preventScroll:true});
}

// Scroll only inside the widget. Opening a row must not move the page.
function reveal(node) {
  if (!node) return;
  const box = node.getBoundingClientRect(), frame = list.getBoundingClientRect();
  const offset = box.top-frame.top;
  if (offset < 0 || box.height >= list.clientHeight) list.scrollTop += offset;
  else if (box.bottom>frame.bottom) list.scrollTop += box.bottom-frame.bottom;
}

demo.addEventListener('click', event => {
  const button = event.target.closest('button');
  if (!button || button.disabled) return;
  if(button.classList.contains('show-refresh')) return showRefreshDetails();
  if(button.classList.contains('more-sources')) return pickSources();
  const {section:key, paper, filter:choice} = button.dataset;
  if (choice !== undefined) {
    filter = choice===filter ? '' : choice;
    expanded = new Set(['conference',...Object.keys(venues)]);
    selected = null;
    render();
    list.scrollTop = 0;
  } else if (key) {
    if (isOpen(key)) expanded.delete(key);
    else expanded.add(key);
    render();
    if (isOpen(key)) reveal(el('row-'+key).parentElement);
  } else if (paper !== undefined) {
    selected = selected===Number(paper) ? null : Number(paper);
    render();
    reveal(el('paper-'+paper).parentElement);
  }
});
el('compact').onclick = () => {
  el('inventory').hidden = !compact();
  render();
};
el('expand').onclick = () => {
  const open = el('expand').getAttribute('aria-expanded')!=='true';
  el('inventory').hidden = false;
  expanded = new Set(open ? ['conference',...Object.keys(venues)] : []);
  selected = null;
  render();
  list.scrollTop = 0;
};

let timer, step = 0;
const checkUpdate = el('check-update');
checkUpdate.onclick = () => {
  el('platform-picker').disabled = checkUpdate.disabled = el('refresh').disabled = true;
  checkUpdate.textContent = '检查中…';
  demo.classList.add('checking');
  el('stamp').textContent = '正在模拟检查更新…';
  timer = setTimeout(() => {
    el('platform-picker').disabled = checkUpdate.disabled = false;
    el('refresh').disabled = !connected.size;
    demo.classList.remove('checking');
    checkUpdate.textContent = '检查更新';
    el('stamp').textContent = '模拟检查 · v'+release.version+' 已是最新版';
  }, 800);
};
let alertTimer;
function previewAlert(message) {
  const alert = el('demo-alert');
  clearTimeout(alertTimer);
  alert.hidden = !message;
  if (!message) return;
  alert.querySelector('span').textContent = message;
  alertTimer = setTimeout(() => { alert.hidden = true; }, 2800);
}
const updates = [
  [0, 'accepted',venues.cvpr.name+' 新录用 1 篇'],
  [9, 'pending','IEEE TMM 进入外审','Under Review'],
  [5, 'accepted',venues.arr.name+' 新录用 1 篇'],
  [14,'pending','Springer Nature 进入外审','Under Review'],
  [10,'accepted','Elsevier 新录用 1 篇','Accepted'],
  [15,'accepted',venues.cmt.name+' 新录用 1 篇'],
  [16,'accepted','Taylor & Francis 新录用 1 篇','Accepted'],
  [17,'pending','Wiley 进入外审','Under Review'],
  [18,'pending','Frontiers 进入外审','Under Review'],
  [19,'pending','BMJ 进入外审','Under Review'],
  [20,'accepted','ScholarOne · Heart 新录用 1 篇','Accepted']
];
el('refresh').onclick = () => {
  previewAlert('');
  el('platform-picker').disabled = checkUpdate.disabled = el('refresh').disabled = true;
  el('stamp').textContent = '正在刷新示例投稿…';
  overview(papers.filter(enabled).filter(current));
  timer = setTimeout(() => {
    while(step<updates.length && !enabled(papers[updates[step][0]])) step++;
    for(const id of hiddenHistory)if(!skippedHistory.has(id))hiddenHistory.delete(id);
    const update = updates[step++];
    let message = '已恢复初始示例';
    if (update) {
      const [id,state,text,detail] = update;
      papers[id].state = state;
      if (detail) papers[id].detail = detail;
      if(papers[id].venue==='elsevier' && state==='accepted') papers[id].reviewsCompleted=2;
      message = text;
    } else {
      papers = initialPapers();
      step = 0;
    }
    el('platform-picker').disabled = checkUpdate.disabled = false;
    el('refresh').disabled = !connected.size;
    const time=new Date([...syncTimes].sort().pop().replace(' ','T')+'+08:00');
    time.setUTCMinutes(time.getUTCMinutes()+1);
    syncTimes=sources.map((_,i)=>!connected.has(keys[i])?syncTimes[i]:new Date(time.getTime()+8*3600000-(sources.length-1-i)*1000).toISOString().slice(0,19).replace('T',' '));
    el('stamp').textContent = message;
    if (update) previewAlert(message);
    render();
  },850);
};
el('reset').onclick = () => {
  previewAlert('');
  clearTimeout(timer);
  hiddenHistory.clear(); skippedHistory.clear();
  pinned=[]; limit=5;
  connected.clear(); keys.slice(0,2).forEach(k=>connected.add(k));
  step = 0;
  papers = initialPapers();
  el('platform-picker').disabled = checkUpdate.disabled = false;
    el('refresh').disabled = !connected.size;
  demo.classList.remove('checking');
  checkUpdate.textContent = '检查更新';
  el('inventory').hidden = false;
  filter = '';
  selected = null;
  expanded = new Set(['conference','arr']);
  syncTimes=initialTimes.slice();
  el('stamp').textContent = '已重置';
  render();
  list.scrollTop = 0;
};
render();

// This tour is a simulation. It never changes device settings or receives credentials.
const installGuide = (() => {
  const tour = el('walkthrough'), stage = tour.querySelector('.tour-stage');
  const track = tour.querySelector('.tour-track');
  const next = el('tour-next'), back = el('tour-back'), skip = el('tour-skip');
  const dialog = tour.querySelector('.mock-confirm'), refresh = el('try-refresh');
  const title = el('guide-title'), brief = el('tour-brief');
  const mac = {title:title.textContent, brief:brief.textContent,
    steps:[...el('tour-steps').children], scenes:[...stage.querySelectorAll('.tour-scene')]};
  const icon = '<img src="/mark.svg" width="36" height="36" alt="">';
  const action = (label,content=label) => '<button type="button" class="guide-action" aria-label="模拟点击'+label+'">'+content+'<i class="pointer" aria-hidden="true"></i></button>';
  const brand = '<div class="guide-brand">'+icon+'<strong>PaperDeck</strong></div>';
  const archive = '<span class="archive-icon" aria-hidden="true">ZIP</span>';
  const login = '<div class="guide-panel login-panel">'+brand+'<div class="mock-field author-field">请填写你的名字</div>'+
    '<div class="account-row">OpenReview<span>设置</span></div><div class="account-row">IEEE<span>设置</span></div>'+
    '<div class="login-action">'+action('保存并登录')+'</div></div>';
  const examples = {
    windows:{
      title:'在 Windows 上运行 PaperDeck',
      brief:'下载 ZIP，完整解压到一个文件夹，再双击 PaperDeck.exe。保留同一目录下的 DLL 和 assets 文件夹。',
      steps:[
        ['解压整个文件夹','在「下载」中找到 PaperDeck 的 ZIP 文件，右键点「全部提取」，选择保存位置并确认。','请先解压，再运行程序。',
          '<div class="guide-panel explorer"><div class="explorer-path">文件资源管理器　 ›　 下载</div><div class="file-list"><div>'+archive+'PaperDeck.zip</div><div class="extract">'+action('全部提取','全部提取…')+'</div></div></div>'],
        ['双击 PaperDeck.exe','打开解压后的文件夹，找到带有小猫图标的 PaperDeck.exe。','运行需要 .NET Framework 4.8 和 Microsoft Edge WebView2。若出现安全警告，请先核实文件来源。',
          '<div class="guide-panel explorer"><div class="explorer-path">下载　 ›　 PaperDeck</div><div class="file-list"><div><i class="folder-icon"></i>assets</div>'+action('PaperDeck.exe',icon+'PaperDeck.exe')+'<div><i class="dll-icon"></i>WebView2Loader.dll</div></div></div>'],
        ['填写姓名并连接账号','首次打开时填写论文署名，点「保存姓名」。点「···」选择平台，设置 App 密码，填写账号后点「保存并登录」。','以后点右上角的「···」可修改姓名，多个名字用逗号分隔。',login]
      ]
    },
    android:{
      title:'把 PaperDeck 装到 Android',
      brief:'在安卓设备上下载 APK，从下载列表打开文件，按系统提示安装。不同设备的提示可能略有差异。',
      steps:[
        ['打开下载的 APK','在浏览器的下载记录或文件管理器的「下载」中，找到并轻点 PaperDeck 的 APK。','请确认文件来自 PaperDeck 官网。',
          '<div class="guide-panel android-files"><div class="device-header">下载</div><div class="file-date">今天</div>'+action('下载的 APK',icon+'<span>PaperDeck.apk<small>下载完成</small></span>')+'</div>'],
        ['按系统提示安装','若系统询问安装来源，请先核对来源与应用名称，确认可信后再点「安装」。','若提示存在风险或设备策略禁止安装，请停止。',
          '<div class="guide-panel android-install">'+brand+'<p>要安装此应用吗？</p><div class="install-choice"><span>取消</span>'+action('安装')+'</div></div>'],
        ['填写姓名并连接账号','首次打开时填写论文署名，点「保存姓名」。点「···」选择平台，设置 App 密码，填写账号后点「保存并登录」。','以后点右上角的「···」可修改姓名，多个名字用逗号分隔。',login]
      ]
    }
  };
  let current, active=0, markers=[], refreshTimer;
  function buildGuide(spec) {
    const steps=[], scenes=[];
    for(const [heading,body,tip,markup] of spec.steps){
      const li=document.createElement('li');
      for(const [name,text] of [['strong',heading],['p',body],['p',tip]]){
        const part=document.createElement(name);part.textContent=text;li.append(part);
      }
      const scene=document.createElement('div');
      scene.className='tour-scene';scene.innerHTML=markup;
      li.hidden=scene.hidden=true;
      el('tour-steps').append(li);stage.insertBefore(scene,stage.querySelector('.illustration-label'));
      steps.push(li);scenes.push(scene);
    }
    return {...spec,steps,scenes};
  }
  const guides={mac};
  function select(os) {
    if(current) {
      current.steps[active].hidden=true;
      current.scenes[active].hidden=true;
    }
    current=guides[os] ||= buildGuide(examples[os]);
    title.textContent=current.title;
    brief.textContent=current.brief;
    tour.dataset.platform=os;
    track.replaceChildren();
    markers=current.steps.map((node,i)=>{
      const mark=document.createElement('button');
      mark.title='第 '+(i+1)+' 步 · '+node.querySelector('strong').textContent;
      mark.setAttribute('aria-label',mark.title);
      mark.onclick=()=>show(i);
      track.append(mark);
      return mark;
    });
    active=0;render();
  }
  function render() {
    clearTimeout(refreshTimer);
    refresh.disabled=false;
    el('tour-result').textContent='共 12 篇 · 点击右上角刷新';
    dialog.hidden=true;
    el('try-open').disabled=false;
    el('tour-count').textContent='第 '+(active+1)+' 步 / 共 '+current.steps.length+' 步';
    current.steps.forEach((node,i)=>{
      node.hidden=current.scenes[i].hidden=i!==active;
      markers[i].classList.toggle('seen',i<active);
      if(active===i)markers[i].setAttribute('aria-current','step');
      else markers[i].removeAttribute('aria-current');
    });
    const completed=current.scenes[active].querySelector('.guide-action:disabled');
    if(completed){
      completed.innerHTML=completed.dataset.initial;
      completed.disabled=false;
    }
    back.hidden=active===0;
    const end=active===current.steps.length-1;
    skip.hidden=end;
    next.textContent=end?'重新演示 ↻':'下一步';
    next.classList.toggle('last',end);
  }
  function show(i,scroll=true) {
    const focus=document.activeElement;
    active=Math.max(0,Math.min(current.steps.length-1,i));
    render();
    if(focus?.closest('[hidden]')) next.focus({preventScroll:true});
    if(scroll && (tour.getBoundingClientRect().top<0 || next.getBoundingClientRect().bottom>innerHeight)){
      tour.scrollIntoView({block:tour.offsetHeight>innerHeight?'end':'center'});
    }
  }
  function start(i) {
    if(location.hash==='#questions')location.hash='install';
    show(i,false);
    el('install').scrollIntoView({block:'start'});
    next.focus({preventScroll:true});
  }
  back.onclick=()=>show(active-1);
  next.onclick=()=>show((active+1)%current.steps.length);
  skip.onclick=()=>show(current.steps.length-1);
  tour.addEventListener('keydown',e=>{
    if(e.altKey||e.metaKey||e.ctrlKey||e.shiftKey||!['ArrowLeft','ArrowRight'].includes(e.key))return;
    e.preventDefault();
    show(active+(e.key==='ArrowRight'?1:-1));
    markers[active].focus({preventScroll:true});
  });
  stage.addEventListener('click',e=>{
    const button=e.target.closest('.guide-action');
    if(!button)return;
    if(active<current.steps.length-1)show(active+1);
    else {
      button.dataset.initial=button.innerHTML;
      button.textContent='已连接 ✓';
      button.disabled=true;
      next.focus({preventScroll:true});
    }
  });
  el('try-open').onclick=()=>{
    el('try-open').disabled=true;
    dialog.hidden=false;
    el('confirm-open').focus({preventScroll:true});
  };
  el('confirm-open').onclick=()=>show(2);
  refresh.onclick=()=>{
    refresh.disabled=true;
    el('tour-result').textContent='正在刷新示例投稿…';
    refreshTimer=setTimeout(()=>{
      refresh.disabled=false;el('tour-result').textContent='已更新 · '+now();
    },800);
  };
  document.querySelectorAll('[data-go]').forEach(link=>{
    link.onclick=e=>{
      if(e.metaKey||e.ctrlKey||e.shiftKey||e.altKey)return;
      e.preventDefault();
      const i=Number(link.dataset.go);
      if(tour.contains(link))show(i);else start(i);
    };
  });
  document.querySelectorAll('.mac-download').forEach(link=>{
    link.addEventListener('click',e=>{
      const os=document.body.dataset.os;
      if(!['mac','windows','android'].includes(os)||e.defaultPrevented||e.metaKey||e.ctrlKey||e.shiftKey||e.altKey)return;
      setTimeout(()=>{if(document.body.dataset.os===os)start(0);},0);
    });
  });
  tour.classList.add('interactive');
  tour.querySelectorAll('.tour-stage,.tour-top,.tour-actions,.tour-track').forEach(node=>node.hidden=false);
  select('mac');
  return {select};
})();


// Start each short illustration when the installation section is actually visible.
if ('IntersectionObserver' in window) {
  const stage = el('walkthrough').querySelector('.tour-stage');
  stage.classList.add('offscreen');
  const observer = new IntersectionObserver(entries => {
    stage.classList.toggle('offscreen', !entries[0].isIntersecting);
  }, {threshold:0.25});
  observer.observe(stage);
}


// Native hash navigation also works without JavaScript and with browser history.
(() => {
  const title = document.title;
  const questions = document.querySelector('.faq-link');
  function syncNavigation() {
    const active = location.hash === '#questions';
    document.title = active ? 'F&Q · PaperDeck' : title;
    if (active) questions.setAttribute('aria-current','page');
    else questions.removeAttribute('aria-current');
  }
  window.addEventListener('hashchange', syncNavigation);
  syncNavigation();
})();

// The unpacked desktop preview always remains a Mac demo.
(() => {
  const picker = el('platforms');
  const links = [...document.querySelectorAll('.mac-download')];
  const macHref = links[0].dataset.macUrl;
  const initial = links.map(a=>a.cloneNode(true));
  const profiles = {
    mac:{...release,url:macHref,name:'macOS 15+',label:'Mac',hint:'Apple 芯片与 Intel 通用 · ZIP'},
    windows:{...packages.windows,name:'Windows 10 / 11',label:'Windows',hint:'x64 · 便携版 ZIP'},
    android:{...packages.android,name:'Android 8.0+',label:'Android',hint:'通用安装包 · APK'}
  };
  const detected=detectPlatform(navigator);
  function choose(os){
    if(!Object.prototype.hasOwnProperty.call(profiles,os))os='';
    el('choose-guide').hidden=!!os;
    el('device-guide').hidden=!os;
    if(!os){
      document.body.dataset.os='unknown';
      for(const a of links){a.href='#platforms';a.removeAttribute('download');a.setAttribute('aria-label','选择下载平台');}
      links[1].textContent='选择平台';
      document.querySelector('.intro .hint').textContent='请选择要下载的版本。';
      return;
    }
    const p=profiles[os],mac=os==='mac';
    document.body.dataset.os=os;
    picker.querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.device===os)));
    el('system-name').textContent=p.name;
    document.querySelector('.platform b').textContent='v'+p.version+' Beta';
    const hint=p.hint+' · '+(p.bytes/1e6).toFixed(2)+' MB';
    document.querySelector('.intro .hint').textContent=hint;
    document.querySelector('.open-help').hidden=!mac;
    installGuide.select(os);
    links.forEach((a,i)=>{
      a.href=p.url;a.setAttribute('download','');
      a.replaceChildren(...initial[i].cloneNode(true).childNodes);
      a.setAttribute('aria-label','Download · '+p.label);
    });
  }
  picker.hidden=false;
  picker.querySelectorAll('button').forEach(b=>b.onclick=()=>choose(b.dataset.device));
  document.querySelectorAll('[data-go]').forEach(a=>a.addEventListener('click',()=>choose('mac'),true));
  const param=(new URLSearchParams(location.search).get('platform')||'').toLowerCase();
  choose(Object.prototype.hasOwnProperty.call(profiles,param)?param:detected);
})();

// Select locally, including iPads that ask for desktop sites. Never assume an unknown OS is a Mac.
function detectPlatform(device){
  const hints=String(device.userAgentData?.platform||'').toLowerCase();
  const ua=device.userAgent||'', platform=device.platform||'';
  if(hints==='android'||/Android/i.test(ua))return 'android';
  if(hints==='ios'||/iPhone|iPad|iPod/i.test(ua+' '+platform))return 'ios';
  if(hints==='windows'||/Windows NT|Win64|Win32|WinARM/i.test(ua+' '+platform))return 'windows';
  if(hints==='macos'||/Macintosh|MacIntel|MacPPC|Mac OS X/i.test(ua+' '+platform)){
    return device.maxTouchPoints>1?'ios':'mac';
  }
  return '';
}
