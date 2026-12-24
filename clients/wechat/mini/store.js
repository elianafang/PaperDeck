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
function merge(old,text){
  const next=parse(text);
  if(old.papers.length){
    const edits=new Map(old.papers.map(r=>[r.id,r]));
    for(const row of next.papers){
      const prev=edits.get(row.id);
      if(!prev)continue;
      if(prev.note)row.note=prev.note;
      if(typeof prev.correspondenceOverride==='boolean')row.correspondenceOverride=prev.correspondenceOverride;
    }
    next.papers=Deck.merge(old.papers,next.papers);
    next.author=old.author||next.author;
    next.conferenceZone=old.conferenceZone;
  }
  next.imported=Date.now();
  return next;
}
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
      p.date,p.authorRoles.join('、'),p.note].filter(Boolean).join(' · ');
    group.rows.push({id:p.id,title:p.title,details,status:!p.active&&['pending','accepted'].includes(p.status)?'旧稿':Deck.states[p.status]});
  }
  const groups=[...byVenue.values()].map(g=>{
    const open=!params.compact&&!params.folds.has(g.key),n=g.rows.length;
    return {...g,n,open,rows:open?g.rows:[]};
  });
  return {counts,roles,groups,hasPapers:papers.length>0,allOpen:groups.length>0&&groups.every(g=>g.open)};
}
module.exports={Deck,key,load,commit,merge,present};
