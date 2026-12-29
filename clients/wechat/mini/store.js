const Deck=require('./model');
const key='paperdeck.v1';
function parse(text){
  if(!text || typeof text!=='string' || text.length>850000)throw Error('请使用 850 KB 以内的 JSON 备份');
  let data;
  try{data=JSON.parse(text)}catch{throw Error('不是有效的 JSON 文件')}
  if(!data || data.version!==1 || !Array.isArray(data.papers))throw Error('请选择 PaperDeck 导出的备份');
  const papers=Deck.merge([],data.papers);
  if(!papers.length || papers.length>1000)throw Error('仅支持 1 至 1000 条投稿');
  return {version:1,papers,author:typeof data.author==='string'?data.author.slice(0,260):'',
    conferenceZone:Deck.zoneID(data.conferenceZone)};
}
// Version 1 backups have no reliable revision. Compare records before replacing local decisions.
function preview(old,text){
  const next=parse(text),changes=[];
  const existing=new Map(old.papers.map(p=>[p.id,p]));
  let added=0;
  for(const row of next.papers){
    const prev=existing.get(row.id);
    if(!prev){added++;continue}
    if(prev.note)row.note=prev.note;
    if(prev.transferMode&&!row.transferMode){
      row.transferMode=prev.transferMode;row.transferIDs=prev.transferIDs;
    }
    if(typeof prev.correspondenceOverride==='boolean')row.correspondenceOverride=prev.correspondenceOverride;
    // A local override may have been appended after the other fields.
    const keys=new Set([...Object.keys(prev),...Object.keys(row)]);
    if([...keys].every(k=>prev[k]===row[k] || JSON.stringify(prev[k])===JSON.stringify(row[k])))continue;
    const reasons=[];
    const stateChanged=row.status!==prev.status;
    if(stateChanged)reasons.push(Deck.states[prev.status]+' → '+Deck.states[row.status]);
    if(!!prev.superseded!==!!row.superseded)reasons.push(row.superseded?'移至历史':'旧稿恢复');
    const retitled=Deck.norm(prev.title)!==Deck.norm(row.title);
    if(retitled)reasons.push('标题不同');
    const scoreKeys=['rating','assessment','score'];
    const lostScore=scoreKeys.some(k=>prev[k]&&!row[k]);
    if(lostScore)reasons.push('缺少原有评分');
    else if(scoreKeys.some(k=>prev[k]!==row[k])){
      const show=r=>[r.rating,r.assessment&&'OA '+r.assessment].filter(Boolean).join(' / ')||r.score||'—';
      reasons.push('评分 '+show(prev)+' → '+show(row));
    }
    const protect=(stateChanged&&prev.status!=='pending')||!!(prev.superseded&&!row.superseded)||lostScore||retitled;
    changes.push({id:row.id,title:row.title,venue:row.venue,reason:reasons.join(' · ')||'资料变更',protect,selected:!protect});
  }
  changes.sort((a,b)=>Number(b.protect)-Number(a.protect));
  if(old.papers.length){
    next.author=old.author||next.author;
    next.conferenceZone=old.conferenceZone;
  }
  return {next,added,changes};
}
function resolve(old,plan){
  const skipped=new Set(plan.changes.filter(c=>!c.selected).map(c=>c.id));
  const incoming=plan.next.papers.filter(row=>!skipped.has(row.id));
  return {...plan.next,papers:Deck.merge(old.papers,incoming),imported:Date.now()};
}
function merge(old,text){return resolve(old,preview(old,text))}
function commit(next){
  const json=JSON.stringify(next);
  if(next.papers.length>1000 || encodeURIComponent(json).replace(/%[A-F0-9]{2}/g,'x').length>850000)
    throw Error('备份过大，原记录已保留');
  try{wx.setStorageSync(key,json)}catch{throw Error('本机存储空间不足，原记录已保留')}
}
function load(){
  const text=wx.getStorageSync(key);
  if(!text)return {version:1,author:'',conferenceZone:'AoE',papers:[]};
  const data=parse(text);
  data.imported=Number(JSON.parse(text).imported)||0;
  return data;
}
function dates(p,zone){
  try{
    const d=Deck.conference(p,zone);
    return d?'Rebuttal '+d.rebuttal+' | Notification '+d.notification+' · '+d.zone:'';
  }catch{return '当前设备不支持日期换算，请在电脑端查看日程'}
}
function present(db,params){
  const papers=Deck.describe(db.papers,db.author).reverse(),active=papers.filter(r=>r.active);
  const roles=Deck.roles.map(name=>({name,n:active.filter(p=>p.authorRoles.includes(name)).length}));
  const scoped=params.role?active.filter(p=>p.authorRoles.includes(params.role)):active;
  const sets=[scoped,scoped.filter(p=>p.status==='pending'),scoped.filter(p=>p.status==='accepted'),papers.filter(p=>!p.active)];
  const counts=['在投与录用','待定','录用','历史'].map((name,i)=>({name,n:sets[i].length}));
  const byVenue=new Map(),q=Deck.norm(params.search);
  for(const p of sets[params.filter]){
    if(q&&![p.title,p.venue,p.number,p.source,p.note].some(x=>Deck.norm(x).includes(q)))continue;
    const key=p.source+' · '+p.venue;
    if(!byVenue.has(key))byVenue.set(key,{key,source:p.source,venue:p.venue,dates:dates(p,db.conferenceZone),rows:[]});
    const group=byVenue.get(key);
    const details=[p.number,p.detail,p.rating?'Average Rating '+Deck.points(p,p.rating):'',
      p.assessment?'Overall Assessment '+Deck.points(p,p.assessment):'',!p.rating&&!p.assessment?p.score:'',
      p.source==='Elsevier'?['提交日期 '+(p.date||'—'),'更新时间 '+(p.statusUpdatedOn||'—'),
        '评审完成 '+(p.reviewsCompleted??'—'),'接受评审邀请 '+(p.reviewsAccepted??'—'),
        '发出评审邀请 '+(p.reviewsInvited??'—')].join(' · '):p.date,p.authorRoles.join('、'),p.note].filter(Boolean).join(' · ');
    group.rows.push({id:p.id,title:p.title,details,status:!p.active&&['pending','accepted'].includes(p.status)?'旧稿':Deck.states[p.status]});
  }
  const groups=[...byVenue.values()].map(g=>{
    const open=!params.compact&&!params.folds.has(g.key),n=g.rows.length;
    const pending=g.rows.filter(r=>r.status===Deck.states.pending).length;
    const summary=params.filter===3?n+' 条历史':'待定 '+pending+' · 录用 '+(n-pending);
    return {...g,n,summary,open,rows:open?g.rows:[]};
  });
  return {counts,roles,groups,hasPapers:papers.length>0,allOpen:groups.length>0&&groups.every(g=>g.open)};
}
module.exports={Deck,key,load,commit,preview,resolve,merge,present};
