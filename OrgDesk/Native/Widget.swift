import SwiftUI
import WidgetKit
import Foundation

struct Snapshot: TimelineEntry {
    let date = Date()
    let rows: [TaskRow]
    var failed = false
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Snapshot {
        Snapshot(rows: parse("* TODO Proje taslağını hazırla\n* TODO Notları düzenle\n* TODO Prova yap"))
    }
    func read() -> Snapshot {
        guard let home = getpwuid(getuid())?.pointee.pw_dir,
              let text = try? String(contentsOfFile:String(cString:home)+"/org/todo.org",encoding:.utf8)
        else { return Snapshot(rows:[],failed:true) }
        return Snapshot(rows:parse(text))
    }
    func getSnapshot(in context: Context, completion: @escaping (Snapshot)->Void) {
        completion(context.isPreview ? placeholder(in:context) : read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Snapshot>)->Void) {
        completion(Timeline(entries:[read()],policy:.after(Date().addingTimeInterval(900))))
    }
}
struct ListView: View {
    @Environment(\.widgetFamily) var family
    let entry: Snapshot
    var body: some View {
        GeometryReader { geo in
            let limit = max(1,Int((geo.size.height-30)/23))
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Image(systemName:"checklist").foregroundStyle(.teal).widgetAccentable()
                    Text("OrgDesk").font(.headline)
                    Spacer(minLength:2)
                    if !entry.failed { Text("\(entry.rows.count)").font(.headline.monospacedDigit()).foregroundStyle(.secondary) }
                }.frame(height:26)
                if entry.failed { Text("todo.org okunamadı").font(.caption) }
                else if entry.rows.isEmpty { Text("Açık görev yok").font(.caption) }
                ForEach(entry.rows.prefix(limit)) { row in
                    Link(destination: URL(string:"orgdesk://open/\(row.id)")!) {
                        HStack(spacing:7) {
                            Image(systemName:"circle").font(.caption2).foregroundStyle(.secondary)
                            Text(row.title).lineLimit(1).font(.system(size:13))
                            Spacer(minLength:0)
                        }.frame(height:23)
                    }
                }.privacySensitive()
            }
        }.containerBackground(.background,for:.widget)
        .widgetURL(URL(string:"orgdesk://open/1"))
    }
}
struct OrgWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"OrgDeskTasks",provider:Provider()) { ListView(entry:$0) }
            .configurationDisplayName("OrgDesk")
            .description("todo.org dosyasındaki açık görevler")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge])
    }
}
@main struct OrgDeskBundle: WidgetBundle {
    var body: some Widget { OrgWidget() }
}
