#if PAPERDECK_TEST_FIXTURE
import SwiftUI
import UIKit
import WidgetKit

// Render the production SwiftUI content, without WidgetKit's outer background
// and margins. Test at actual content widths and measure the result before
// clipping, so a clipped footer doesn't pass as a correctly sized widget.
@MainActor enum WidgetLayout {
    static func verify() throws {
        let screens=[(141,292,311),(158,338,354),(170,364,382),(128,264,280)]
        let scales:[(Int,DynamicTypeSize)]=[(80,.medium),(150,.large),(85,.medium),(100,.large),(115,.xxLarge),(130,.large),(130,.accessibility5)]
        var samples=0
        let overview=Overview.example
        let many=Digest(active:5000,pending:4513,accepted:487,roles:[2584,1479,3298,521],
            venues:["CVPR 2027 ×11","IEEE TMM ×10","WWW 2027 · 长文 ×3","ACL ARR 2026 October ×3","A very long journal name that must retain its final count ×126"],
            updated:["IEEE":1766653321000],health:["IEEE":"ok"])
        var warning=many
        warning.health["OpenReview"]="warning"
        warning.roles=[33,15,4]
        for (side,width,height) in screens {
            let cases:[(WidgetFamily,CGSize)]=[
                (.systemSmall,CGSize(width:side,height:side)),
                (.systemMedium,CGSize(width:width,height:side)),
                (.systemLarge,CGSize(width:width,height:height))]
            for (family,outer) in cases {
                let bounds=CGRect(origin:.zero,size:outer).insetBy(dx:16,dy:16).size
                for (percent,system) in scales {
                    for (i,digest) in [Digest(),overview.digest,many,warning,many].enumerated() {
                        var data=digest
                        data.fontPercent=percent
                        let entry=Overview(date:overview.date,digest:data,incoming:i==4)
                        let content=OverviewContent(family:family,item:entry,available:bounds)
                            .environment(\.dynamicTypeSize,system)
                            .environment(\.locale,Locale(identifier:i==2 ? "en-US":"zh-Hans"))
                            .environment(\.colorScheme,.dark)
                        let renderer=ImageRenderer(content:content)
                        renderer.scale=2
                        renderer.proposedSize=ProposedViewSize(bounds)
                        guard let image=renderer.uiImage else {throw SubmissionReadError("Widget rendering failed")}
                        // A fractional point can round up by one physical pixel.
                        guard image.size.width<=bounds.width+0.5,image.size.height<=bounds.height+0.5,
                              image.size.width>0,image.size.height>0 else {
                            print("FAIL widget overflow",family,bounds,percent,system,i,image.size)
                            throw SubmissionReadError("Widget content did not fit")
                        }
                        samples+=1
                    }
                }
            }
        }
        print("PASS SwiftUI widget sizes, accessibility text, 4-digit counts and import/error footers",samples)
    }
}
#endif
