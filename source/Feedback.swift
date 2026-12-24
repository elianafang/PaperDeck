import AppKit
import WebKit

// This view has no native message handlers and never shares portal cookies.
@MainActor
final class FeedbackPanel: NSObject, WKNavigationDelegate {
    private static let shared=FeedbackPanel()
    private let url=Release.website.appendingPathComponent("feedback",isDirectory:true)
    private var panel:NSPanel?
    private var browser:WKWebView?
    private var failed=false
    static var inUse:Bool {shared.panel?.isVisible == true}
    static func show() {shared.present()}
    private func present(){
        if panel==nil {
            let p=NSPanel(contentRect:NSRect(x:0,y:0,width:464,height:526),
                          styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            p.minSize=NSSize(width:340,height:360)
            p.title="PaperDeck · 反馈"
            p.appearance=NSAppearance(named:.darkAqua)
            p.isReleasedWhenClosed=false
            p.hidesOnDeactivate=false
            let config=WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let view=WKWebView(frame:p.contentView!.bounds,configuration:config)
            view.navigationDelegate=self
            view.underPageBackgroundColor=NSColor(srgbRed:0.082,green:0.075,blue:0.086,alpha:1)
            p.contentView=view
            p.center()
            panel=p
            browser=view
        }
        NSApp.activate(ignoringOtherApps:true)
        panel?.makeKeyAndOrderFront(nil)
        if browser?.url == nil || failed {load()}
    }
    private func load(){
        failed=false
        browser?.load(URLRequest(url:url,cachePolicy:.reloadRevalidatingCacheData,timeoutInterval:25))
    }
    func webView(_ view:WKWebView, decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url==url ? .allow : .cancel)
    }
    func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code == NSURLErrorCancelled {return}
        failed=true
        guard let panel, panel.isVisible else {return}
        let alert=NSAlert()
        alert.messageText="无法打开反馈表单"
        alert.informativeText="请检查网络连接后重试。"
        alert.addButton(withTitle:"重试");alert.addButton(withTitle:"关闭")
        alert.beginSheetModal(for:panel){[weak self] choice in
            if choice == .alertFirstButtonReturn {self?.load()} else {self?.panel?.close()}
        }
    }
}
