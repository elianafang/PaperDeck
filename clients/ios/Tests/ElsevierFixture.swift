import Foundation

// The test binary never sends a real publisher request.
enum ElsevierFixture {
    static func html(_ url: URL) -> String {
        if url.path == ElsevierLinks.statusPath { return details("1") }
        precondition(url == ElsevierLinks.query)
        return """
        <meta charset="utf-8">
        <input type="text" id="manuscriptNumber" data-cy="query-input-number">
        <input type="text" id="lastName" data-cy="query-input-last-name">
        <input type="text" id="firstName" data-cy="query-input-first-name">
        <input type="checkbox" id="agree" data-cy="query-checkbox-terms">
        <a data-cy="query-link-terms" href="https://www.elsevier.cn/legal/elsevier.com-terms-and-conditions-chinese">Terms</a>
        <a data-cy="query-link-privacy" href="https://www.elsevier.cn/legal/privacy-policy-zh-cn">Privacy</a>
        <button id="query" data-cy="query-button-submit">Query</button>
        <script>
        query.onclick=()=>{
          if(manuscriptNumber.value==='ABC-01R1'&&lastName.value==='Test'&&firstName.value==='Sample'&&agree.checked){
            document.body.innerHTML='<h1>安全验证</h1>';
          }
        };
        </script>
        """
    }
    static func details(_ count: String) -> String {
        """
        <meta charset="utf-8">
        <div data-cy="details-manuscript-title">Simulated paper</div>
        <div data-cy="details-manuscript-status">当前进度：<span>Under Review</span></div>
        <div data-cy="details-manuscriptnumber">Manuscript Number <span>ABC-01R1</span></div>
        <div data-cy="details-journalname">期刊 <span>Trial</span></div>
        <div data-cy="details-amount-reviewersCompleted">评审完成 \(count)</div>
        """
    }
}
