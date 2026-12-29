// Offline integration test. Use the iOS dashboard bundle in a disposable macOS WebKit store.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import WebKit

#if os(macOS)
@main
#endif
struct WidgetLinks {
    #if os(macOS)
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        try await run(assets:URL(fileURLWithPath:CommandLine.arguments[1]))
    }
    #endif
    @MainActor static func run(assets:URL,show:(WKWebView)->Void = {_ in}) async throws {
        try await verifyBackups(assets:assets,show:show)
        let legacy = try JSONDecoder().decode(Digest.self,from:JSONEncoder().encode(Digest()))
        precondition(legacy.textScale==1 && Digest(fontPercent:130).textScale==1.3)
        for route in WidgetRoute.allCases { precondition(WidgetRoute(url:route.url)==route) }
        for bad in ["https://pending","paperdeck://first?name=x","paperdeck://last/extra",
                    "paperdeck://unknown","paperdeck://user@refresh","paperdeck://connect/ieee"] {
            precondition(WidgetRoute(url:URL(string:bad)!) == nil)
        }
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web=WKWebView(frame:CGRect(x:0,y:0,width:375,height:812),configuration:config)
        show(web)
        let ui=assets.appendingPathComponent("ui")
        web.loadFileURL(ui.appendingPathComponent("index.html"),allowingReadAccessTo:ui)
        for _ in 0..<100 {
            if (try? await web.evaluateJavaScript("typeof window.showWidgetList")) as? String == "function" {break}
            try await Task.sleep(nanoseconds:100_000_000)
        }
        let navigation=try await web.callAsyncJavaScript("""
            if($('connections')||$('sources')||$('foot')||$('begin')||!$('empty-copy').textContent.includes('刷新'))return 'empty state';
            if(!document.querySelector('header #sync-all')||!document.querySelector('.summary-sync'))return 'refresh missing';
            const mainRefresh=$('sync-all'),events=[];
            const original=mainRefresh.onclick;
            try {
                mainRefresh.onclick=()=>events.push('refresh');
                mainRefresh.click();
                document.querySelector('.summary-sync').click();
                window.busySync(true);
                document.querySelector('.summary-sync').click();
                if(events.length!==2)return 'refresh routing';
            } finally {window.busySync(false);mainRefresh.onclick=original}
            $('more').click();
            if(!document.querySelector('#settings .account-link')||!$('elsevier-once'))return 'settings';
            const settings=$('settings'),account=settings.querySelector('.account-link');
            const once=$('elsevier-once'),failures=[];
            settings.elements.author.value='Unsaved Name';
            const zone=settings.elements.conferenceZone;
            zone.selectedIndex=1;
            window.busySync(true);
            if(!account.disabled||!once.disabled)failures.push('busy actions');
            window.busySync(false);
            if(account.disabled||once.disabled)failures.push('stuck actions');
            account.click();
            if(!modal.open||$('settings')!==settings)failures.push('account lost draft');
            if(!modal.open)$('more').click();
            $('elsevier-once').click();
            const input=document.querySelector('#tracker-once [data-els=link]');
            if(!input)failures.push('Elsevier entry');
            if(!modal.open||$('settings')!==settings||settings.elements.author.value!=='Unsaved Name'||zone.selectedIndex!==1)
                failures.push('Elsevier lost draft');
            if($('settings')&&input){
                input.value='https://example.org/';
                const submit=[...$('tracker-once').querySelectorAll('button')].find(b=>b.textContent==='打开链接');
                submit?.click();
                if(!modal.open||!submit||!$('tracker-once').querySelector('[role=alert]')?.textContent)failures.push('invalid link handling');
                window.busySync(true);
                if(!submit?.disabled)failures.push('concurrent link');
                window.busySync(false);
                $('elsevier-once').click();
                if(!$('tracker-once').hidden||input.value)failures.push('link retained');
            }
            if(failures.length) return failures.join(', ');
            const closed=new Promise(resolve=>modal.addEventListener('close',resolve,{once:true}));
            $('close').click();await closed;
            return 'ok';
            """,arguments:[:],in:nil,contentWorld:.page)
        guard navigation as? String=="ok" else {print("FAIL compact navigation",navigation as Any);exit(1)}
        print("PASS header refresh, account and Elsevier draft protection, invalid links and busy guard")
        _ = try await web.evaluateJavaScript("""
            save(Deck.roles.map((role,i)=>Deck.clean({title:'Test '+i,venue:'Demo',source:'IEEE',
                id:String(i),role,status:i%2?'accepted':'pending'})).concat([
                Deck.clean({title:'Past',venue:'Demo',source:'IEEE',id:'4',role:Deck.roles[0],status:'withdrawn'})]));
            $('search').value='nothing';
            $('compact').click();
        """)
        func check(_ route:WidgetRoute,_ expected:String) async throws {
            let result=try await web.callAsyncJavaScript("""
                if(!window.showWidgetList(action))return 'ignored';
                return Array.from(document.querySelectorAll('.paper strong'),n=>n.textContent).sort().join(',');
                """, arguments:["action":route.rawValue],in:nil,contentWorld:.page)
            guard result as? String == expected else {
                print(route, "expected",expected,"got",String(describing:result));exit(1)
            }
        }
        try await check(.pending,"Test 0,Test 2")
        try await check(.accepted,"Test 1,Test 3")
        for (i,route) in WidgetRoute.roles.enumerated(){
            try await check(route,"Test \(i)")
            try await check(route,"Test \(i)")
        }
        try await check(.refresh,"ignored")
        try await check(.overview,"Past,Test 0,Test 1,Test 2,Test 3")
        let draft=try await web.callAsyncJavaScript("""
            $('add').click();
            $('form').elements.title.value='Unsaved';
            window.showWidgetList('pending');
            window.showWidgetList('accepted');
            if(!modal.open || $('form').elements.title.value!=='Unsaved' || filter!==0)return false;
            const closed=new Promise(resolve=>modal.addEventListener('close',()=>resolve(filter===2),{once:true}));
            $('close').click();
            return await closed;
            """,arguments:[:],in:nil,contentWorld:.page)
        guard draft as? Bool == true else {print("FAIL editor handoff");exit(1)}
        let handoffSettings=try await web.callAsyncJavaScript("""
            const afterClose=()=>new Promise(resolve=>modal.addEventListener('close',resolve,{once:true}));
            $('more').click();
            document.querySelector('.text-size-row .larger').click();
            const changed=afterClose();
            window.showWidgetList('overview');
            if(modal.open || filter!==0 || localStorage.getItem('paperdeck.fontPercent')!=='105')return 'font handoff';
            await changed;
            const edits=[
              ()=>$('settings').elements.author.value='New Author',
              ()=>$('settings').elements.conferenceZone.selectedIndex=1,
              ()=>$('transfer').value='pasted draft',
              ()=>{$('elsevier-once').click();$('tracker-once').querySelector('input').value='draft'}
            ];
            for(const edit of edits){
              $('more').click();
              edit();
              window.showWidgetList('accepted');
              if(!modal.open||filter!==0)return 'lost edits';
              const closed=afterClose();
              $('close').click();await closed;
              if(filter!==2)return 'queued selection';
              window.showWidgetList('overview');
            }
            $('more').click();
            $('font-reset').click();
            const closing=afterClose();
            window.showWidgetList('pending');
            if(modal.open||filter!==1)return 'clean settings';
            await closing;
            return 'ok';
            """,arguments:[:],in:nil,contentWorld:.page)
        guard handoffSettings as? String=="ok" else {print("FAIL widget settings handoff",handoffSettings as Any);exit(1)}
        print("PASS widget handoff after autosaved font size, draft name, time zone, backup and tracker")
        let journals=try await web.callAsyncJavaScript("""
            window.showWidgetList('overview');
            const root=s=>document.querySelector('.source-section[data-source="'+s+'"]');
            const select=q=>[...document.querySelectorAll(q)];
            const ieee=()=>root('IEEE').querySelector('.source-toggle');
            const refs=()=>[...root('IEEE').querySelectorAll('.paper strong')].map(e=>e.textContent).join(',');
            save(['Big Data','Multimedia','Multimedia','Big Data'].map((title,i)=>Deck.clean({title:'Demo '+i,
                venue:'IEEE Transactions on '+title,source:'IEEE',number:['TBD-1','MM-1','MM-2','TBD-2'][i],
                date:['2026-02-01','2026-01-01','2026-03-01',''][i],id:String(i),status:i?'pending':'rejected'}))
              .concat(['CVPR 2027','ACL ARR 2026 October'].map((venue,i)=>Deck.clean({venue,id:'c'+i,
                 title:'Test '+i,source:'OpenReview',status:'pending',authors:i?['Lin Han','Lee Amy']:['Amy Lee','Bo Yu'],
                 corresponding:i?['Amy Lee']:[]}))), 'leeamy');
            if(select('.source-section').length!==2 || select('.venue-group').length!==2 ||
               refs()!=='Demo 2,Demo 0,Demo 1,Demo 3' || root('IEEE').querySelectorAll('.row').length!==1 ||
               !ieee().innerText.includes('3 篇') || select('.journal-brief')[0].innerText!=='TMM')return false;
            ieee().click();if(refs() || select('.paper').length!==2)return false;
            ieee().click();select('.venue-toggle')[0].click();
            root('OpenReview').querySelector('.source-toggle').click();
            if(select('.paper').length!==4)return false;
            root('OpenReview').querySelector('.source-toggle').click();
            if(select('.paper').length!==5)return false;
            $('expand').click();$('expand').click();if(select('.paper').length!==0)return false;
            $('expand').click();$('compact').click();if(select('.paper').length)return false;
            $('compact').click();$('search').value='MM-2';render();
            if(refs()!=='Demo 2')return false;
            $('search').value='';render();
            for(const [i,title] of ['Test 0','Test 1','Test 1','Test 1'].entries()){
               const b=select('#roles button')[i];
               if(!b.textContent.endsWith(' 1'))return false;
               b.click();
               if(select('.paper').length!==1 || select('.paper strong')[0].textContent!==title)return false;
            }
            window.showWidgetList('overview');
            return select('.paper').length===6 && document.body.scrollWidth<=innerWidth;
            """,arguments:[:],in:nil,contentWorld:.page)
        guard journals as? Bool == true else {print("FAIL journal groups or author roles");exit(1)}
        print("PASS chronological IEEE section, OpenReview venues, search and four reversed-name role filters")
        let scoreLayout=try await web.callAsyncJavaScript("""
            window.showWidgetList('overview');
            save([Deck.clean({id:'arr',source:'OpenReview',venue:'ACL ARR 2026 October',title:'Example review',
                status:'pending',number:'123',assessment:'3',rating:'2.83'}),
                Deck.clean({id:'j',source:'IEEE',venue:'IEEE Transactions on Multimedia',title:'Another paper',
                status:'pending',number:'MM-1',detail:'Under Review'})]);
            const one=s=>document.querySelector(s),a=one('.rating .score-value'),o=one('.assessment .score-value');
            return a.textContent==='2.83/5' && o.textContent==='3/5' && getComputedStyle(a).color!==getComputedStyle(o).color
              && a.getBoundingClientRect().top===o.getBoundingClientRect().top
              && [...document.querySelectorAll('.paper-state')].every(n=>getComputedStyle(n,'::before').content==='none')
              && [...document.querySelectorAll('.paper-summary .paper-state')].some(n=>n.textContent==='Under Review')
              && [...document.querySelectorAll('.paper')].every(n=>n.scrollWidth<=n.clientWidth+1);
            """,arguments:[:],in:nil,contentWorld:.page)
        guard scoreLayout as? Bool == true else {print("FAIL scores and status");exit(1)}
        print("PASS status, exact journal progress, two distinct score colors and aligned values")
        let changes=try await web.callAsyncJavaScript("""
            const failures=[];
            const check=(condition,field)=>{if(!condition)failures.push(field)};
            const close=async action=>{
                const closed=new Promise(resolve=>modal.addEventListener('close',resolve,{once:true}));
                action();
                if(!modal.open)await closed;
            };
            const paper={source:'OpenReview',venue:'ACM WWW 2027 Conference Long Papers',
                console:'ACM.org/TheWebConf/2027/Conference_Long_Papers/Authors',number:'55',
                status:'pending',averageRating:'5.50',authors:['Amy Lee','Bo Yu'],title:'Test'};
            const send=(p,t)=>window.mergeDelivery(p.source,JSON.stringify({rows:[p]}),t,'测试');
            window.showWidgetList('overview');
            save([],'Amy Lee');
            send(paper,100);
            const get=q=>document.querySelector(q);
            check(get('.score-value')?.textContent==='5.50/10','WWW denominator');
            check(!get('.paper').textContent.includes('第一作者')&&get('.paper .dot.r1')?.getAttribute('aria-label')==='第一作者','role dots only');
            get('.paper').click();
            check($('form').elements.score.value==='5.50/10','editor denominator');
            $('form').elements.note.value='Keep this note';
            const newer={...paper,averageRating:'6.00',status:'accepted',authors:['Bo Yu','Amy Lee']};
            send(newer,300);
            await close(()=>$('form').requestSubmit());
            check(records[0].note==='Keep this note'&&records[0].status==='accepted'&&records[0].rating==='6.00'&&
                  records[0].authors[0]==='Bo Yu','concurrent edit');
            window.mergeDelivery(paper.source,JSON.stringify({rows:[paper]}),200,'Safari 导入');
            check(records[0].status==='accepted'&&records[0].rating==='6.00','delayed import');
            const sample={source:'IEEE',title:'Queued',number:'pending:b7',board:'b7',publication:'TMM',status:'Submitted'};
            save([],'Amy Lee');
            send(sample,400);
            get('.paper').click();
            $('form').elements.note.value='Check proof';
            window.applyIEEEAuthors(records[0].id,'Queued',[{name:'Amy Lee',corresponding:true}],'2026-12-02');
            await close(()=>$('form').requestSubmit());
            check(records[0].authors[0]==='Amy Lee'&&records[0].corresponding[0]==='Amy Lee'&&records[0].date==='2026-12-02','late byline');
            get('.paper').click();
            $('form').elements.note.value='Final number';
            send({...sample,number:'MM-7'},500);
            await close(()=>$('form').requestSubmit());
            check(records.length===1&&records[0].number==='MM-7'&&records[0].note==='Final number','assigned ID');
            if(modal.open)await close(()=>$('close').click());
            get('.paper').click();
            $('form').elements.note.value='Draft';
            window.showSettings();
            check($('form')?.elements.note.value==='Draft','settings interrupts edit');
            await close(()=>$('form').requestSubmit());
            check(!!$('settings')&&records[0].note==='Draft','deferred settings');
            if(modal.open)await close(()=>$('close').click());
            save([],'Amy Lee');
            send(sample,600);
            $('more').click();$('correspondence').click();
            const tick=get('#paper-options input');
            tick.click();
            send({...sample,number:'MM-8'},700);
            $('paper-save').click();
            check(records.length===1 && records[0].correspondenceOverride===true && $('marked').textContent.includes('1'),
                  'correspondence on assigned ID');
            await close(()=>$('close').click());
            save([],'Amy Lee');
            send(sample,800);
            send({...paper,title:sample.title},800);
            const group=Deck.transferOptions(records)[0];
            save(Deck.applyTransfers(records,[{ids:group.ids,selected:1}]));
            send({...sample,number:'MM-9'},900);
            check(Deck.describe(records,author).filter(p=>p.active).length===2,'separate count after number');
            save([],'Amy Lee');
            send({...paper,title:sample.title},1000);
            send(sample,1100);
            $('more').click();
            const select=get('.transfer-controls select');
            select.value='3';select.dispatchEvent(new Event('change'));
            send({...sample,number:'MM-10'},1200);
            await close(()=>$('settings').requestSubmit());
            const active=Deck.describe(records,author).filter(p=>p.active);
            check(!modal.open&&active.length===1&&active[0].number==='MM-10','unsaved current after number');
            if(modal.open)await close(()=>$('close').click());
            save([],'Amy Lee');
            const oldCard={...sample,number:'pending:board-a',board:'board-a'};
            const official={...oldCard,number:'MM-11',status:'Accepted'};
            const fresh={...sample,title:'Another paper',number:'pending:board-b',board:'board-b'};
            send(official,1400);
            const safari=(rows,time)=>window.mergeDelivery('IEEE',JSON.stringify({rows}),time,'Safari 导入');
            safari([oldCard,fresh],1300);
            check(records.length===2 && records.some(p=>p.title==='Another paper'),'late new provisional');
            check(records[0].status==='accepted'&&records[0].number==='MM-11','late old provisional');
            check(JSON.parse(localStorage.getItem('paperdeck.sync')).IEEE.time===1400,'stale timestamp');
            safari([oldCard],1500);
            check(records.length===2&&records[0].number==='MM-11','replayed provisional');
            $('more').click();$('export').click();
            check(!JSON.parse($('transfer').value).papers.some(p=>'ieeeBoard' in p),'exported matching metadata');
            await close(()=>$('close').click());
            send({...fresh,publication:'IEEE TMM'},1550);
            check(records.length===2,'provisional journal label changed');
            send({...fresh,number:'MM-12',publication:'IEEE TMM'},1600);
            check(records.length===2&&records[1].number==='MM-12','changed publication label');
            return failures.join(', ');
            """,arguments:[:],in:nil,contentWorld:.page)
        guard changes as? String=="" else {print("FAIL",changes as Any);exit(1)}
        print("PASS scale, accessible dots, delayed delivery, edit during refresh, late byline, assigned ID, correspondence and transfer rules")
        print("PASS out-of-order Safari batches, IEEE pending replay and private matching metadata")
        // Use the real dashboard in a private WebKit store, without live accounts.
        for width in [320,390,768] {
            web.frame.size.width=CGFloat(width)
            let scroll=try await web.callAsyncJavaScript("""
                const get=q=>document.querySelector(q);
                const renderTick=async()=>{await new Promise(resolve=>setTimeout(resolve,110))};
                const bar=get('.scroll-summary'),height=()=>bar.offsetHeight;
                const pinned=()=>bar.classList.contains('is-pinned') && getComputedStyle(bar).visibility==='visible';
                const jump=async y=>{
                  window.scrollTo(0,y);
                  await renderTick();
                };
                window.showWidgetList('overview');
                const entries=Array.from({length:48},(_,i)=>({id:'paper'+i,source:'OpenReview',venue:'WWW 2027',
                   title:'Synthetic Example '+i,authors:i%2?['Amy Lee','Bo Yu']:['Bo Yu','Amy Lee'],
                   rating:'5.25',status:i%4===0?'accepted':'pending'}));
                save(Deck.merge([],entries),'Amy Lee');
                await jump(0);
                if(pinned())return 'expanded top';
                // WKWebView applies the new viewport and safe-area insets asynchronously.
                // Wait for those changes before measuring the expanded document.
                await new Promise(resolve=>setTimeout(resolve,350));
                const footer=get('.sync-status');
                const atBottom=()=>Math.abs(footer.getBoundingClientRect().bottom-innerHeight)<2;
                const clearEnd=()=>document.querySelector('#list .source-section:last-child .paper:last-child').getBoundingClientRect().bottom<=footer.getBoundingClientRect().top-5;
                window.updateSource('OpenReview','已刷新 · 23 篇',true,Date.now());
                window.updateSource('IEEE','自动登录 · 27 篇',true,Date.now());
                await renderTick();
                if(!atBottom()||parseFloat(getComputedStyle(footer.firstElementChild).fontSize)>=12||
                   footer.offsetHeight>48||footer.querySelectorAll('time').length!==1||footer.innerText.includes('IEEE'))return 'footer geometry';
                const before=document.documentElement.scrollHeight;
                await jump(460);
                if(!pinned()||height()>85||document.documentElement.scrollHeight!==before||bar.getBoundingClientRect().top>1)return 'pin or reflow '+JSON.stringify(
                    [scrollY,innerWidth,innerHeight,pinned(),height(),before,document.documentElement.scrollHeight]);
                if(!atBottom()||!footer.contains(document.elementFromPoint(innerWidth/2,innerHeight-12)))return 'pinned status';
                if(!bar.contains(document.elementFromPoint(innerWidth/2,30)))return 'hit target';
                if([...bar.querySelectorAll('button')].some(b=>b.scrollWidth>b.clientWidth+1))return 'overflow';
                if(get('.summary-stats b').textContent!=='48'||get('.summary-roles b').textContent!=='24')return 'count';
                get('.summary-roles button').click();await renderTick();
                if(!pinned()||get('.summary-roles button').getAttribute('aria-pressed')!=='true'||
                   document.querySelectorAll('.paper').length!==24||Math.abs($('list').getBoundingClientRect().top-height())>2)return 'select by role';
                get('.summary-roles button').click();await renderTick();
                get('.summary-stats button:nth-child(3)').click();await renderTick();
                if(document.querySelectorAll('.paper').length!==12||filter!==2)return 'accepted filter';
                get('.summary-stats button').click();await renderTick();
                await jump(525);
                window.busySync(true);await renderTick();
                if(!get('.summary-sync').disabled)return 'busy';
                const row={source:'OpenReview',title:'Additional paper',venue:'WWW 2027',number:'new',status:'pending'};
                window.mergeDelivery('OpenReview',JSON.stringify({rows:[row]}),Date.now(),'测试');
                window.busySync(false);await renderTick();
                if(!pinned()||scrollY<450||get('.summary-stats b').textContent!=='49'||get('.summary-sync').disabled)return 'live refresh';
                get('.summary-find').click();await renderTick();
                if(pinned()||scrollY>1)return 'return to search';
                $('search').blur();
                await jump(510);
                get('.summary-top').click();await renderTick();
                if(pinned()||scrollY>1)return 'return to overview';
                await jump(490);
                window.showWidgetList('first');await renderTick();
                if(pinned()||scrollY>1||roleFilter!=='第一作者')return 'widget reset';
                window.showWidgetList('overview');
                await jump(document.documentElement.scrollHeight);
                if(!atBottom()||!clearEnd())return 'footer overlap';
                await jump(0);
                return 'ok';
                """,arguments:[:],in:nil,contentWorld:.page)
            guard scroll as? String=="ok" else {print("FAIL scroll",width,scroll as Any);exit(1)}
            print("PASS pinned iOS summary, filters, live refresh, search and return at",width)
            let typography=try await web.callAsyncJavaScript("""
                $('more').click();
                const draft=$('settings').elements.author,slider=$('font-size');
                draft.value='Keep draft';
                const set=p=>{
                    slider.value=p;
                    slider.dispatchEvent(new Event('input'));
                    slider.dispatchEvent(new Event('change'));
                };
                const selectors=['.paper strong','#counts b','#roles button','.score-value','.sync-status',
                    '.summary-stats b','.text-size-heading label','.paper-state'];
                const sizes=()=>selectors.map(q=>parseFloat(getComputedStyle(document.querySelector(q)).fontSize));
                set(80);
                const small=sizes();
                for(const percent of [100,110,115,130,150]){
                    set(percent);
                    const now=sizes();
                    for(const label of document.querySelectorAll('.sync-status b')){
                        const text=document.createRange();
                        text.selectNodeContents(label);
                        const gap=label.nextElementSibling.getBoundingClientRect().left-text.getBoundingClientRect().right;
                        if(gap<3||gap>7)return label.textContent+' status gap '+gap;
                    }
                    if(now.some((v,i)=>v<=small[i]))return 'no scaling '+selectors.filter((_,i)=>now[i]<=small[i]);
                    window.busySync(true);
                    const overflow=[...document.querySelectorAll('header,#view,.text-size-heading,.text-size-row,#counts button,.scroll-summary button,.paper,.sync-status')]
                        .filter(n=>n.scrollWidth>n.clientWidth+2).map(n=>n.id||n.className||n.tagName);
                    window.busySync(false);
                    if(overflow.length)return percent+'% overflow '+overflow.slice(0,5);
                }
                if(localStorage.getItem('paperdeck.fontPercent')!=='150'||draft.value!=='Keep draft')return 'save or draft';
                $('font-reset').click();
                if(slider.value!=='100'||!$('font-reset').disabled)return 'reset';
                const closed=new Promise(resolve=>modal.addEventListener('close',resolve,{once:true}));
                $('close').click();await closed;
                return 'ok';
                """,arguments:[:],in:nil,contentWorld:.page)
            guard typography as? String=="ok" else {print("FAIL text size",width,typography as Any);exit(1)}
            print("PASS text size, draft, reset and layout at",width)
        }
        let expandedFooter=try await web.callAsyncJavaScript("""
            window.updateSource('Elsevier','已刷新 · 1 篇',true,Date.now());
            window.updateSource('IEEE','请在官网完成验证或检查登录状态后重试',false,0);
            await new Promise(resolve=>setTimeout(resolve,150));
            const bar=document.querySelector('.sync-status');
            window.scrollTo(0,document.documentElement.scrollHeight);
            await new Promise(resolve=>setTimeout(resolve,150));
            const safe=bar.children.length===2 && !bar.innerText.includes('Elsevier') && bar.querySelectorAll('time').length===2 &&
                bar.querySelector('.sync-link') && document.querySelector('#list .source-section:last-child .paper:last-child').getBoundingClientRect().bottom<bar.getBoundingClientRect().top &&
                bar.scrollWidth<=bar.clientWidth+1;
            window.scrollTo(0,0);
            return !!safe;
            """,arguments:[:],in:nil,contentWorld:.page)
        guard expandedFooter as? Bool==true else {print("FAIL status footer");exit(1)}
        print("PASS compact bottom status, timestamps, unobscured content and empty platform hidden with warning retained")
        let handoff = try await web.callAsyncJavaScript("""
            const previous=connect, opened=[];
            try {
                connect=i=>opened.push(i);
                const buttons=()=>Array.from(document.querySelectorAll('.sync-link'));
                window.updateSource('OpenReview','请在官网完成验证',false,0);
                window.updateSource('IEEE','请在官网完成验证',false,0);
                if(buttons().map(b=>b.getAttribute('aria-label')).join()!=='OpenReview 打开官网,IEEE 打开官网')return false;
                window.busySync(true);
                buttons().forEach(b=>b.click());
                if(opened.length)return false;
                window.busySync(false);
                buttons().forEach(b=>b.click());
                if(opened.join()!=='0,1')return false;
                window.updateSource('OpenReview','已刷新',true,Date.now());
                window.updateSource('IEEE','官网限流，稍后重试',false,0);
                if(buttons().length)return false;
                window.updateSource('IEEE','请检查账号和密码',false,0);
                return buttons().length===1 && buttons()[0].textContent==='检查账号';
            } finally {connect=previous}
            """,arguments:[:],in:nil,contentWorld:.page)
        guard handoff as? Bool == true else {print("FAIL verification action");exit(1)}
        print("PASS verification action, provider selection, busy guard, success, rate limit and password denial")
        _ = try await web.evaluateJavaScript("""
            $('more').click();
            document.querySelector('.text-size-row .larger').click();
            """)
        web.loadFileURL(ui.appendingPathComponent("index.html"),allowingReadAccessTo:ui)
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds:100_000_000)
            if !web.isLoading { break }
        }
        let restored=try await web.evaluateJavaScript("""
            $('more').click();
            $('font-size').value==='105' && document.documentElement.style.getPropertyValue('--text-scale')==='1.05' && records.length===49
            """)
        guard restored as? Bool==true else {print("FAIL text size reload");exit(1)}
        print("PASS saved text size and papers on reload")
        print("PASS widget URL validation, pending/accepted, four roles, repeat taps, overview, existing draft and queued selection")
    }
}

// Exercise the actual import/export controls and WebKit's confirm callback in a
// fresh store. The fixture never touches an installed user's submissions.
@MainActor private final class BackupConfirmation:NSObject,WKUIDelegate {
    var accept=false, count=0
    func webView(_ webView:WKWebView,runJavaScriptConfirmPanelWithMessage message:String,
                 initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping(Bool)->Void){
        count+=1
        completionHandler(accept)
    }
}
extension WidgetLinks {
    @MainActor static func verifyBackups(assets:URL,show:(WKWebView)->Void) async throws {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web=WKWebView(frame:CGRect(x:0,y:0,width:390,height:844),configuration:config)
        let prompt=BackupConfirmation()
        web.uiDelegate=prompt
        show(web)
        defer {web.removeFromSuperview()}
        let ui=assets.appendingPathComponent("ui")
        func load() async throws {
            web.loadFileURL(ui.appendingPathComponent("index.html"),allowingReadAccessTo:ui)
            for _ in 0..<120 {
                try await Task.sleep(nanoseconds:50_000_000)
                if !web.isLoading, (try? await web.evaluateJavaScript("typeof window.showWidgetList")) as? String=="function" {return}
            }
            print("FAIL backup page did not load");exit(1)
        }
        var failures=[String]()
        func check(_ label:String,_ script:String) async throws {
            let result=try await web.callAsyncJavaScript("""
            const attemptImport=data=>{
              $('transfer').value=typeof data==='string'?data:JSON.stringify(data);
              $('error').textContent='';
              $('import').click();
            };
            """ + script,arguments:[:],in:nil,contentWorld:.page)
            if result as? Bool==true {print("PASS",label)}
            else {failures.append(label);print("FAIL",label)}
        }
        try await load()
        try await check("generate portable backup without login, tracking links or board metadata","""
            const a=Deck.clean({id:'demo',title:'Synthetic Article',source:'IEEE',venue:'IEEE TMM',status:'pending',
              date:'2026-12-08',note:'Draft 🐾',authors:['Alice Wu','Ben Ray','Charlie Kay'],ieeeBoard:'demo-board',correspondenceOverride:true});
            save([a],'Alice Wu','Asia/Shanghai');
            $('more').click();
            $('settings').elements.author.value='Test draft';
            $('elsevier-once').click();
            $('tracker-once').querySelector('input').value='never-export-this';
            $('export').click();
            window.exported=$('transfer').value;
            window.original=localStorage.getItem(key);
            const data=JSON.parse(exported);
            return data.version===1 && data.author==='Alice Wu' && data.conferenceZone==='Asia/Shanghai'
              && data.papers.length===1 && data.papers[0].correspondenceOverride && data.papers[0].note==='Draft 🐾'
              && !exported.includes('never-export-this') && !exported.includes('demo-board');
            """)
        try await check("corrupt and unsupported backups leave live data and settings draft intact","""
            for(const bad of ['{',{version:2,papers:[]},{version:1,papers:[JSON.parse(exported).papers[0],{}]}]){
              attemptImport(bad);
              if(!modal.open||!$('error').textContent||localStorage.getItem(key)!==original||$('settings').elements.author.value!=='Test draft')return false;
            }
            return true;
            """)
        try await check("cancel import and clear without changing data","""
            const data=JSON.parse(exported);
            data.papers[0].note='Do not apply';
            attemptImport(data);
            $('clear').click();
            return modal.open && localStorage.getItem(key)===original && records[0].note==='Draft 🐾';
            """)
        if prompt.count != 2 {failures.append("missing WebKit confirmation")}
        prompt.accept=true
        try await check("storage refusal during import is atomic and keeps pasted backup","""
            const data=JSON.parse(exported);
            data.papers[0].note='Out of space';
            const setter=Storage.prototype.setItem;
            try {
              Storage.prototype.setItem=function(k,v){if(k===key)throw new Error('full');return setter.call(this,k,v)};
              attemptImport(data);
              return modal.open && $('error').textContent.includes('保存') && $('transfer').value===JSON.stringify(data)
                && localStorage.getItem(key)===original && records[0].note==='Draft 🐾';
            }finally{Storage.prototype.setItem=setter}
            """)
        try await check("duplicate backup IDs cannot silently overwrite notes","""
            const a=JSON.parse(exported).papers[0];
            attemptImport({version:1,papers:[a,{...a,note:'Unexpected'}]});
            return modal.open && !!$('error').textContent && localStorage.getItem(key)===original;
            """)
        try await check("invalid backup dates rejected before storage","""
            if(!modal.open)$('more').click();
            const before=localStorage.getItem(key),a=JSON.parse(exported).papers[0];
            attemptImport({version:1,papers:[{...a,date:['2026-12-08']}]});
            return modal.open && !!$('error').textContent && localStorage.getItem(key)===before;
            """)
        try await check("ongoing refresh and storage refusal prevent clearing records and status","""
            if(!modal.open)$('more').click();
            window.updateSource('IEEE','已刷新 · 1 篇',true,100);
            window.busySync(true);
            const protectedWhileBusy=$('clear').disabled;
            window.busySync(false);
            const setter=Storage.prototype.setItem;
            try {
              Storage.prototype.setItem=function(k,v){if(k===key)throw new Error('full');return setter.call(this,k,v)};
              $('clear').click();
              return protectedWhileBusy && !$('clear').disabled && modal.open && $('error').textContent.includes('保存')
                && localStorage.getItem(key)===original && !!document.querySelector('.sync-status time') && records.length===1;
            }finally{Storage.prototype.setItem=setter}
            """)
        try await check("clear resets stale status, filters and empty view","""
            if(!modal.open)$('more').click();
            window.updateSource('IEEE','已刷新 · 1 篇',true,100);
            $('search').value='hidden search';filter=2;roleFilter=Deck.roles[2];compact=true;folded.add('IEEE');
            $('clear').click();
            return !modal.open && !records.length && !$('search').value && !roleFilter && !filter && !compact &&
              !folded.size && !document.querySelector('.sync-status time') && !localStorage.getItem('paperdeck.sync');
            """)
        try await check("restore from backup and repeat import without duplicate rows","""
            for(let i=0;i<2;i++){
              $('more').click();attemptImport(exported);
              if(modal.open||records.length!==1||records[0].note!=='Draft 🐾'||!records[0].correspondenceOverride)return false;
            }
            return document.querySelectorAll('.paper').length===1;
            """)
        try await check("migrate legacy corresponding author only on imported papers","""
            const a=JSON.parse(exported).papers[0];delete a.correspondenceOverride;
            save([{...a,id:'local',title:'Another title'}]);
            $('more').click();
            attemptImport({version:1,author:'Alice Wu',secondAuthors:'Ray Ben',papers:[a]});
            return records.length===2 && !records[0].correspondenceOverride && records[1].correspondenceOverride===true;
            """)
        try await load()
        try await check("restored metadata survives a WebKit reload","""
            return records.length===2 && records[1].correspondenceOverride===true && records[1].note==='Draft 🐾'
              && author==='Alice Wu' && conferenceZone==='Asia/Shanghai' && !document.querySelector('.sync-status time');
            """)
        try await check("assigned IEEE ID wins over an old backup without conflating same-title submissions","""
            const row={source:'IEEE',title:'Similar title',publication:'IEEE TMM',number:'pending:board-a',board:'board-a',status:'Submitted'};
            const pending=Deck.merge([], [row],true);
            const assigned=Deck.merge(pending,[{...row,number:'MM-001',status:'Accepted'}],true);
            assigned[0].note='keep';
            save(assigned);
            $('more').click();
            const other=Deck.fromSite({...row,number:'pending:board-b',board:'board-b'});
            attemptImport({version:1,papers:[...pending,other]});
            return records.length===2 && records[0].number==='MM-001' && records[0].note==='keep' &&
              records[0].status==='accepted' && records[1].id===other.id && $('notice').textContent.includes('跳过 1 条');
            """)
        try await check("transfer corrections and explicit negative corresponding marks round trip","""
            const pair=records.map(p=>({...p,correspondenceOverride:false,corresponding:['Alice Wu']}));
            const separate=Deck.applyTransfers(pair,[{ids:pair.map(p=>p.id),selected:1}]);
            save(separate);
            $('more').click();$('export').click();
            const data=$('transfer').value;
            $('clear').click();
            $('more').click();attemptImport(data);
            return Deck.transferOptions(records)[0].selected===1 &&
              Deck.describe(records,author).every(p=>p.active && !p.authorRoles.includes('通讯作者'));
            """)
        try await check("legacy backup exceeding one batch restores and replays without raising normal merge limit","""
            const batch=Array.from({length:5001},(_,i)=>({id:String(i),source:'其他',title:'A'+i,venue:'V',status:'pending',note:'Note '+i}));
            const restored=Deck.mergeBackup([],{version:1,papers:batch}).papers;
            const replay=Deck.mergeBackup(restored,{version:1,papers:batch}).papers;
            let limited=false;
            try{Deck.merge(replay,[{...batch[0],id:'overflow'}])}catch(e){limited=e instanceof RangeError}
            return restored.length===5001 && replay.length===5001 && replay.at(-1).note==='Note 5000' && limited;
            """)
        if !failures.isEmpty {print("FAIL backup scenarios",failures.count);exit(1)}
    }
}
