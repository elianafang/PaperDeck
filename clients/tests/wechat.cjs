const assert=require('node:assert/strict'),fs=require('fs');
let page,saved,notice;
global.wx={getStorageSync:()=>saved,setStorageSync:(k,v)=>saved=v,showToast:r=>notice=r.title,showModal:r=>r.success({confirm:true})};
global.Page=spec=>page={...spec,setData(d){Object.assign(this.data,d)}};
const S=require('../wechat/mini/store');
require('../wechat/mini/pages/deck/index');
assert.equal(fs.readFileSync(__dirname+'/../wechat/mini/model.js','utf8'),fs.readFileSync(__dirname+'/../shared/model.js','utf8'));
const paper={title:'Example',authors:['J. Sample'],venue:'ACL ARR 2026',source:'OpenReview',id:'a',status:'pending',rating:'3.00',assessment:'4',token:'never share',url:'private link'};
const data=JSON.stringify({version:1,password:'secret',author:'J. Sample',papers:[paper,{...paper,id:'b',title:'Other',status:'withdrawn'},paper]});
page.onLoad();page.read(data);
assert.equal(page.data.counts[0].n,1);assert.equal(page.data.counts[3].n,1);
assert.match(page.data.groups[0].rows[0].details,/3.00\/5 · Overall Assessment 4\/5/);
assert.doesNotMatch(saved,/secret|private link|never share/);
page.settings();page.edit({currentTarget:{dataset:{index:0}}});page.apply();page.read(data);
assert.equal(page.data.roles[2].n,1);page.compact();assert.equal(page.data.groups[0].rows.length,0);
page.fold({currentTarget:{dataset:{key:page.data.groups[0].key}}});assert.equal(page.data.groups[0].rows.length,1);
const before=saved;for(const invalid of ['{}','not json','{"version":1,"papers":[]}',JSON.stringify({version:1,papers:[paper,{}]})]){
 page.read(invalid);assert.equal(before,saved);
}
page.search({detail:{value:'nothing'}});assert.equal(page.data.groups.length,0);
page.onLoad();assert.equal(S.load().papers.length,2);
assert.equal(S.load().papers[0].correspondenceOverride,true);
console.log('PASS mini app import, history, dedup, private fields, scores, custom roles, compact, search, invalid input, persistence');
