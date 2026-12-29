// Run against the actual packaged Windows UI. WebView2 messages and paper
// data are local fixtures, including the refresh that races a delete action.
const {chromium}=require('playwright');
const assert=require('node:assert/strict'),path=require('node:path');
const dir=process.argv[2];
async function check(browser,desktop){
 const page=await browser.newPage({viewport:desktop?{width:395,height:510}:{width:830,height:780}});
 page.setDefaultTimeout(3500);
 const errors=[],dialogs=[];
 page.on('pageerror',e=>errors.push(e.message));
 page.on('dialog',d=>{dialogs.push(d.message());return d.accept()});
 await page.route('**/*',route=>{
   const url=new URL(route.request().url());
   return url.host==='paperdeck.local'?route.fulfill({path:path.join(dir,path.basename(url.pathname))}):route.abort();
 });
 await page.addInitScript(widget=>{
   window.chrome=window.chrome||{};
   window.chrome.webview={
     addEventListener(_,fn){window.widgetState=()=>fn({data:{kind:'widget',action:'state',desktop:widget,compact:false,opacity:75}})},
     postMessage(msg){
       const m=JSON.parse(msg);
       if(m.action==='ready')queueMicrotask(widgetState);
       if(m.action==='layout')window.layout=m;
     }
   };
   localStorage.setItem('paperdeck.auto.1',JSON.stringify({period:0,install:false}));
   localStorage.setItem('paperdeck.fontPercent',widget?'150':'100');
 },desktop);
 await page.goto('https://paperdeck.local/index.html');
 const sync=(rows,name=rows[0].source)=>page.evaluate(({name,rows})=>{
   portableEvent({kind:'result',name,reason:'ok',data:JSON.stringify({rows})});
 },{name,rows});
 const read=rows=>page.evaluate(rows=>receivePapers(JSON.stringify({rows}),rows[0].source),rows);
 const counts=()=>page.locator('#counts b').evaluateAll(nodes=>nodes.map(n=>Number(n.textContent)));
 const data=()=>page.evaluate(()=>JSON.parse(localStorage.getItem('paperdeck.local.v1')));
 const item=title=>page.locator('.paper').filter({hasText:title});
 const button=name=>page.getByRole('button',{name,exact:true});
 const right=title=>item(title).click({button:'right'});
 const permanent=async()=>{
   await button('永久删除，不再添加…').click();
   assert.equal(await page.evaluate(()=>document.activeElement.textContent),'取消');
   await button('确认永久删除').click();
 };
 const ieee={source:'IEEE',publication:'IEEE TMM',title:'Current manuscript',number:'TMM-01',status:'Submitted'};
 const old={...ieee,title:'Rejected manuscript',number:'TMM-02',status:'Rejected'};
 const first={source:'CMT',console:'Conference-A',venue:'Conference A',number:'7',title:'Conference paper A',status:'Accepted'};
 const second={...first,console:'Conference-B',venue:'Conference B',title:'Conference paper B'};
 await page.evaluate(()=>portableEvent({kind:'init',accounts:{}}));
 await read([ieee,old]);await read([first,second]);
 assert.deepEqual(await counts(),[3,1,2,1]);
 const backup=await data();
 await right(old.title);
 await page.waitForFunction(()=>window.layout?.dialog==='1');
 assert.ok(await page.locator('#modal').evaluate(m=>m.scrollWidth<=m.clientWidth+1));
 await button('临时删除').click();
 assert.deepEqual(await counts(),[3,1,2,0]);
 assert.equal((await data()).papers.length,3);
 await page.reload();
 assert.equal(await item(old.title).count(),0);
 await sync([ieee,old]);
 assert.equal(await item(old.title).count(),1);
 await item(old.title).click();
 await page.locator('#form [name=note]').fill('unsaved');
 await page.locator('#remove').click();
 await button('永久删除，不再添加…').click();
 await button('取消').click();
 assert.equal(await page.locator('#form [name=note]').inputValue(),'unsaved');
 await page.locator('#remove').click();
 await page.keyboard.press('Escape');
 assert.equal(await page.locator('#form [name=note]').inputValue(),'unsaved');
 await page.locator('#remove').click();
 await permanent();
 assert.deepEqual(await counts(),[3,1,2,0]);
 await right(first.title);await permanent();
 assert.deepEqual(await counts(),[2,1,1,0]);
 assert.equal(await item(second.title).count(),1);
 if(desktop){
   await page.locator('#compact').click();
   assert.equal(await page.locator('.widget-totals button').first().innerText(),'共 2 篇');
   await page.locator('.widget-totals button').first().click();
 }
 await page.reload();
 await sync([ieee,{...old,publication:'IEEE Transactions on Multimedia'}]);
 await sync([first,second],'CMT~'+'a'.repeat(32));
 assert.deepEqual(await counts(),[2,1,1,0]);
 assert.equal(await read([old]),true);
 assert.match(await page.locator('#notice').innerText(),/跳过 1 条/);
 await page.locator('#more').click();
 await page.locator('#transfer').fill(JSON.stringify(backup));
 await page.locator('#import').click();
 assert.match(await page.locator('#notice').innerText(),/跳过 2 条/);
 assert.deepEqual(await counts(),[2,1,1,0]);
 assert.equal(dialogs.length,1);assert.match(dialogs[0],/合并备份/);
 await page.locator('#more').click();await page.locator('#export').click();
 const exported=JSON.parse(await page.locator('#transfer').inputValue());
 assert.equal(exported.removed,undefined);assert.equal(exported.papers.length,2);
 await page.locator('#close').click();

 // One ID transition during editing and another while the right-click prompt is open.
 for(const editor of [true,false]){
   const board=editor?'paper_01':'paper_02';
   const temp={...ieee,board,number:'pending:'+board,title:'New board '+board};
   const final={...temp,number:'TP-'+board};
   await sync([temp]);
   if(editor)await item(temp.title).click();else await right(temp.title);
   await sync([final]);
   if(editor)await page.locator('#remove').click();
   await permanent();
   assert.equal(await page.locator('#modal[open]').count(),0);
   await sync([temp,final]);
   assert.equal(await item(temp.title).count(),0);
   assert.deepEqual(await counts(),[2,1,1,0]);
 }
 const provisional={...ieee,number:'pending:later',board:'later',title:'Awaiting ID'};
 await sync([provisional]);await right(provisional.title);await permanent();
 await sync([{...provisional,number:'TP-45'}]);await page.reload();
 await sync([{...provisional,number:'TP-45',board:undefined}]);
 assert.deepEqual(await counts(),[2,1,1,0]);

 // An error must not remove a paper or leave behind a hidden exclusion.
 const before=await data();
 await right(ieee.title);
 await page.evaluate(()=>{Storage.prototype.setItem=()=>{throw new Error('quota')}});
 await permanent();
 assert.match(await page.locator('#error').innerText(),/无法保存/);
 assert.deepEqual(await data(),before);
 await button('取消').click();
 assert.equal(await item(ieee.title).count(),1);
 await page.reload();await sync([ieee]);
 assert.equal(await item(ieee.title).count(),1);

 // Matching must not use a paper number, title or account across unrelated venues.
 const another={...old,title:'Another venue',publication:'IEEE TIP',status:'Submitted'};
 await sync([another]);assert.equal(await item(another.title).count(),1);
 await right(another.title);await permanent();
 for(const source of ['Springer Nature','Wiley','Taylor & Francis']){
   const p={source,number:'pending:Demo title',title:'Demo title',publication:'Demo Journal',status:'Submitted'};
   const numbered={...p,number:'J-01'};
   await sync([p]);await right(p.title);await permanent();
   assert.doesNotMatch(JSON.stringify(await data()),/Demo title/);
   await sync([numbered]);await page.reload();
   await sync([numbered,p]);
   assert.equal(await item(p.title).count(),0);
   await sync([{...numbered,number:'J-02'}]);
   assert.equal(await item(p.title).count(),1);
   await right(p.title);await permanent();
 }
 const query={source:'Elsevier',publication:'Demo Journal',number:'ABC-01R2',title:'Query fixture',status:'With Editor'};
 await read([query]);await right(query.title);await permanent();
 await read([{...query,publication:'ABC'}]);
 assert.equal(await item(query.title).count(),0);
 const other=[1,2].map(i=>({source:'OpenReview',venue:'Demo '+i,console:'demo/'+i,number:'9',title:'Review '+i,status:'Submitted'}));
 await sync(other);await right(other[0].title);await permanent();await sync(other);
 assert.equal(await item(other[0].title).count(),0);
 assert.equal(await item(other[1].title).count(),1);

 // Removing the owner of a manual "count separately" rule must not
 // collapse the other two same-title papers into one.
 await page.evaluate(()=>{
   const group=[1,2,3].map(i=>Deck.clean({id:'manual-'+i,source:'其他',venue:'Trial '+i,title:'Shared title',number:'D'+i,status:'pending',note:'note '+i}));
   save(Deck.applyTransfers(group,[{ids:group.map(r=>r.id),selected:1}]));
 });
 await page.locator('.paper').filter({hasText:'D1'}).click({button:'right'});
 await button('临时删除').click();
 assert.deepEqual(await counts(),[2,2,0,0]);
 assert.deepEqual((await data()).papers.map(r=>r.note),['note 2','note 3']);
 await page.locator('#search').fill('Shared title');
 for(const n of [2,3]){
   await page.locator('.paper').filter({hasText:'D'+n}).click({button:'right'});
   await button('临时删除').click();
 }
 assert.equal(await page.locator('#search').inputValue(),'');
 assert.equal(await page.locator('#empty').isVisible(),true);
 assert.deepEqual(await counts(),[0,0,0,0]);
 assert.deepEqual(errors,[]);
 console.log('PASS',desktop?'widget':'window','deletion, cancel, counts, sync, reassignment, backup, restart, storage failure and same-title groups');
 await page.close();
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking','--disable-extensions']});
 try{for(const desktop of [false,true])await check(browser,desktop)}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
