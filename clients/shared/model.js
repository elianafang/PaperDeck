'use strict';
const Deck = (() => {
  const roles = ['第一作者','第二作者','通讯作者','尾作者'];
  // Older manual records do not say which of the two green roles applied.
  const legacyRole = '通讯或尾作者';
  const states = {pending:'待定',accepted:'录用',rejected:'拒稿',withdrawn:'撤稿'};
  const sources = ['OpenReview','IEEE','Elsevier','其他'];
  const text = (s,n=500) => ['string','number'].includes(typeof s) ? String(s).trim().slice(0,n) : '';
  const norm = s => text(s).normalize('NFKC').toLowerCase().replace(/\s+/g,'');
  const names = a => Array.isArray(a) ? a.slice(0,300).map(n=>text(n,120)) : [];
  // Mirror SubmissionIndex.titleKey. A placeholder title never identifies an attempt.
  function titleKey(title){
    const key=norm(title).replace(/[^\p{L}\p{M}\p{N}\p{S}#]/gu,'');
    return ['untitled','unknown','na','notavailable','暂无标题','无标题'].includes(key)?'':key;
  }
  function correction(p){
    const ids=p.transferIDs;
    if(!['current','separate'].includes(p.transferMode)||!Array.isArray(ids)||ids.length<2||ids.length>5000||
       !ids.includes(p.id)||ids.some(id=>typeof id!=='string'||!id||id.length>800)||new Set(ids).size!==ids.length)return {};
    return {transferMode:p.transferMode,transferIDs:ids.slice()};
  }
  function clean(p) {
    if(!p || !text(p.title) || !text(p.venue) || !sources.includes(p.source) ||
        !Object.keys(states).includes(p.status) || !text(p.id,800)) throw Error('稿件资料不完整，请检查备份格式。');
    return {...correction(p),...(p.superseded===true&&p.computedHistory!==true?{superseded:true}:{}),...(typeof p.correspondenceOverride==="boolean"?{correspondenceOverride:p.correspondenceOverride}:{}),id:text(p.id,800),title:text(p.title),venue:text(p.venue,140),source:p.source,status:p.status,
      rating:text(p.rating,40),assessment:text(p.assessment,120),role:roles.includes(p.role)||p.role===legacyRole?p.role:'',score:text(p.score,60),number:text(p.number,80),note:text(p.note,1500),
      date:/^\d{4}-\d{2}-\d{2}$/.test(p.date)?p.date:'',detail:text(p.detail,120),
      authors:names(p.authors),corresponding:names(p.corresponding),partial:p.partial===true};
  }
  function fromSite(p) {
    const status = text(p.status);
    const date = new Date(Number(p.submittedAt)*1000 || Date.parse(p.submittedOn));
    const venue = p.venue || p.publication || p.source;
    const assessment = Array.isArray(p.overallAssessments)?p.overallAssessments.join(' / '):'';
    const awaiting=p.source==='IEEE' && /^pending:[A-Za-z0-9_-]+$/.test(p.number);
    return clean({id:[p.source,p.console||venue,p.number||p.title].join('|'),source:p.source,venue,
      title:p.title,number:awaiting?'待分配稿号':p.number,rating:p.averageRating,assessment,score:assessment?'OA '+assessment:p.averageRating,
      authors:p.authors || [p.firstAuthor],partial:!p.authors,corresponding:p.correspondingAuthors||[p.correspondingAuthor],
      date:isNaN(date)?'':date.toISOString().slice(0,10),detail:p.source==='OpenReview'?'':status,
      status:/^completed - accept\/reject$/i.test(status)?'pending':/withdraw/i.test(status)?'withdrawn':/reject|declin|not accept/i.test(status)?'rejected':
        /^((?:completed - )?accept(ed|ance)?\b|published|in production)/i.test(status)?'accepted':'pending'});
  }
  function merge(records,rows,online=false) {
    if(!Array.isArray(rows)||rows.length>5000) throw Error('备份格式无效或稿件数量超过上限。');
    const db = new Map(records.map(p=>[p.id,p]));
    for(const raw of rows){
      const p=online?fromSite(raw):clean(raw);
      // Match the original board, even when IEEE has now assigned a manuscript number.
      if(online && p.source==='IEEE' && raw.board && /^[A-Za-z0-9_-]+$/.test(raw.board)){
        const temporary=['IEEE',raw.publication||raw.source,'pending:'+raw.board].join('|');
        if(db.has(temporary) && temporary!==p.id){
          const prev=db.get(temporary);
          if(!db.has(p.id)) db.set(p.id,prev);
          db.delete(temporary);
        }
      }
      const old=db.get(p.id);
      if(old && online) Object.assign(p,{role:old.role,note:old.note,rating:p.rating||old.rating,assessment:p.assessment||old.assessment,score:p.score||old.score,date:p.date||old.date});
      if(old && online){
        if(old.transferMode)Object.assign(p,correction(old));
        if(typeof old.correspondenceOverride==="boolean")p.correspondenceOverride=old.correspondenceOverride;
        if((p.partial || !p.authors.length) && old.authors.length && !old.partial){
          p.authors=old.authors;p.partial=false;
        }
        if(!raw.correspondingAuthors && !raw.correspondingAuthor)p.corresponding=old.corresponding;
      }
      db.set(p.id,p);
    }
    return [...db.values()];
  }
  const authorKey = name => norm(name).replace(/[^\p{L}\p{M}]/gu,'');
  // One-time migration of an existing, user-entered rule. Never apply it to future papers.
  function migrate(records,author,secondAuthors) {
    const aliases = author.split(/[,，;；]/).map(authorKey).filter(Boolean);
    const match = n => aliases.includes(authorKey(n));
    const seconds = new Set();
    for(const entry of secondAuthors.split(/[,，;；]/)){
      const parts=entry.trim().split(/\s+/);
      if(authorKey(entry))seconds.add(authorKey(entry));
      if(parts.length===2 && authorKey(entry))seconds.add(authorKey(parts.reverse().join('')));
    }
    return records.map(p=>!p.role && !p.corresponding.some(match) && p.authors.some(match) &&
      p.authors.length>1 && seconds.has(authorKey(p.authors[1])) && p.correspondenceOverride===undefined
      ? {...p,correspondenceOverride:true}:p);
  }
  function attempts(records){
    const groups=new Map();
    for(const p of records){
      if(!['pending','accepted'].includes(p.status))continue;
      const key=titleKey(p.title)||Symbol();
      if(!groups.has(key))groups.set(key,[]);
      groups.get(key).push(p);
    }
    return [...groups.values()].map(rows=>{
      const ids=new Set(rows.map(r=>r.id));
      const exact=rows.filter(r=>r.transferMode && r.transferIDs?.length===rows.length &&
        r.transferIDs.every(id=>ids.has(id)));
      const override=exact.length===1?exact[0]:null;
      const separate=override?.transferMode==='separate';
      const manual=override?.transferMode==='current'?override:null;
      // Legacy snapshots may already exclude individual attempts without a grouping rule.
      const eligible=rows.filter(r=>!r.superseded);
      const latest=eligible.every(r=>r.date)?eligible.reduce((d,r)=>r.date>d?r.date:d,''):'';
      const candidates=latest?eligible.filter(r=>r.date===latest):eligible;
      const current=manual||candidates.find(r=>r.status==='accepted')||candidates[0];
      return {rows,separate,manual,current};
    });
  }
  function transferOptions(records){
    return attempts(records).filter(g=>g.rows.length>1).map(({rows,separate,manual,current})=>({
      ids:rows.map(r=>r.id),title:rows[0].title,
      choices:['自动判断','分别计数',...rows.map(r=>[r.venue,r.number||r.source,states[r.status],r.date].filter(Boolean).join(' · '))],
      selected:separate?1:manual?rows.indexOf(manual)+2:0,
      current:separate?'分别计数':current?[current.venue,current.number||current.source].join(' · '):'历史'
    }));
  }
  function applyTransfers(records,changes){
    if(!changes.length)return records;
    // A scheduled refresh can complete while the preferences sheet is open.
    const groups=new Map(transferOptions(records).map(g=>[g.ids[0],g.ids]));
    const edits=new Map();
    for(const {ids,selected} of changes){
      const live=groups.get(ids[0]);
      if(!live||live.length!==ids.length||live.some((id,i)=>id!==ids[i])||
        !Number.isInteger(selected)||selected<0||selected>ids.length+1)
        throw Error('投稿已变更，请重新打开设置核对同题投稿。');
      ids.forEach((id,i)=>edits.set(id,selected && i===Math.max(0,selected-2)
        ?{transferMode:selected===1?'separate':'current',transferIDs:ids.slice()}:{}));
    }
    return records.map(p=>{
      if(!edits.has(p.id))return p;
      const {transferMode,transferIDs,superseded,...rest}=p;
      return {...rest,...edits.get(p.id)};
    });
  }
  function describe(records,author) {
    const aliases=author.split(/[,，;；]/).map(authorKey).filter(Boolean);
    const match=n=>aliases.includes(authorKey(n));

    const result = records.map(p=>{
      const i=p.authors.findIndex(match);
      const matches=[];
      if(i===0) matches.push(roles[0]);
      if(i===1) matches.push(roles[1]);
      const confirmed=p.corresponding.some(match);
      if(confirmed)matches.push(roles[2]);
      if(!p.partial && p.authors.length>1 && i===p.authors.length-1) matches.push(roles[3]);
      const base=p.role?[p.role]:matches;
      const detected=base.includes(roles[2]);
      const authorRoles=p.correspondenceOverride===false ? base.filter(r=>r!==roles[2])
        : p.correspondenceOverride===true && !detected ? [...base,roles[2]] : base;
      const row={...p,detected,role:authorRoles[0]||'',authorRoles,active:false};
      return row;
    });
    for(const {rows,separate,current} of attempts(result)){
      if(separate)rows.forEach(p=>p.active=true);
      else if(current)current.active=true;
    }
    return result;
  }
  const zones=new Map([['AoE','AoE (UTC−12)'],['system','跟随系统'],['UTC','UTC'],
    ['Asia/Shanghai','北京时间'],['Asia/Tokyo','东京'],['Asia/Singapore','新加坡'],
    ['Asia/Kolkata','新德里'],['Europe/London','伦敦'],['Europe/Paris','巴黎'],
    ['America/New_York','纽约'],['America/Chicago','芝加哥'],['America/Los_Angeles','洛杉矶'],['Australia/Sydney','悉尼']]);
  if(typeof Intl!=='undefined')for(const zone of Intl.supportedValuesOf?.('timeZone')||[])if(!zones.has(zone))zones.set(zone,zone);
  const zoneID=id=>zones.has(id)?id:'AoE';
  // These dates belong to specific conference cycles. Never reuse them for other years or workshops.
  function conference(p,choice){
    if(!p || p.source!=='OpenReview')return;
    const key=p.id.split('|')[1],name=norm(p.venue);
    let dates;
    if(key==='thecvf.com/CVPR/2027/Conference/Authors'||name==='cvpr2027')
      dates=['2027-01-25','2027-02-01','2027-02-25'];
    else if(key==='ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors'||/^(www|thewebconf)2027$/.test(name))
      dates=['2026-12-15','2026-12-20','2027-01-04'];
    else if(key==='KDD.org/2027/Research_Track_Cycle_1/Authors'||/^kdd2027researchtrackcycle1$/.test(name))
      dates=['2026-09-29','2026-10-13','2026-11-14'];
    else if(key==='aclweb.org/ACL/ARR/2026/October/Authors'||/^(acl)?arr2026(年10月|october|\.10)$/.test(name))
      return {rebuttal:'2026/11/24 – 11/30',notification:'2026/12/17 · 元评审',zone:'时区未注明',note:'ARR 发布元评审，不代表会议最终录用。官网未注明时区，保留原日期。'};
    else return;
    const id=zoneID(choice),aoe=id==='AoE';
    const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:aoe?'UTC':id==='system'?undefined:id,
      year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
    const time=instant=>{
      const a=Object.fromEntries(fmt.formatToParts(instant-(aoe?43200000:0)).map(({type,value})=>[type,value]));
      return a.year+'/'+a.month+'/'+a.day+' '+a.hour+':'+a.minute;
    };
    const start=d=>Date.parse(d+'T12:00:00Z'),end=d=>start(d)+86340000;
    const window=d=>aoe?d.replaceAll('-','/'):time(start(d))+' – '+time(end(d)).slice(5);
    const [opening,closing,decision]=dates,cvpr=closing==='2027-02-01';
    const first=time(start(opening)).slice(0,10),last=time(end(opening)).slice(0,10);
    const from=first===last?first:first+'–'+last.slice(-2);
    const until=cvpr?Date.parse('2027-02-01T20:00:00Z'):end(closing);
    const note='开放日 '+window(opening)+'。'+(cvpr?'截止取官网倒计时。征稿页按 AoE 日末换算为 '+time(end(closing))+'，请以投稿系统为准。':'截止按 AoE 日末换算。')+'最终通知仅公布日期。';
    return {rebuttal:from+' → '+time(until).slice(5),notification:window(decision),
      zone:id==='system'?fmt.resolvedOptions().timeZone:zones.get(id),note};
  }
  function points(p,value){
    if(!value||p.source!=='OpenReview'||!(/\|aclweb\.org\/ACL\/ARR\//i.test(p.id)||/^(ACL )?ARR\b/i.test(p.venue)))return value;
    return String(value).split(' / ').map(v=>/^\d+(?:\.\d+)?$/.test(v)&&Number(v)<=5?v+'/5':v).join(' / ');
  }
  return {transferOptions,applyTransfers,points,zones,zoneID,conference,roles,legacyRole,states,sources,merge,describe,migrate,clean,norm};
})();
if(typeof module!=='undefined') module.exports=Deck;
