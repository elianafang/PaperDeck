'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const path=require('node:path');
const D=require('../shared/model.js');
const row={source:'IEEE',number:'ABC-01',title:'Example',status:'Under Review',publication:'Example Journal',password:'never save',authors:['A','B']};
// A joined name and an inverted two-part byline should identify the same
// person without matching a longer surname or assuming correspondence.
const named=D.merge([],[{...row,authors:['Bo Yu','Amy Lee'],correspondingAuthors:['Lee Amy']}],true);
assert.deepEqual(D.describe(named,'leeamy')[0].authorRoles,['第二作者','通讯作者','尾作者']);
assert.deepEqual(D.describe(named,'Lee Amy')[0].authorRoles,['第二作者','通讯作者','尾作者']);
assert.deepEqual(D.describe(named,'Lee Amyx')[0].authorRoles,[]);
assert.deepEqual(D.describe(named,'')[0].authorRoles,[]);
assert.deepEqual(D.describe(D.merge(named,[{...row,authors:undefined}],true),'leeamy')[0].authorRoles,['第二作者','通讯作者','尾作者']);
const papers=D.merge([], [row,{...row,number:'ABC-02',status:'Rejected'},{...row,number:'ABC-03',status:'Withdrawn'},
    {...row,number:'ABC-04',title:' EXAMPLE ',status:'Accepted',submittedAt:1610000000}],true);
assert.equal(JSON.stringify(papers).includes('never save'),false);
const counted=D.describe(papers,'b').filter(p=>p.active);
assert.equal(counted.length,1);
assert.equal(counted[0].status,'accepted');
assert.equal(counted[0].role,'第二作者');
papers[0].note='local note';
const merged=D.merge(papers,[row],true);
assert.equal(merged.length,4);
assert.equal(merged[0].note,'local note');
assert.deepEqual(D.merge([],JSON.parse(JSON.stringify(papers))),papers);
assert.throws(()=>D.merge(papers,[{id:'bad'}]));
const reader=fs.readFileSync(path.join(__dirname,'../ios/DeckAssets/reader.js'),'utf8');
const sandbox={URL,URLSearchParams,AbortSignal,location:new URL('https://openreview.net/group?id=example.org/Conference/Authors'),
  document:{cookie:'openreview.user='+encodeURIComponent(JSON.stringify({profile:{id:'~Demo1'}})),querySelectorAll:()=>[]}};
sandbox.window=sandbox;
const run=()=>vm.runInNewContext(reader,sandbox,{timeout:3000});
const calls=[];
sandbox.fetch=async url=>{
  calls.push(url.pathname);
  assert.equal(url.origin,'https://api2.openreview.net');
  const group=url.searchParams.get('id')==='Demo'?{content:{submission_id:{value:'Demo/Paper'}}}:{domain:'Demo'};
  const note={id:'p1',forum:'p1',number:42,content:{title:{value:'Shared client test'},authors:{value:['Demo']}}};
  return {ok:true,status:200,json:async()=>({groups:[group],notes:[note]})};
};
assert.equal(run(),'');
setImmediate(()=>{
  const result=JSON.parse(run());
  assert.deepEqual(calls,['/groups','/groups','/notes']);
  assert.equal(result.rows[0].source,'OpenReview');
  assert.equal(result.rows[0].title,'Shared client test');
  sandbox.location=new URL('https://ieee.submission.researchexchange.com/submission/dashboard');
  sandbox.document.body={innerText:'429 Too Many Requests',querySelector:()=>null};
  assert.match(JSON.parse(run()).error,/限流/);
  sandbox.location=new URL('https://track.authorhub.elsevier.com/');
  sandbox.document.body.innerText='Track your submission\nArticle Title\nTest paper\nSubmission status and date\nUnder review\nManuscript Details\nJournal: Demo\nManuscript number: T-001';
  assert.ok(JSON.parse(run()).error,'retired website must not be imported');
  sandbox.location=new URL('https://example.org/');
  assert.ok(JSON.parse(run()).error);
  console.log('Local persistence model, deduplication, author role, backups, isolated portal fixtures and origin checks passed');
});

// IEEE can publish a submitted paper before assigning a permanent ID.
const submitted={source:'IEEE',title:'Example newly submitted paper',publication:'IEEE TMM',
  number:'pending:board-001',board:'board-001',status:'Submitted'};
const pending=D.merge([], [submitted],true);
assert.equal(pending[0].number,'待分配稿号');
pending[0].note='Preserve this note';
pending[0].role='第一作者';
pending[0].correspondenceOverride=true;
const assigned=D.merge(pending,[{...submitted,number:'MM-001',status:'Under Review'}],true);
assert.equal(assigned.length,1);
assert.strictEqual(assigned[0].correspondenceOverride,true);
assert.equal(assigned[0].number,'MM-001');
assert.equal(assigned[0].note,'Preserve this note');
assert.equal(assigned[0].role,'第一作者');
assert.equal(D.merge(assigned,[{...submitted,number:'MM-001'}],true).length,1);
{
 const restored=D.restore(JSON.parse(JSON.stringify(assigned)));
 assert.equal(D.merge(restored,[submitted],true).length,1);
 const numbered={...submitted,number:'MM-001',status:'Accepted'};
 for(const rows of [[submitted,numbered],[numbered,submitted]]){
   const result=D.merge([],rows,true);
   assert.equal(result.length,1);
   assert.equal(result[0].status,'accepted');
 }
 const full=D.merge([],Array.from({length:5000},(_,i)=>({...row,number:'roll-'+i})),true);
 assert.throws(()=>D.merge(full,[row],true),/5000/);
 const legacy=D.restore([...full,...assigned]);
 assert.equal(legacy.length,5001);
 assert.equal(legacy.at(-1).note,'Preserve this note');
 assert.equal(D.merge(legacy,[numbered],true).length,5001);
 console.log('PASS temporary IEEE number replay, restore over 5000 and safe merge limit');
}

{
 const sample=D.clean({...row,id:'example',venue:'Journal',status:'pending',authors:['A','Lee Bob','Alice Wu']});
 const roles=p=>D.describe([p],'Alice Wu')[0].authorRoles;
 assert.deepEqual(roles(sample),['尾作者']);
 const marked=D.migrate([sample],'Alice Wu','Bob Lee；Chris Chen')[0];
 assert.deepEqual(roles(marked),['尾作者','通讯作者']);
 assert.deepEqual(roles({...sample,authors:['A','Lee Bob','C'],correspondenceOverride:true}),['通讯作者']);
 assert.deepEqual(roles({...sample,authors:['Lee Bob','Alice Wu','C']}),['第二作者']);
 assert.deepEqual(roles({...sample,corresponding:['Alice Wu']}),['通讯作者','尾作者']);
 assert.deepEqual(roles({...sample,corresponding:['Alice Wu'],correspondenceOverride:false}),['尾作者']);
 assert.deepEqual(roles({...sample,role:'第一作者',correspondenceOverride:true}),['第一作者','通讯作者']);
 assert.deepEqual(roles(D.clean({...sample,correspondenceOverride:'false'})),['尾作者']);
 assert.deepEqual(roles(D.merge([],JSON.parse(JSON.stringify([marked])))[0]),roles(marked));
 const full=D.merge([],[{...row,authors:sample.authors}],true);
 assert.deepEqual(roles(D.merge(full,[{...row,authors:undefined}],true)[0]),roles(sample));
 console.log('PASS checklist overrides, migration, backups, pending numbers and refresh');
}
{
 const cvpr={source:'OpenReview',id:'OpenReview|thecvf.com/CVPR/2027/Conference/Authors|1',venue:'Conference'};
 assert.equal(D.conference(cvpr).notification,'2027/02/25');
 assert.equal(D.conference(cvpr).rebuttal,'2027/01/25 → 02/01 08:00');
 assert.equal(D.conference(cvpr,'Asia/Shanghai').notification,'2027/02/25 20:00 – 02/26 19:59');
 assert.equal(D.conference(cvpr,'Asia/Shanghai').rebuttal,'2027/01/25–26 → 02/02 04:00');
 assert.match(D.conference(cvpr,'America/New_York').rebuttal,/15:00$/);
 assert.equal(D.conference({...cvpr,id:'manual',venue:'CVPR 2026'}),undefined);
 assert.equal(D.conference({...cvpr,id:'manual',venue:'WWW 2027'}).notification,'2027/01/04');
 assert.equal(D.conference({...cvpr,id:'manual',venue:'ACL ARR 2026 年 10 月'},'UTC').notification,'2026/12/17 · 元评审');
 assert.equal(D.conference({...cvpr,id:'manual',venue:'KDD 2027 Research Track Cycle 1'},'America/New_York').rebuttal.slice(-11),'10/14 07:59');
 assert.deepEqual(D.conference(cvpr,'unknown'),D.conference(cvpr));
 console.log('PASS four schedules, final notifications, AoE and converted deadlines');
}
{
 const ids=rows=>D.describe(rows,'').filter(r=>r.active).map(r=>r.number);
 const trial=[{...row,title:'Paper: title',status:'Accepted'}, {...row,title:'Paper title!',number:'ABC-09',submittedAt:1610000000}];
 const initial=D.merge([],trial,true);
 const group=D.transferOptions(initial)[0];
 const select=(rows,selected)=>D.applyTransfers(rows,[{...group,selected}]);
 assert.deepEqual(ids(initial),['ABC-01']);
 const manual=select(initial,3);
 assert.deepEqual(ids(D.merge(manual,trial,true)),['ABC-09']);
 assert.deepEqual(ids(select(manual,0)),['ABC-01']);
 const both=select(manual,1);
 assert.deepEqual(ids(both),['ABC-01','ABC-09']);
 assert.deepEqual(ids(D.merge(both,[{...trial[0],status:'Withdrawn'}],true)),['ABC-09']);
 const later=D.merge(both,[{...row,title:'Paper title',number:'ABC-12'}],true);
 assert.deepEqual(ids(later),['ABC-01']);
 assert.throws(()=>select(later,1),/投稿已变更/);
 const older=D.clean({...initial[0],superseded:true});
 assert.deepEqual(ids([older,initial[1]]),['ABC-09']);
 assert.deepEqual(ids([D.clean({...older,computedHistory:true}),initial[1]]),['ABC-01']);
 assert.deepEqual(ids([{...initial[0],title:'Study #1'},{...initial[1],title:'Study 1'}]),['ABC-01','ABC-09']);
 console.log('PASS same-title precedence, symbol differences, legacy history, manual refresh and stale-group rejection');
}

{
 const www={source:'OpenReview',venue:'ACM WWW 2027 Conference Long Papers'};
 const arr={source:'OpenReview',venue:'ACL ARR 2026 October'};
 assert.equal(D.points(www,'6.00'),'6.00/10');
 assert.equal(D.points({...www,venue:'WWW 2027 · 长文'},'6.00'),'6.00/10');
 assert.equal(D.points({...www,venue:'Other',id:'OpenReview|ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors|1'},'6'),'6/10');
 assert.equal(D.points(www,'6.00/10'),'6.00/10');
 assert.equal(D.points(www,'6.00 / 10'),'6.00/10');
 assert.equal(D.points({...www,venue:'WWW 2026'},'6.00'),'6.00');
 assert.equal(D.points({...www,source:'IEEE'},'4'),'4');
 assert.equal(D.points(arr,'3 / 5',true),'3/5 / 5/5');
 assert.equal(D.points(arr,'2.83'),'2.83/5');
 assert.equal(D.points(arr,'—'),'—');
 assert.equal(D.points(arr,''),'');
 console.log('PASS conference scale scope, decimals, multiple assessments, missing and preformatted ratings');
}
