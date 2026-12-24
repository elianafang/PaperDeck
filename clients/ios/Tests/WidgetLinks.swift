// Offline integration test. Use the iOS dashboard bundle in a disposable macOS WebKit store.
import AppKit
import WebKit

@main
struct WidgetLinks {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        for route in WidgetRoute.allCases { precondition(WidgetRoute(url:route.url)==route) }
        for bad in ["https://pending","paperdeck://first?name=x","paperdeck://last/extra",
                    "paperdeck://unknown","paperdeck://user@refresh","paperdeck://connect/ieee"] {
            precondition(WidgetRoute(url:URL(string:bad)!) == nil)
        }
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web=WKWebView(frame:NSRect(x:0,y:0,width:375,height:812),configuration:config)
        let ui=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("ui")
        web.loadFileURL(ui.appendingPathComponent("index.html"),allowingReadAccessTo:ui)
        for _ in 0..<100 {
            if (try? await web.evaluateJavaScript("typeof window.showWidgetList")) as? String == "function" {break}
            try await Task.sleep(nanoseconds:100_000_000)
        }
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
        print("PASS widget URL validation, pending/accepted, four roles, repeat taps, overview, existing draft and queued selection")
    }
}
