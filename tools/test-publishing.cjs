// Offline layout tests. Run with Node + Playwright; no web session or credentials.
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const reader=require('node:fs').readFileSync(__dirname+'/../source/IEEEPublishing.js','utf8');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_BIN,headless:true});
 try {
 const page=await browser.newPage();
 await page.route('**/*',route=>route.abort());
 const invoke=()=>page.evaluate(reader=>{
    const run=new Function('location','return '+reader);
    const result=run({origin:'https://publishingportal.ieee.org',pathname:'/app/dashboard'});
    const state=document[Symbol.for('paperdeck.publishing')];
    if (state) state.since=0;
    return result;
 },reader);
 const card=(id)=>'<article><h3>Example of a long article title</h3><p>IEEE Journal</p><p>Manuscript ID: '+id+'</p><p>Under Review</p></article>';
 await page.setContent('<main><section><h2>My Submissions</h2>'+card("TMM-12345")+'<button onclick="document.querySelector(\'article\').innerHTML=document.querySelector(\'article\').innerHTML.replace(\'12345\',\'98765\');this.disabled=true">Next page</button></section><section><h2>Reviewer</h2>'+card("RO-12345")+'</section></main>');
 assert.equal(await invoke(),'');
 assert.equal(await invoke(),'loading-pages');
 assert.equal(await invoke(),'');
 const data=JSON.parse(await invoke());
 assert.deepEqual(data.map(v=>v.number),['TMM-12345','TMM-98765']);
 assert.equal(data[0].publication,'IEEE Journal');
 await page.goto('about:blank');
 await page.setContent('<main><h2>Author Activity</h2><table><thead><tr><th>Manuscript ID</th><th>Article title</th><th>Publication</th><th>Status</th><th>Submission Date</th></tr></thead><tbody><tr><td>TJ-2026-123</td><td>Test</td><td>Journal</td><td>Accepted</td><td>2026-06-22</td></tr></tbody></table></main>');
 await invoke();
 const [item]=JSON.parse(await invoke());
 assert.equal(item.title,'Test');assert.equal(item.status,'Accepted');assert.ok(item.submittedAt>0);
 await page.goto('about:blank');
 const board=Array.from({length:29},(_,i)=>'<div><header><h4>'+(i<22?'Under Review':'Rejected')+'</h4><span>T-SP-'+(11000+i)+'-2026</span></header><div>Example title '+i+'</div><div>IEEE Test Journal</div><div>Created</div><div>02 Dec 2026</div><div>Received</div><div>24 Dec 2026</div><button>EX</button><a href="#">View Submission</a></div>').join('');
 await page.setContent('<main><button role="tab" aria-selected="true" aria-controls="mine">My Manuscripts</button><button role="tab" aria-selected="false">My Reviews</button><div id="mine" role="tabpanel">'+board+'</div></main>');
 await invoke();
 const all=JSON.parse(await invoke());
 assert.equal(all.length,29);assert.equal(all.filter(a=>a.status==='Rejected').length,7);
 assert.equal(all[0].title,'Example title 0');assert.equal(all[0].submittedAt,Date.parse("24 Dec 2026")/1000);
 await page.setContent('<main><h2>Reviewer</h2>'+card("R-7654")+'</main>');
 assert.equal(await invoke(),'');
 console.log('PASS author cards, reviewer exclusion, pagination, table and date');
 } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
