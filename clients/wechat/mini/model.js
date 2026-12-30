'use strict';
const Deck = (() => {
  const roles = ['第一作者','第二作者','通讯作者','尾作者'];
  // Older manual records do not say which of the two green roles applied.
  const legacyRole = '通讯或尾作者';
  const states = {pending:'待定',accepted:'录用',rejected:'拒稿',withdrawn:'撤稿'};
  const sources = ['OpenReview','IEEE','Elsevier','Springer Nature','Taylor & Francis','Wiley','CMT','Frontiers','BMJ','ScholarOne','其他'];
  const publisher = name=>['Springer Nature','Taylor & Francis','Wiley','Frontiers','BMJ','ScholarOne'].includes(name);
  const text = (s,n=500) => ['string','number'].includes(typeof s) ? String(s).trim().slice(0,n) : '';
  const norm = s => text(s).normalize('NFKC').toLowerCase().replace(/\s+/g,'');
  const journalNames = new Map([
    ['Big Data','TBD'],['Multimedia','TMM'],['Audio, Speech and Language Processing','TASLP'],
    ['Circuits and Systems for Video Technology','TCSVT'],['Emerging Topics in Computational Intelligence','TETCI'],
    ['Emerging Topics in Computing','TETC'],['Information Theory','TIT'],['Knowledge and Data Engineering','TKDE'],
    ['Machine Learning in Communications and Networking','TMLCN'],['Pattern Analysis and Machine Intelligence','TPAMI'],
    ['Signal Processing','TSP'],['Signal and Information Processing over Networks','TSIPN'],
    ['Image Processing','TIP'],['Neural Networks and Learning Systems','TNNLS']
  ].map(([name,abbr])=>[norm('IEEE Transactions on '+name).replace(/,/g,''),abbr]));
  function journalLabel(p){
    if(p.source!=='IEEE')return p.venue;
    const abbr=journalNames.get(norm(p.venue).replace(/,/g,''));
    if(abbr)return 'IEEE '+abbr;
    if(!p.venue||p.venue==='IEEE')return 'IEEE · 未标明期刊';
    return /^IEEE\b/i.test(p.venue)?p.venue:'IEEE · '+p.venue;
  }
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
  const validBoard = value=>typeof value==='string' && /^[A-Za-z0-9_-]{1,180}$/.test(value);
  const pendingBoard = p=>p.source==='IEEE' && p.number==='待分配稿号'
    ? p.id.match(/\|pending:([A-Za-z0-9_-]+)$/)?.[1] : undefined;
  function journalProgress(p) {
    const progress={};
    if(!['Elsevier','ScholarOne'].includes(p.source))return progress;
    if(p.source==='ScholarOne'){
      if(/^[a-z0-9][a-z0-9_-]{0,63}$/.test(p.scholarSite||''))progress.scholarSite=p.scholarSite;
      if(/^R[1-9]\d{0,2}$/.test(p.revision||''))progress.revision=p.revision;
      if(/^[1-9]\d{0,2}$/.test(p.reviewRound||''))progress.reviewRound=p.reviewRound;
    }
    for(const key of ['reviewsCompleted','reviewsAccepted','reviewsInvited']){
      const count=text(p[key],32).replace(/\s/g,'').replace('＋','+');
      if(/^\d{1,10}\+?$/.test(count))progress[key]=count;
    }
    const updated=text(p.statusUpdatedOn,80);
    const day=p.source==='ScholarOne'?updated.replace(/ (?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?(?: ?(?:AM|PM|UTC|GMT|Z|[+-]\d\d:\d\d))?$/i,''):updated;
    if(/^\d{4}-\d{2}-\d{2}$/.test(day) && Number.isFinite(Date.parse(day)) &&
        new Date(day).toISOString().slice(0,10)===day)progress.statusUpdatedOn=updated;
    return progress;
  }
  function elsevierDay(value){
    const raw=text(value,80);
    // Editorial Manager prints calendar dates without a time zone.
    if(!/^(?:[a-z]{3,9} \d{1,2},? \d{4}|\d{1,2}[ -][a-z]{3,9}[ -]\d{4})$/i.test(raw))return raw;
    const time=Date.parse(raw+' UTC');
    return Number.isFinite(time)?new Date(time).toISOString().slice(0,10):'';
  }
  function clean(p) {
    if(!p || !text(p.title) || !text(p.venue) || !sources.includes(p.source) ||
        !Object.keys(states).includes(p.status) || !text(p.id,800)) throw Error('稿件资料不完整，请检查备份格式。');
    return {...(Array.isArray(p.profiles)?{profiles:p.profiles.filter(k=>typeof k==='string' && k.split('~')[0]===p.source && /^(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|CMT|Frontiers|BMJ|ScholarOne)(~[0-9a-f]{32})?$/.test(k))}:{}),...(p.source==='IEEE' && validBoard(p.ieeeBoard)?{ieeeBoard:p.ieeeBoard}:{}),
      ...journalProgress(p),
      ...(['OpenReview','CMT'].includes(p.source)&&Number.isSafeInteger(p.reviews)&&p.reviews>=0?{reviews:p.reviews}:{}),
      ...(Number.isSafeInteger(p.portalOrder)&&p.portalOrder>=0?{portalOrder:p.portalOrder}:{}),...correction(p),...(p.superseded===true&&p.computedHistory!==true?{superseded:true}:{}),...(typeof p.correspondenceOverride==="boolean"?{correspondenceOverride:p.correspondenceOverride}:{}),id:text(p.id,800),title:text(p.title),venue:text(p.venue,140),source:p.source,status:p.status,
      rating:text(p.rating,40),assessment:text(p.assessment,120),role:roles.includes(p.role)||p.role===legacyRole?p.role:'',score:text(p.score,60),number:text(p.number,80),note:text(p.note,1500),
      date:typeof p.date==='string' && /^\d{4}-\d{2}-\d{2}$/.test(p.date)?p.date:'',detail:text(p.detail,120),
      authors:names(p.authors),corresponding:names(p.corresponding),partial:p.partial===true};
  }
  function fromSite(p) {
    const status = text(p.status);
    const phase=publisher(p.source)?status.replace(/^(?:article|manuscript|submission) /i,''):status;
    const submitted=p.source==='Elsevier'?elsevierDay(p.submittedOn):p.submittedOn;
    const date=new Date(Number(p.submittedAt)*1000 || Date.parse(submitted));
    const venue = p.venue || p.publication || p.source;
    const assessment = Array.isArray(p.overallAssessments)?p.overallAssessments.join(' / '):'';
    const scholar=p.source==='ScholarOne';
    if(scholar && (!/^[a-z0-9][a-z0-9_-]{0,63}$/.test(p.scholarSite||'')||
       !/^(?=.*\d)[a-z0-9][a-z0-9._/-]{0,79}$/i.test(p.number)||!status))throw Error('请核对 ScholarOne 稿件');
    const base=scholar?p.number.replace(/[._-]R\d{1,3}$/i,'').replace(/(\d)R\d{1,3}$/i,'$1').toLowerCase():'';
    const awaiting=publisher(p.source) ? /^pending:/.test(p.number) : p.source==='IEEE' && /^pending:[A-Za-z0-9_-]+$/.test(p.number);
    return clean({...(publisher(p.source) && /^replaced/i.test(phase)?{superseded:true}:{}),ieeeBoard:p.board,id:scholar?['ScholarOne',p.scholarSite,base].join('|'):p.source==='BMJ'&&p.number?'BMJ|'+text(p.number).toLowerCase():[p.source,p.console||venue,p.number||p.title].join('|'),source:p.source,venue,
      scholarSite:p.scholarSite,revision:p.revision,reviewRound:p.reviewRound,reviews:p.reviews,reviewsCompleted:p.reviewsCompleted,reviewsAccepted:p.reviewsAccepted,reviewsInvited:p.reviewsInvited,
      statusUpdatedOn:scholar?p.statusUpdatedOn:p.source==='Elsevier'?elsevierDay(p.statusUpdatedOn):undefined,
      title:p.title,number:awaiting?'待分配稿号':p.number,rating:p.averageRating,assessment,score:assessment?'OA '+assessment:p.averageRating,
      authors:p.authors || [p.firstAuthor],partial:!p.authors,corresponding:p.correspondingAuthors||[p.correspondingAuthor],
      date:isNaN(date)?'':date.toISOString().slice(0,10),detail:['OpenReview','CMT'].includes(p.source)?'':status,
      status:/^completed - accept\/reject$/i.test(status)?'pending':/withdraw|已撤稿/i.test(phase)?'withdrawn':/reject|declin|not accept|已拒稿/i.test(phase)?'rejected':
        /^((?:completed - )?accept(ed|ance)?\b|published|in production|已录用)/i.test(phase)?'accepted':'pending'});
  }
  // Older versions could save more than one import batch. Reading the local
  // store must not reject those records or silently truncate their notes.
  function restore(rows){
    if(!Array.isArray(rows))throw Error('本机投稿列表格式无效。');
    const db=new Map();
    for(const row of rows){
      const paper=clean(row);
      db.set(paper.id,paper);
    }
    return [...db.values()];
  }
  function mergeBackup(records,data){
    if(data?.version!==1)throw Error('仅支持 PaperDeck 便携版备份。');
    if(!Array.isArray(data.papers))throw Error('备份中缺少投稿列表。');
    if(data.author!=null && typeof data.author!=='string')throw Error('请检查备份中的作者姓名。');
    const numbered=new Set(records.filter(p=>p.ieeeBoard && !pendingBoard(p)).map(p=>p.ieeeBoard));
    const seen=new Set();
    let batch=data.papers.map(raw=>{
      const p=clean(raw);
      if(seen.has(p.id))throw Error('备份中存在重复的投稿记录，请核对后再导入。');
      seen.add(p.id);
      if(raw.date!=null && raw.date!=='' && (!p.date || !Number.isFinite(Date.parse(p.date)) ||
          new Date(p.date).toISOString().slice(0,10)!==p.date))throw Error('请检查备份中的投稿日期。');
      // Board matching belongs to this device. Keep any existing local value.
      delete p.ieeeBoard;
      return p;
    }).filter(p=>!numbered.has(pendingBoard(p)));
    const skipped=data.papers.length-batch.length;
    if(typeof data.secondAuthors==='string' && data.secondAuthors)
      batch=migrate(batch,data.author||'',data.secondAuthors);
    // A legacy library can exceed one import batch. Allow restoring its own
    // export to an empty library or replaying it without growing the limit.
    if(!records.length)return {papers:batch,skipped};
    if(batch.length>Math.max(5000,records.length))throw Error('合并后超过 5000 条，请先备份并整理本机记录。');
    let next=records;
    for(let i=0;i<batch.length;i+=5000)next=merge(next,batch.slice(i,i+5000));
    return {papers:next,skipped};
  }
  function merge(records,rows,online=false,assigned=new Map(),profile="") {
    if(!Array.isArray(rows)||rows.length>5000) throw Error('备份格式无效或稿件数量超过上限。');
    const db = new Map(records.map(p=>[p.id,p]));
    const numbered=new Set(),pending=new Map();
    if(online && rows.some(r=>r?.source==='IEEE')){
      for(const p of records){
        const board=pendingBoard(p);
        if(board)pending.set(board,p.id);
        else if(p.ieeeBoard)numbered.add(p.ieeeBoard);
      }
    }
    for(const [index,raw] of rows.entries()){
      const p=online?fromSite(raw):clean(raw);
      if(online && p.source==='IEEE'){
        // The Publishing Portal may spell a journal differently from the old dashboard.
        const matches=records.filter(r=>r.source==='IEEE' && r.number===p.number && r.number!=='待分配稿号');
        if(!db.has(p.id) && matches.length===1)p.id=matches[0].id;
        p.portalOrder=index;
      }
      // The portal may render an old provisional card after an ID is assigned.
      // Match only stable IEEE boards, never the title or journal alone.
      const provisional=online && pendingBoard(p);
      if(provisional){
        if(numbered.has(provisional))continue;
        const prior=pending.get(provisional);
        if(prior)p.id=prior;
        pending.set(provisional,p.id);
      }else if(online && p.ieeeBoard){
        numbered.add(p.ieeeBoard);
        const temporary=pending.get(p.ieeeBoard);
        if(temporary && db.has(temporary)){
          if(!db.has(p.id))db.set(p.id,db.get(temporary));
          assigned.set(temporary,p.id);
          db.delete(temporary);
          pending.delete(p.ieeeBoard);
        }
      }
      // Match revisions only after an official result. Never rewrite the submitted number.
      if(online && p.source==='Elsevier' && p.number){
        const base=n=>n.toUpperCase().replace(/R\d+$/,'');
        const version=n=>Number(n.match(/R(\d+)$/i)?.[1]||0);
        const matches=[...db.values()].filter(old=>old.source==='Elsevier' && old.number &&
          ((norm(old.venue)===norm(p.venue) && base(p.number) && base(old.number)===base(p.number)) ||
           (old.number.toUpperCase()===p.number.toUpperCase() && titleKey(p.title) && titleKey(old.title)===titleKey(p.title))));
        matches.sort((a,b)=>version(b.number)-version(a.number));
        const latest=matches[0];
        if(latest && version(latest.number)>version(p.number))continue;
        if(latest && latest.number.toUpperCase()===p.number.toUpperCase() && !db.has(p.id)){
          p.id=latest.id;p.venue=latest.venue;p.number=latest.number;
        }
        for(const old of matches){
          if(old.id===p.id)continue;
          if(!db.has(p.id))db.set(p.id,latest);
          assigned.set(old.id,p.id);db.delete(old.id);
        }
      }
      // A sparse card can temporarily lose an assigned manuscript ID.
      if(online && ['Taylor & Francis','Wiley','Frontiers'].includes(p.source) && p.number==='待分配稿号' && !db.has(p.id)){
        const same=records.filter(old=>old.source===p.source && old.venue===p.venue && old.title===p.title &&
          old.number && old.number!=='待分配稿号' && old.id===[old.source,old.venue,old.number].join('|'));
        if(same.length===1){p.id=same[0].id;p.number=same[0].number;}
      }
      if(online && publisher(p.source) && p.number!=='待分配稿号'){
        const provisional=[p.source,p.venue,'pending:'+p.title].join('|');
        if(db.has(provisional) && !db.has(p.id)){
          db.set(p.id,db.get(provisional));
          assigned.set(provisional,p.id);
          db.delete(provisional);
        }
      }
      const old=db.get(p.id);
      if(online && old && p.source==='ScholarOne' && Number(old.revision?.slice(1)||0)>Number(p.revision?.slice(1)||0))continue;
      // Keep a union of owner IDs even when one account temporarily omits the paper.
      if(online && (publisher(p.source)||['OpenReview','CMT','IEEE'].includes(p.source))){
        const owner=profile||p.source;
        if(owner.split('~')[0]!==p.source || !/^(OpenReview|IEEE|Springer Nature|Taylor & Francis|Wiley|CMT|Frontiers|BMJ|ScholarOne)(~[0-9a-f]{32})?$/.test(owner))throw Error('账号来源不匹配');
        p.profiles=[...new Set([...(old?.profiles||(old?[old.source]:[])),owner])];
      }else if(old?.profiles && !p.profiles && old.source===p.source)p.profiles=old.profiles;
      if(old && online) Object.assign(p,{role:old.role,note:old.note,rating:p.rating||old.rating,assessment:p.assessment||old.assessment,score:p.score||old.score,date:p.date||old.date});
      if(old?.ieeeBoard && !p.ieeeBoard && p.source==='IEEE')p.ieeeBoard=old.ieeeBoard;
      if(old && online){
        if(p.source==='BMJ'){
          if(p.title===p.number)p.title=old.title;
          if(p.venue==='BMJ')p.venue=old.venue;
        }
        if(p.source==='CMT' && !raw.status)p.status=old.status;
        if(old.transferMode)Object.assign(p,correction(old));
        if(typeof old.correspondenceOverride==="boolean")p.correspondenceOverride=old.correspondenceOverride;
        if((p.partial || !p.authors.length) && old.authors.length && !old.partial){
          p.authors=old.authors;p.partial=false;
        }
        if(p.source==='Elsevier' && !raw.firstAuthor && !raw.authors)p.authors=old.authors;
        if(!raw.correspondingAuthors && !raw.correspondingAuthor)p.corresponding=old.corresponding;
      }
      db.set(p.id,p);
    }
    if(db.size>Math.max(5000,records.length))throw new RangeError('合并后超过 5000 条，请先备份并整理本机记录。');
    if(!assigned.size)return [...db.values()];
    // Resolve both the owner and the other members of a same-title rule.
    // Keep the original order so an open preference still refers to the same paper.
    const ordered=new Map();
    const include=id=>{
      const row=db.get(id);
      if(!row || ordered.has(id))return;
      if(!row.transferIDs){ordered.set(id,row);return}
      const ids=row.transferIDs.map(key=>assigned.get(key)||key);
      const {transferMode,transferIDs,...rest}=row;
      ordered.set(id,{...rest,...correction({...row,transferIDs:ids})});
    };
    for(const row of records)include(assigned.get(row.id)||row.id);
    for(const id of db.keys())include(id);
    return [...ordered.values()];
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
  // A two-part byline may spell the same author in either order.
  function nameKeys(name){
    const key=authorKey(name), parts=String(name||'').trim().split(/[\s,，]+/).filter(Boolean);
    if(!key)return [];
    return parts.length===2?[key,authorKey(parts[1]+parts[0])]:[key];
  }
  function describe(records,author) {
    const aliases=new Set(author.split(/[,，;；]/).flatMap(nameKeys));
    const match=n=>nameKeys(n).some(k=>aliases.has(k));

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
  // Score scales are tied to the review form, not the largest observed score.
  function ratingMaximum(p){
    if(p.source!=='OpenReview')return;
    const key=p.id?.split('|')[1],name=norm(p.venue);
    if(/^aclweb\.org\/ACL\/ARR\//i.test(key)||/^(ACL )?ARR\b/i.test(p.venue))return 5;
    if(key==='ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors'||
       /^(?:acm)?(?:www|thewebconf)2027(?:conferencelongpapers|·?长文)?$/.test(name))return 10;
  }
  function points(p,value,multiple=false){
    const max=ratingMaximum(p);
    if(!value||!max)return value;
    const parts=multiple?String(value).split(' / '):[String(value).replace(/\s*\/\s*/g,'/')];
    return parts.map(v=>/^\d+(?:\.\d+)?$/.test(v)&&Number(v)<=max?v+'/'+max:v).join(' / ');
  }
  // Mirror ElsevierLinks.swift. Route tokens only, never navigate a pasted URL.
  function elsevierLink(raw) {
    if(typeof raw!=='string'||raw.length>32768)return null;
    const input=raw.trim();
    const links=input.replace(/&amp;/g,'&').split(/[\s<>"'「」（）]+/).filter(s=>/^https:\/\//i.test(s));
    if(links.length!==1)return null;
    let link=links[0].replace(/[.,。，；;]+$/,'');
    for(let i=0;i<3;i++){
      if(!link || link.includes('\\') || !/^https:\/\/[a-z\d.-]+(?::443)?(?:[/?#]|$)/i.test(link))return null;
      let u;try{u=new URL(link)}catch{return null}
      if(u.protocol!=='https:'||u.username||u.password||u.port)return null;
      const host=u.hostname, path=u.pathname;
      if(host==='webapps.elsevier.cn'){
        if(['/st-wechat','/st-wechat/','/st-wechat/manuscript-query'].includes(path))return 'elsevier-cn';
        const ids=u.searchParams.getAll('id');
        return path==='/st-wechat/manuscript-status' && ids.length===1 && /^[A-Za-z0-9_-]{1,160}$/.test(ids[0])?
          'elsevier-cn/'+ids[0]:null;
      }
      if(['editorialmanager.com','www.editorialmanager.com'].includes(host)){
        const code=path.split('/')[1];
        return /^[a-z\d][a-z\d_-]{0,63}$/i.test(code)?'elsevier-em/'+code.toLowerCase():null;
      }
      if(!/(^|\.)safelinks\.protection\.outlook\.com$/.test(host)||u.searchParams.getAll('url').length!==1)return null;
      link=u.searchParams.get('url');
    }
    return null;
  }
  return {elsevierLink,restore,mergeBackup,fromSite,journalLabel,transferOptions,applyTransfers,points,zones,zoneID,conference,roles,legacyRole,states,sources,merge,describe,migrate,clean,norm};
})();
if(typeof module!=='undefined') module.exports=Deck;
