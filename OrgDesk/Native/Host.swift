import SwiftUI
import WidgetKit
final class Delegate: NSObject, NSApplicationDelegate {
    private var folderWatch: DispatchSourceFileSystemObject?
    private var fileWatch: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var last: Data?
    func applicationDidFinishLaunching(_ notification:Notification) {
        // Retire the previous menu-bar helper if it survived an upgrade.
        for old in NSRunningApplication.runningApplications(withBundleIdentifier:"local.emacs.OrgDeskNative") {
            if old.bundleURL?.lastPathComponent == "OrgDesk.app" { old.terminate() }
        }
        folderWatch = watch(file.deletingLastPathComponent(), mask:[.write])
        monitorFile()
    }
    private func watch(_ url: URL, mask: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:mask,queue:.main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            self?.pending?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.monitorFile() }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline:.now() + 0.5,execute:work)
        }
        source.resume()
        return source
    }
    private func monitorFile() {
        // Emacs can replace the inode when saving.
        fileWatch?.cancel()
        fileWatch = watch(file, mask:[.write,.rename,.delete,.revoke])
        let data = try? Data(contentsOf:file)
        if data != last {
            last = data
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        guard let url = urls.first, url.host == "open", let line = Int(url.lastPathComponent), line > 0 else { return }
        openTask(line)
    }
}
func openTask(_ line:Int) {
    let client = Process()
    client.executableURL = URL(fileURLWithPath:"/Applications/Emacs.app/Contents/MacOS/bin/emacsclient")
    client.arguments = ["-n","-a","/Applications/Emacs.app/Contents/MacOS/Emacs","+\(line)",file.path]
    do { try client.run() } catch { NSWorkspace.shared.open(file) }
}
@main struct Host: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("OrgDesk",id:"setup") {
            Setup()
        }.windowResizability(.contentSize)
    }
}
final class Registration: ObservableObject {
    @Published var status = "Widget kaydı denetleniyor…"
    func check() {
        let p = Process()
        let output = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/pluginkit")
        p.arguments = ["-m","-i","local.emacs.OrgDeskMac.widget"]
        p.standardOutput = output
        do {
            try p.run()
            let result = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
            status = result.contains("local.emacs.OrgDeskMac.widget") ? "Widget macOS’a kayıtlı" : "Widget kaydı bulunamadı"
        } catch { status = "Kayıt denetlenemedi" }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
struct Setup: View {
    @StateObject var model = Registration()
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("OrgDesk",systemImage:"checklist").font(.largeTitle.bold())
            Text(model.status).foregroundStyle(.secondary)
            Text("Pencereyi kapatınca değişiklikler arka planda izlenir.").font(.caption)
            Text("Masaüstüne sağ tıkla ve Araç Takımlarını Düzenle’yi seç.\nOrgDesk’i ara ve istediğin boyutu ekle.")
            HStack {
                Button("Çık") { NSApp.terminate(nil) }
                Button("Yenile") { model.check() }
                Button("Emacs’te aç") { openTask(1) }
            }
        }.padding(28).fixedSize().onAppear { model.check() }
    }
}
