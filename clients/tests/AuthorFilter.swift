import AppKit
import WebKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

class RoleTest: NSObject, WKNavigationDelegate {
    var window: NSWindow!
    var view: WKWebView!
    var cases = [("web",320),("windows/assets/ui",1024),("android/assets/ui",360),("ios",390)]
    func next(){
        guard !cases.isEmpty else { print("PASS all client role controls");exit(0) }
        let (path,width) = cases.removeFirst()
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let mock = "window.chrome={webview:{postMessage:()=>{}}};window.PaperDeck={post:()=>{}};"
        config.userContentController.addUserScript(WKUserScript(source:mock,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        view=WKWebView(frame:NSRect(x:0,y:0,width:width,height:1000),configuration:config)
        window=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=view
        view.navigationDelegate=self
        view.load(URLRequest(url:URL(string:CommandLine.arguments[1]+"/"+path+"/")!))
    }
    func webView(_ webView: WKWebView,didFinish navigation: WKNavigation!) {
        let script = #"""
const get=s=>document.querySelector(s), all=s=>[...document.querySelectorAll(s)];
const check=(v,name)=>{if(!v)throw Error(document.documentElement.dataset.platform+' '+name)};
const role=i=>all('#roles button')[i].click(), visible=()=>all('.paper strong').map(x=>x.textContent).sort().join(',');
const row=(title,status,authors,corresponding=[],id=title)=>({title,id,status,venue:'Example',source:'IEEE',authors,corresponding});
const base=[row('A','pending',['Me','B','C'],['Me']),row('B','accepted',['A','Me','C']),row('C','accepted',['B','Me']),
 row('D','rejected',['Me']),row('E','withdrawn',['Me']),{...row('F','pending',['Other']),'role':'通讯或尾作者'}];
if(platform==='windows'||platform==='android'){
 check(all('.auto-card .sync-row').length===2 && all('.sync-cell').length===3,'two status rows');
}
check(!get('#author-start').hidden,'first-run author guide');
const entry=get('#author-start input');
check(entry.placeholder==='请填写你的名字','author prompt');
entry.value='Me';get('#author-start .primary').click();
check(author==='Me' && get('#author-start').hidden,'author saved');
save(Deck.merge([],base),'Me');
check(all('#roles button').length===5,'legacy');
get('#expand').click();check(!visible(),'folded');
role(0);check(visible()==='A','first');
role(1);check(visible()==='B,C','second');
role(2);check(visible()==='A','corresponding');
role(3);check(visible()==='C','last');
role(4);check(visible()==='F','legacy');
role(4);check(!visible(),'restore disclosure');
get('#expand').click();role(1);
check(get('#roles [aria-pressed=true]').textContent.includes('2'),'badge');
get('#search').value='B';get('#search').dispatchEvent(new Event('input'));
check(visible()==='B','search');
get('#search').value='';get('#search').dispatchEvent(new Event('input'));
save(Deck.merge(records,[row('G','pending',['A','Me','C'])]));
check(visible()==='B,C,G','refresh');
all('#counts button')[1].click();check(visible()==='G','pending');
get('.reset-role').click();check(visible()==='A,F,G','status preserved');
all('#counts button')[0].click();check(visible()==='A,B,C,D,E,F,G','restored');
role(2);
check(get('#roles').scrollWidth<=get('#roles').clientWidth+1,'overflow');
get('#more').click();
const name=get('#settings input[name=author]');
check(name.value==='Me' && name.placeholder==='请填写你的名字','prefs field');
const openPapers=()=>get('#correspondence').click(), boxes=()=>all('#paper-options input');
openPapers();
check(get('#correspondence-sheet').open && boxes().length===5 && boxes()[0].checked,'initial detection');
boxes()[1].click();get('#paper-cancel').click();openPapers();
check(!boxes()[1].checked,'cancel');
get('#paper-history').click();check(boxes().length===7,'include history');
boxes()[0].click();boxes()[1].click();
const search=get('#paper-query');search.value='Example';search.dispatchEvent(new Event('input'));
check(!boxes()[0].checked && boxes()[1].checked,'edit across search');
search.value='missing';search.dispatchEvent(new Event('input'));check(!boxes().length,'search');
get('#paper-save').click();
check(visible()==='B','filter after edit');
check(JSON.parse(localStorage.getItem(key)).papers.find(p=>p.title==='A').correspondenceOverride===false,'saved suppression');
openPapers();check(!boxes()[0].checked && boxes()[1].checked,'reopen');
get('#paper-reset').click();get('#paper-save').click();check(visible()==='A','reset');
check(get('#conference-zone').value==='AoE','initial timezone');
get('#conference-zone').value='Asia/Shanghai';
name.value='Another；B';get('#settings button[type=submit]').click();
check(author==='Another；B' && !roleFilter && JSON.parse(localStorage.getItem(key)).author===author,'name changed');
check(Deck.describe(records,author).find(p=>p.title==='C').authorRoles.includes('第一作者'),'recount');
await new Promise(r=>setTimeout(r,80));
get('#more').click();
check(get('#conference-zone').value==='Asia/Shanghai' && JSON.parse(localStorage.getItem(key)).conferenceZone==='Asia/Shanghai','saved zone');
const cvpr={...row('CVPR Sample','pending',['Me']),source:'OpenReview',venue:'CVPR 2027'};
const article={...row('Journal Sample','pending',['Me']),venue:'IEEE Transactions on Multimedia',number:'J-12345-2026'};
const arr={...cvpr,id:'arr',title:'ARR Sample',venue:'ACL ARR 2026 年 10 月',score:'OA 3/5'};
save(Deck.merge(records,[cvpr,article,arr]));
const journal=all('.group').find(g=>g.textContent.includes('Journal Sample'));
check(journal.innerText.includes('J-12345-2026') && journal.innerText.includes(innerWidth>=520?'IEEE Transactions on Multimedia':'TMM'),'responsive journal');
const oa=get('.score-label');
check(oa.innerText==='Overall Assessment' && oa.getClientRects().length===1,'single-line assessment');
const dates=all('.conference-dates summary').find(node=>node.closest('.group').textContent.includes('CVPR Sample'));
check(dates.textContent.includes('02/02 04:00') && dates.textContent.includes(' | Notification 2027/02/25'),'conference conversion');
const line=[...dates.querySelectorAll('span')].find(node=>node.clientHeight>0 || node.getClientRects().length);
check(line.innerText.includes(' | Notification ') && line.getClientRects().length===1 && line.scrollWidth<=line.clientWidth+1,'inline dates '+JSON.stringify([line.className,line.innerText,line.clientWidth,line.scrollWidth,line.getClientRects().length,getComputedStyle(line).fontSize]));
check(getComputedStyle(get('#add')).backgroundColor==='rgb(255, 121, 171)','rose primary');
get('#close').click();
await new Promise(r=>setTimeout(r,80));
save(Deck.merge([],[row('Same: paper','accepted',['Me'],[],'1'),row('Same paper','pending',['Other'],[],'2')]));
for(const [choice,total,expected] of [[1,2,0],[3,1,1],[0,1,3]]){
  get('#more').click();
  const sel=get('.transfer-controls select');
  check(sel && +sel.value===expected,'saved transfer selection');
  get('.transfer-controls').open=true;
  check(sel.clientWidth>0 && sel.getBoundingClientRect().right<=innerWidth,'transfer picker width');
  sel.value=String(choice);sel.dispatchEvent(new Event('change'));
  get('#settings button[type=submit]').click();
  await new Promise(r=>setTimeout(r,80));
  check(+get('#counts b').textContent===total,'same-title count');
  const active=Deck.describe(records,author).filter(r=>r.active).map(r=>r.id).join(',');
  check(active===(choice===1?'1,2':choice===3?'2':'1'),'same-title winner');
}
get('#more').click();
const feedbackButton=all('.support-links button').find(b=>b.textContent==='反馈');
check(feedbackButton,'feedback menu');
if(platform==='web'){
  feedbackButton.click();
  check(get('iframe.feedback-sheet').getAttribute('src')==='/feedback/','hosted feedback sheet');
}
if(platform==='windows'||platform==='android'){
  // A headless WKWebView has no front window. Model foreground and background explicitly.
  let hidden=false;
  Object.defineProperty(document,'hidden',{get:()=>hidden});
  const messages=[], send=s=>messages.push(JSON.parse(s));
  if(platform==='windows')window.chrome.webview.postMessage=send;
  else window.PaperDeck.post=send;
  const wait=()=>new Promise(r=>setTimeout(r,65));
  window.portableEvent({kind:'init',accounts:{},hasPin:false});
  check(!get('#account-lock')&&!messages.some(m=>m.cmd==='authorize'),'unlocked ordinary settings');
  get('.auto-settings .wide').click();
  check(get('#account-lock')&&all('#account-lock input').length===2,'create app password');
  all('#account-lock input').forEach(i=>i.value='abc');
  get('#account-lock').requestSubmit();
  check(!messages.some(m=>m.cmd==='authorize'),'short password');
  all('#account-lock input').forEach(i=>i.value='mock-app-pin');
  get('#account-lock').requestSubmit();
  const request=messages.find(m=>m.cmd==='authorize');
  check(request?.mode==='setup'&&request.name==='OpenReview','native setup');
  window.portableEvent({kind:'editor',ticket:request.ticket,name:request.name,hasPin:true,username:'mock-user',password:'mock-site-password'});
  check(get('.credential-line input')?.type==='password'&&get('.credential-line input').value==='mock-site-password','protected editor');
  get('.credential-line button').click();
  check(get('.credential-line input').type==='text','reveal');
  get('#close').click();await wait();
  check(!get('.credential-line')&&messages.some(m=>m.cmd==='lock'&&m.ticket===request.ticket),'closed editor');
  get('#more').click();get('.auto-settings .wide').click();
  check(all('#account-lock input').length===1,'locked again');
  window.portableEvent({kind:'editor',ticket:request.ticket,name:request.name,hasPin:true,password:'mock-site-password'});
  check(!get('.credential-line')&&get('#account-lock'),'stale unlock rejected');
  get('#account-lock input').value='wrong';
  get('#account-lock').requestSubmit();
  const denied=messages.filter(m=>m.cmd==='authorize').pop();
  window.portableEvent({...denied,kind:'pinError',hasPin:true});
  check(!get('.credential-line')&&get('#error').textContent.length,'failed auth');
  hidden=true;document.dispatchEvent(new Event('visibilitychange'));await wait();
  check(!modal.open&&!get('#account-lock'),'relock on background');
  hidden=false;document.dispatchEvent(new Event('visibilitychange'));
  get('#refresh-now').click();
  check(!get('#account-lock')&&!JSON.stringify(localStorage).includes('mock-'),'refresh has no editor or persisted passwords');
  check(modal.open && get('#view .source') && !get('#account-lock'),'connection options on first refresh');
  get('#close').click();await wait();
  check(getComputedStyle(get('.auto-card')).position==='fixed','fixed sync status');
  get('.sync-cell').click();
  check(get('#view').textContent.includes('官网'),'status links');
  get('#close').click();await wait();
  save(Deck.merge([],[cvpr,article,arr]));
  if(platform==='windows'){
    check(all('.paper-columns').length===2 && get('.with-oa .paper-columns').textContent.includes('Overall Assessment'),'table headers');
    check(get('.with-oa .assessment .score-value').innerText==='3/5','assessment with denominator');
    get('#compact').click();
    check(!visible() && get('.breakdown').textContent.includes('×1'),'desktop overview');
    get('#compact').click();check(visible().includes('ARR Sample'),'desktop restore');
  }else{
    await wait();check(get('.summary-stats b').textContent==='3','compact header count');
    get('#more').click();
    const slider=get('#font-size');slider.value=130;slider.dispatchEvent(new Event('input'));
    check(document.documentElement.classList.contains('large-text') && localStorage.getItem('paperdeck.fontPercent')==='130','mobile font persistence');
    get('#font-reset').click();check(+slider.value===100,'reset font');
  }
}
return document.documentElement.dataset.platform+' '+innerWidth;
"""#
        webView.callAsyncJavaScript(script,arguments:[:],in:nil,in:.page) { result in
            switch result {
            case .success(let result):print("PASS",result);self.next()
            case .failure(let err):print((err as NSError).userInfo);exit(2)
            }
        }
    }
}
let tests=RoleTest()
tests.next()
DispatchQueue.main.asyncAfter(deadline:.now()+45){print("timeout");exit(1)}
app.run()
