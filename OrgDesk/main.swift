import SwiftUI
import AppKit

let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("org/todo.org")
struct TaskRow: Identifiable, Equatable {
    let id: Int
    let title: String
}
func parse(_ source: String) -> [TaskRow] {
    source.components(separatedBy: "\n").enumerated().compactMap { index, line in
        guard let prefix = line.range(of: #"^\*+[ \t]+TODO[ \t]+"#, options: .regularExpression) else { return nil }
        let title = String(line[prefix.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return TaskRow(id: index + 1, title: title)
    }
}
if CommandLine.arguments.contains("--check") {
    precondition(parse("* DONE x\n\n** TODO İki\nTODO x\n* TODOX y") == [TaskRow(id:3,title:"İki")])
    print(parse(try String(contentsOf:file,encoding:.utf8)).map(\.id))
    exit(0)
}
final class Agenda: ObservableObject {
    @Published var rows = [TaskRow]()
    @Published var error = false
    func reload() {
        guard let source = try? String(contentsOf:file, encoding:.utf8) else { error = true; return }
        error = false
        let current = parse(source)
        if current != rows { rows = current }
    }
    func open(_ line:Int) {
        let client = Process()
        client.executableURL = URL(fileURLWithPath:"/Applications/Emacs.app/Contents/MacOS/bin/emacsclient")
        client.arguments = ["-n","-a","/Applications/Emacs.app/Contents/MacOS/Emacs","+\(line)",file.path]
        do { try client.run() } catch { NSWorkspace.shared.open(file) }
    }
}
struct Panel: View {
    @ObservedObject var agenda: Agenda
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName:"checklist").foregroundStyle(.teal)
                Text("Görevler").font(.title2.bold())
                Text("\(agenda.rows.count)").font(.headline.monospacedDigit()).padding(.horizontal,8).padding(.vertical,3).background(.teal.opacity(0.18),in: Capsule())
                Spacer()
                Button { agenda.open(1) } label: { Image(systemName:"arrow.up.right.square") }.help("Emacs’te aç")
                Button { NSApp.terminate(nil) } label: { Image(systemName:"xmark.circle") }.help("Çık")
            }.font(.title3).padding(18)
            Divider()
            if agenda.error { Text("~/org/todo.org okunamadı").padding() }
            else if agenda.rows.isEmpty { Text("Açık görev yok").padding() }
            ScrollView {
                VStack(spacing:0) {
                    ForEach(agenda.rows) { row in
                        Button { agenda.open(row.id) } label: {
                            HStack(alignment:.firstTextBaseline,spacing:10) {
                                Image(systemName:"circle").foregroundStyle(.teal)
                                Text(row.title).font(.system(size:14)).fixedSize(horizontal:false,vertical:true)
                                Spacer()
                            }.padding(.vertical,11).contentShape(Rectangle())
                        }
                        Divider()
                    }
                }.padding(.horizontal,18)
            }
            Text("todo.org").font(.caption.monospaced()).foregroundStyle(.secondary).padding(10)
        }.buttonStyle(.plain).background(.regularMaterial,in: RoundedRectangle(cornerRadius:22))
        .onAppear { agenda.reload() }
        .onReceive(Timer.publish(every: 3,on:.main,in:.common).autoconnect()) { _ in agenda.reload() }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let area = NSScreen.main!.visibleFrame
let window = NSWindow(contentRect:NSRect(x:area.maxX-394,y:area.maxY-466,width:370,height:442),styleMask:.borderless,backing:.buffered,defer:false)
window.isOpaque = false
window.backgroundColor = .clear
window.isMovableByWindowBackground = true
window.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
window.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
window.contentView = NSHostingView(rootView:Panel(agenda:Agenda()))
window.setFrameAutosaveName("OrgDeskPosition")
window.orderFrontRegardless()
app.run()
