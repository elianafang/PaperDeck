import WidgetKit
import SwiftUI

struct Overview: TimelineEntry {
    let date:Date
    let digest:Digest
    let incoming:Bool
    static let example = Overview(date:Date(),digest:Digest(active:12,pending:9,accepted:3,roles:[4,3,5,2],venues:["CVPR 2027 ×4","ACL ARR ×3","IEEE ×5"],updated:["IEEE":Date().timeIntervalSince1970*1000]),incoming:false)
}
struct Provider: TimelineProvider {
    func placeholder(in context:Context) -> Overview { .example }
    private func current()->Overview { Overview(date:Date(),digest:Shared.snapshot,incoming:!Shared.incoming().isEmpty) }
    func getSnapshot(in context:Context, completion:@escaping (Overview)->Void){completion(context.isPreview ? .example : current())}
    func getTimeline(in context:Context, completion:@escaping (Timeline<Overview>)->Void){
        completion(Timeline(entries:[current()],policy:.after(Date().addingTimeInterval(1800))))
    }
}
struct OverviewView: View {
    @Environment(\.widgetFamily) private var family
    let item:Overview
    var body:some View {
        GeometryReader { bounds in
            OverviewContent(family:family,item:item,available:bounds.size)
        }
        .containerBackground(for:.widget){Color(red:0.08,green:0.06,blue:0.08)}
        .environment(\.colorScheme,.dark)
        .widgetURL(WidgetRoute.overview.url)
    }
}

// WidgetKit supplies the content rectangle after system margins. Fit the
// entire stack there, then allow individual long labels to shrink to fit.
struct OverviewContent: View {
    let family:WidgetFamily
    let item:Overview
    let available:CGSize
    @ScaledMetric(relativeTo:.body) private var systemBody:CGFloat=17
    private let rose=Color(red:1,green:0.54,blue:0.72)
    private var small:Bool { family == .systemSmall }
    private var large:Bool { family == .systemLarge }
    private var data:Digest {item.digest}
    // The reference heights include the title, count, status and row gaps.
    // Medium and large add the four role links, large adds up to five venue rows.
    private var scale:CGFloat {
        let requested=max(0.8,data.textScale*systemBody/17)
        let width=available.width/(small ? 94:215)
        let height=available.height/(small ? 97:(large ? 212:108))
        return min(requested,width,height)
    }
    private var gap:CGFloat {
        let spare=available.height-(small ? 83:(large ? 191:97))*scale
        return min(large ? 10:7,max(2,spare/(large ? 10:4)))
    }
    private var header:some View {
        HStack(spacing:5){
            Image(systemName:"doc.on.doc.fill").font(.system(size:(small ? 13:16)*scale)).foregroundStyle(rose)
            Text("PaperDeck").font(.system(size:(small ? 15:17)*scale,weight:.bold))
            Spacer(minLength:0)
            if !small {
                Link(destination:WidgetRoute.refresh.url) {
                    Image(systemName:"arrow.clockwise").font(.system(size:16*scale,weight:.semibold))
                        .frame(width:32,height:22*scale).contentShape(Rectangle()).foregroundStyle(rose)
                }.accessibilityLabel("打开并刷新")
            }
        }
    }
    private var total:some View {
        HStack(alignment:.firstTextBaseline,spacing:4) {
            Text(verbatim:String(data.active))
                .font(.system(size:(small ? 28:29)*scale,weight:.bold,design:.rounded)).foregroundStyle(rose)
            Text("篇").font(.system(size:11*scale)).fixedSize()
        }.accessibilityElement(children:.combine)
    }
    private var counts:some View {
        HStack(alignment:.firstTextBaseline,spacing:6) {
            total.frame(width:floor(available.width*0.34),alignment:.leading)
            Spacer(minLength:0)
            Link(destination:WidgetRoute.pending.url) {Text(verbatim:"在投 \(data.pending)")}
            Link(destination:WidgetRoute.accepted.url) {Text(verbatim:"录用 \(data.accepted)")}
        }.font(.system(size:15*scale,weight:.semibold))
    }
    private var roles:some View {
        HStack(spacing:4){
            ForEach(WidgetRoute.roles.indices,id:\.self){ i in
                let count=data.roles.indices.contains(i) ? data.roles[i]:0
                Link(destination:WidgetRoute.roles[i].url) {
                    HStack(spacing:3){
                        Circle().fill([Color.red,.yellow,.green,.green][i]).frame(width:6,height:6)
                        Text(verbatim:["一作","二作","通讯","尾作"][i]+" \(count)")
                    }.frame(maxWidth:.infinity,minHeight:21*scale).contentShape(Rectangle())
                }.accessibilityLabel(["第一作者","第二作者","通讯作者","尾作者"][i]+" \(count) 篇")
            }
        }.font(.system(size:12*scale))
    }
    private var status:some View {
        let failed=data.health.values.contains(where:{$0 != "ok"})
        return HStack(spacing:4){
            Circle().fill(failed || item.incoming ? Color.orange:rose).frame(width:6,height:6)
            if item.incoming {Text("打开导入 Safari 投稿")}
            else if failed {Text("打开查看刷新状态")}
            else if let t=data.updated.values.max(){Text("更新于 \(Date(timeIntervalSince1970:t/1000),style:.time)")}
            else {Text("打开连接投稿平台")}
        }.font(.system(size:11*scale)).foregroundStyle(.secondary)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:gap) {
            header
            if small {
                total
                Text(verbatim:"在投 \(data.pending) · 录用 \(data.accepted)").font(.system(size:12*scale))
            } else {
                counts
                roles
            }
            if large {
                ForEach(Array(data.venues.prefix(5).enumerated()),id:\.offset){ _,name in
                    Text(verbatim:name).font(.system(size:15*scale)).truncationMode(.middle)
                }
            }
            Spacer(minLength:0)
            status
        }
        .tint(rose).privacySensitive().minimumScaleFactor(0.6).lineLimit(1)
    }
}
#if !PAPERDECK_TEST_FIXTURE
@main
struct PaperDeckWidget: Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:Digest.kind,provider:Provider()){ entry in OverviewView(item:entry) }
            .configurationDisplayName("PaperDeck").description("查看投稿概况，中号和大号可按状态或作者身份打开列表。")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
    }
}
#endif
