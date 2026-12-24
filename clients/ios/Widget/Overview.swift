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
    @Environment(\.widgetFamily) var family
    let item:Overview
    let rose=Color(red:1,green:0.54,blue:0.72)
    var body:some View {
        let data=item.digest
        let small=family == .systemSmall
        let failed=data.health.values.contains(where:{$0 != "ok"})
        VStack(alignment:.leading,spacing:small ? 6:9) {
            HStack {
                Image(systemName:"doc.on.doc.fill").foregroundStyle(rose)
                Text("PaperDeck").font(.headline.bold())
                Spacer()
                if !small {
                    Link(destination:WidgetRoute.refresh.url) {
                        Image(systemName:"arrow.clockwise").foregroundStyle(rose)
                    }.accessibilityLabel("打开并刷新")
                }
            }
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text("\(data.active)").font(.system(size:small ? 28:32,weight:.bold,design:.rounded)).foregroundStyle(rose)
                Text("篇").font(.caption)
                if !small {
                    Spacer()
                    Link("在投 \(data.pending)",destination:WidgetRoute.pending.url)
                    Link("录用 \(data.accepted)",destination:WidgetRoute.accepted.url)
                }
            }.font(.subheadline.bold())
            if small {Text("在投 \(data.pending) · 录用 \(data.accepted)").font(.caption)}
            if !small {
                HStack(spacing:4){
                    ForEach(0..<4,id:\.self){ i in
                        if data.roles.indices.contains(i){
                            Link(destination:WidgetRoute.roles[i].url) {
                                HStack(spacing:3){
                                    Circle().fill([Color.red,.yellow,.green,.green][i]).frame(width:6,height:6)
                                    Text(["一作","二作","通讯","尾作"][i]+" \(data.roles[i])")
                                }.frame(maxWidth:.infinity,minHeight:22)
                            }.accessibilityLabel(["第一作者","第二作者","通讯作者","尾作者"][i]+" \(data.roles[i]) 篇")
                        }
                    }
                }.font(.caption)
            }
            if family == .systemLarge {
                ForEach(Array(data.venues.prefix(5)),id:\.self){ name in
                    Text(name).font(.subheadline).lineLimit(1)
                }
            }
            Spacer(minLength:0)
            HStack(spacing:4){
                Circle().fill(failed || item.incoming ? Color.orange:rose).frame(width:6,height:6)
                if item.incoming {Text("打开导入 Safari 投稿")}
                else if failed {Text("打开查看刷新状态")}
                else if let t=data.updated.values.max(){Text("更新于"); Text(Date(timeIntervalSince1970:t/1000),style:.time)}
                else {Text("打开连接投稿平台")}
            }.font(.caption2).foregroundStyle(.secondary)
        }.tint(rose).privacySensitive().minimumScaleFactor(0.72).lineLimit(1)
        .containerBackground(for:.widget){Color(red:0.08,green:0.06,blue:0.08)}
        .environment(\.colorScheme,.dark)
        .widgetURL(URL(string:"paperdeck://overview"))
    }
}
@main
struct PaperDeckWidget: Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:Digest.kind,provider:Provider()){ entry in OverviewView(item:entry) }
            .configurationDisplayName("PaperDeck").description("查看投稿概况，中号和大号可按状态或作者身份打开列表。")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
    }
}
