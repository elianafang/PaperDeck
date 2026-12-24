import AppKit
import WebKit
let app=NSApplication.shared
app.setActivationPolicy(.prohibited)
class Test: NSObject, WKNavigationDelegate {
    var window:NSWindow!
    var browser:WKWebView!
    var tests=[(String,Int)]()
    func next(){
        if tests.isEmpty { print("PASS interactive preview");exit(0) }
        let (path,w)=tests.removeFirst()
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        browser=WKWebView(frame:NSRect(x:0,y:0,width:w,height:1800), configuration:config)
        window=NSWindow(contentRect:browser.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=browser
        browser.navigationDelegate=self
        browser.load(URLRequest(url:URL(string:CommandLine.arguments[1]+path)!))
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
        let script = #"""

const el=s=>document.querySelector(s), click=s=>el(s).click();
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const lang=document.documentElement.lang.slice(0,2);
const check=(cond,name)=>{if(!cond)throw Error(lang+' '+innerWidth+' '+name)};
check(lang===location.pathname.split('/')[1]&&el('#language').value===lang,'route and selector');
check(document.querySelectorAll('#questions details').length>=10,'FAQ');
const width=()=>check(document.documentElement.scrollWidth<=innerWidth+1,'document overflow '+document.documentElement.scrollWidth);
width();
const text=s=>el(s).innerText;
check(!el('#download,.package,.digest,.download'),'retired download panel');
const downloads=[...document.querySelectorAll('.mac-download')];
check(downloads.length===2&&el('header .mac-download')&&el('.intro .mac-download'),'header and primary downloads');
for(const [os,suffix] of Object.entries({windows:'-windows-x64.zip',android:'-android.apk',ios:'/app/',mac:'-mac.zip'})){
  click('[data-device="'+os+'"]');
  check(document.body.dataset.os===os&&downloads.every(a=>a.href.endsWith(suffix)&&a.hasAttribute('download')===(os!=='ios')),'download target '+os);
  const badge=el('.intro .platform');
  check(badge.getClientRects().length>0 && el('#system-name').textContent.length>0,'device line '+os);
  if(lang==='zh')check(el('#system-name').textContent===({mac:'macOS 15+',windows:'Windows 10 / 11',android:'Android 8.0+',ios:'iOS · 网页 App'})[os],'uniform platform name '+os);
  const expectedVersion=os==='ios'?'1.2.12':os==='mac'?release.version:packages[os].version;
  check(badge.querySelector('.version').textContent==='v'+expectedVersion+' Beta','version '+os);
  check(el('#platforms [aria-pressed="true"]').dataset.device===os,'selected platform '+os);
  if(lang==='zh'){
    const guideText=el('#tour-steps').textContent;
    check(guideText.includes(os==='mac'?'跟踪的作者姓名':'保存姓名'),'name instructions '+os);
    if(os!=='ios')check(el('.tour-stage .author-field')?.textContent==='请填写你的名字','author field '+os);
  }
  if(os==='ios')check(el('.intro .hint').textContent.includes('Safari'),'iOS hint');
  else check(el('.intro .hint').textContent.includes('MB'),'size '+os);
  const guide=el('#walkthrough'), scene=()=>el('.tour-scene:not([hidden])');
  const mac=os==='mac', n=mac?4:3;
  const visible=()=>!guide.hidden&&!el('#device-guide').hidden&&guide.offsetHeight>0&&scene()&&el('#tour-brief').offsetHeight>0;
  const within=()=>check(guide.scrollWidth<=guide.clientWidth+1&&scene().scrollWidth<=scene().clientWidth+2,os+' guide overflow '+innerWidth);
  check(visible()&&guide.dataset.platform===os,os+' guide');
  if(lang==='zh')check(text('#install .eyebrow')==='安装引导'&&el('#tour-brief').nextElementSibling===guide,'summary above guide');
  check(document.querySelectorAll('.tour-track button').length===n,'step count');
  within();
  if(lang!=='zh'){
    for(let k=0;k<n;k++){
      within();width();
      check(text('#tour-count').includes(String(k+1)),'step number');
      click('#tour-next');
    }
    click('#tour-skip');check(text('#tour-count').includes(String(n)),'skip');
    continue;
  }
  if(mac){
    check(text('#tour-brief').includes('「仍要打开」')&&text('#guide-title')==='把 PaperDeck 装到 Mac','Mac title and brief');
    click('#tour-next');click('#try-open');click('#confirm-open');within();
    check(text('#tour-count').includes('第 3 步'),'Mac confirmation');
    click('#tour-next');
  } else {
    for(let i=0;i<n;i++){
      check(text('#tour-count').includes('第 '+(i+1)+' 步'),os+' action '+i);
      within();
      scene().querySelector('button').click();
    }
    check(scene().querySelector('button').disabled,os+' feedback');
  }
  check(visible()&&text('#tour-next').includes('重新演示'),os+' remains expanded');
  click('#tour-next');check(visible()&&text('#tour-count').includes('第 1 步'),os+' replay');
  click('#tour-skip');check(visible()&&text('#tour-count').includes('第 '+n+' 步'),os+' skip');
  if(!mac)check(!scene().querySelector('button').disabled,'reset action');
  click('#tour-back');check(visible()&&text('#tour-count').includes('第 '+(n-1)+' 步'),os+' back');
  click('.tour-track button');check(visible()&&text('#tour-count').includes('第 1 步'),os+' first step');
}
check(el('#walkthrough').classList.contains('interactive'),'installation tour');
const scene=el('.scene'),demo=el('.demo');
function checkSizeIcon(expanded){
  const control=el('#compact'), icon=el('#compact .size-icon');
  check(control.getAttribute('aria-expanded')===String(expanded),'size button state');
  check(icon && icon.getBoundingClientRect().width>=14,'size icon visible');
  check(getComputedStyle(control,'::before').content==='none','no legacy disclosure arrow');
  for(const key of ['shrink','restore']){
    const visible=getComputedStyle(icon.querySelector('.'+key)).display!=='none';
    check(visible===(expanded===(key==='shrink')),'direction '+key);
  }
}
checkSizeIcon(true);
el('#compact .size-icon').dispatchEvent(new MouseEvent('click',{bubbles:true}));
checkSizeIcon(false);
check(document.querySelectorAll('#mini .mini-source').length===3,'three sources');
check(text('#mini').includes('CVPR 2027 ×4')&&text('#mini').includes('ARR 2026.10 ×3')&&text('#mini').includes('TMM ×2'),'mini distribution');
check(getComputedStyle(el('.quantity')).color==='rgb(255, 166, 199)','accent');
check(el('.demo').scrollWidth<=el('.demo').clientWidth+1,'compact width');
for (const role of ['first','second','corresponding','last']) {
  const selector='#mini [data-filter="'+role+'"]';
  click(selector);
  check(el(selector).getAttribute('aria-pressed')==='true','selection');
  check(parseInt(text('#compact-title'))==={first:4,second:3,corresponding:3,last:2}[role],'role total '+role);
  check(el('.demo').scrollWidth<=el('.demo').clientWidth+1,'filtered width');
  click(selector);
}
click('#mini [data-filter="corresponding"]');
click('#compact');
check(el('#inventory [data-filter="corresponding"]').getAttribute('aria-pressed')==='true','restore role');
click('#reset');click('#compact');
click('#refresh');await wait(940);
check(text('#mini-totals').includes('8') && text('#mini-totals').includes('4'),'mini refresh');
click('#reset');click('#compact');
click('#compact');
checkSizeIcon(true);
for(const selector of ['#row-cvpr .schedule','#row-arr .schedule']) {
 const line=[...el(selector).children].find(x=>x.getClientRects().length);
 check(line && line.innerText.includes(' | Notification ') && !line.innerText.includes('开放'),'one-line labels '+selector);
 check(line.scrollWidth<=line.clientWidth+1 && line.getBoundingClientRect().height<22,'schedule overflow '+selector+' '+line.scrollWidth+' / '+line.clientWidth);
}
function fit(label) {
 const bounds=demo.getBoundingClientRect(), caption=el('.caption').getBoundingClientRect();
 if(label==='details'){
   const oa=el('#body-arr .detail-head .score small');
   check(oa.scrollWidth<=oa.clientWidth+1 && oa.getBoundingClientRect().height<19,'assessment wrapping');
   const name=el('#body-ieee .paper small .journal-name');
   const css=getComputedStyle(demo);
   const contentWidth=bounds.width-parseFloat(css.paddingLeft)-parseFloat(css.paddingRight)-parseFloat(css.borderLeftWidth)-parseFloat(css.borderRightWidth);
   check((name.getClientRects().length===0)===(contentWidth<=359),'journal width '+contentWidth+' '+getComputedStyle(name).display);
   check(name.parentElement.innerText.includes('TMM-1208-2026'),'journal ID');
   check(el('#meta-7').textContent.includes('IEEE TMM'),'journal details');
 }
 check(bounds.bottom<=caption.top+1,label+' caption overlap '+(bounds.bottom-caption.top));
 check(demo.scrollWidth<=demo.clientWidth+1,label+' overflow');
 check(el('#submissions').scrollWidth<=el('#submissions').clientWidth+1,label+' list too wide');
}
if(lang!=='zh'){
  check(text('#row-cvpr').includes('2027')&&text('#row-arr').includes('2026'),'years');
  check(text('.summary').includes('12'),'total');fit('summary');
  click('#expand');fit('details');
  click('#paper-6');check(text('#meta-6').includes('2026'),'details');
  click('#compact');fit('mini');click('#compact');click('[data-filter="first"]');fit('filter');
  click('#reset');click('#refresh');await wait(930);
  check(text('#stamp').includes('CVPR 2027'),'refresh');
  click('#reset');width();
  return [innerWidth,0,0,innerWidth,Math.min(920,el('.hero').getBoundingClientRect().bottom)];
}
check(text('#row-cvpr').includes('CVPR 2027')&&text('#row-arr').includes('ACL ARR 2026 年 10 月'),'year');
check(text('.summary').includes('共 12 篇')&&text('.summary').includes('9 在投')&&text('.summary').includes('3 录用'),'counts');
check(text('#row-conference').includes('7 篇'),'conference total');
check(el('#sync-times').children.length===2,'timestamps');
fit('start');
click('#expand');check(el('#expand').getAttribute('aria-expanded')==='true','expand');
check(el('#body-arr').innerText.includes('Overall Assessment'),'scores');
check(document.querySelectorAll('.historical').length===2,'closed');
fit('details');
click('#paper-6');check(text('#meta-6').includes('2026 年 10 月'),'detail year');
click('#compact');check(el('#inventory').hidden&&text('#mini-totals').includes('在投')&&text('#mini').includes('IEEE'),'mini');
click('#compact');click('[data-filter="first"]');check(!el('.historical')&&document.querySelectorAll('.paper').length===4,'roles');
click('#reset');click('#refresh');await wait(960);check(text('#stamp').includes('CVPR 2027')&&text('.summary').includes('8 在投'),'refresh');fit('refresh');
click('#reset');await wait(180);
return [innerWidth,scene.getBoundingClientRect().x,scene.getBoundingClientRect().y,scene.clientWidth,scene.clientHeight,el('#submissions').scrollHeight-el('#submissions').clientHeight];
"""#
        webView.callAsyncJavaScript(script, arguments:[:], in:nil, in:.page){ result in
          switch result{
          case .success(let label):print("PASS",label)
            let data=label as! [NSNumber]
            if CommandLine.arguments.count<3 || CommandLine.arguments[2]=="--languages" { self.next();return }
            let config=WKSnapshotConfiguration()
            config.rect=CGRect(x:data[1].doubleValue,y:data[2].doubleValue,width:data[3].doubleValue,height:data[4].doubleValue)
            config.snapshotWidth=data[3]
            webView.takeSnapshot(with:config){img,_ in
                if let raw=img?.tiffRepresentation,let png=NSBitmapImageRep(data:raw)?.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:CommandLine.arguments[2]+"/demo-"+(webView.url?.pathComponents.last ?? "")+"-"+data[0].stringValue+".png"))
                }
                self.next()
            }
          case .failure(let error):print((error as NSError).userInfo);exit(2)
          }
        }
    }
}
let t=Test()
t.tests=[("/zh/",1280),("/zh/",390),("/zh/",320),("/zh/",980),("/zh/",768)]
if CommandLine.arguments.contains("--languages"){
  t.tests=[]; for lang in ["en","ko","ja","hi","fr","de","ru"] { for width in [1280,320,860] { t.tests.append(("/"+lang+"/",width)) } }
}
t.next()
DispatchQueue.main.asyncAfter(deadline:.now()+175){print("UI timeout");exit(1)}
app.run()
