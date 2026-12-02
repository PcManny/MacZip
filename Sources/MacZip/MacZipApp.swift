import SwiftUI
import AppKit

@main
struct MacZipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel.shared
    @StateObject private var prefs = Prefs.shared

    init() {
        if CommandLine.arguments.contains("--selftest") { SelfTest.run() }
    }

    var body: some Scene {
        Window("MacZip", id: "main") {
            MainView()
                .environmentObject(model)
                .environmentObject(prefs)
                .frame(minWidth: 860, minHeight: 520)
        }
        .defaultSize(width: 1180, height: 720)
        .commands { MacZipCommands(model: model) }

        Settings {
            SettingsView()
                .environmentObject(prefs)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        // Beim allerersten Start ein großzügiges Fenster (statt der kleinen Standardgröße).
        if !UserDefaults.standard.bool(forKey: "didSizeWindow") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard let w = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }),
                      let screen = w.screen?.visibleFrame else { return }
                let size = NSSize(width: min(1240, screen.width - 80), height: min(780, screen.height - 60))
                w.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true, animate: false)
                UserDefaults.standard.set(true, forKey: "didSizeWindow")
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.documents.forEach { $0.checkEditedFiles() } }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { AppModel.shared.open(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { TempDirs.cleanUp() }

    // MARK: Finder-Dienste (Rechtsklick → Dienste / Schnellaktionen)

    private func files(from pb: NSPasteboard) -> [URL] {
        (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    @objc func compressService(_ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pb)
        MainActor.assumeIsolated { AppModel.shared.quickCompress(urls) }
    }

    @objc func compressDialogService(_ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pb)
        MainActor.assumeIsolated {
            AppModel.shared.compressRequest = CompressRequest(files: urls)
            NSApp.activate()
        }
    }

    @objc func extractService(_ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pb)
        MainActor.assumeIsolated { AppModel.shared.quickExtract(urls) }
    }

    @objc func openService(_ pb: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pb)
        MainActor.assumeIsolated { AppModel.shared.open(urls) }
    }
}

// MARK: - Menüs

struct MacZipCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neues Archiv …") { model.showNewArchivePanel() }.keyboardShortcut("n")
            Button("Öffnen …") { model.showOpenPanel() }.keyboardShortcut("o")
            Divider()
            Button("Archiv schließen") { if let d = model.current { model.close(d) } }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(model.current == nil)
        }
        CommandMenu("Archiv") {
            let doc = model.current
            Button("Entpacken") { doc?.extract(preset: Prefs.shared.defaultPreset) }
                .keyboardShortcut("e").disabled(doc == nil)
            Menu("Entpacken mit Voreinstellung") {
                ForEach(Prefs.shared.extractPresets) { p in
                    Button(p.name) { doc?.extract(preset: p) }
                }
            }.disabled(doc == nil)
            Divider()
            Button("Dateien hinzufügen …") { doc?.chooseFilesToAdd() }
                .keyboardShortcut("a", modifiers: [.command, .shift]).disabled(doc?.isEditable != true)
            Button("Neuer Ordner") { NotificationCenter.default.post(name: .newFolderRequest, object: nil) }
                .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(doc?.isEditable != true)
            Button("Umbenennen …") { NotificationCenter.default.post(name: .renameRequest, object: nil) }
                .keyboardShortcut("r").disabled(doc?.isEditable != true)
            Button("Aus dem Archiv löschen") { doc?.delete() }
                .keyboardShortcut(.delete).disabled(doc?.isEditable != true)
            Divider()
            Button("Quick Look") { doc?.quickLook() }.keyboardShortcut("y").disabled(doc == nil)
            Button("Archiv testen") { doc?.test() }.keyboardShortcut("t").disabled(doc == nil)
            Button("Sichern unter …") { NotificationCenter.default.post(name: .saveAsRequest, object: nil) }
                .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(doc == nil)
            Button("Im Finder zeigen") { if let u = doc?.url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
                .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(doc == nil)
            Divider()
            Button(model.showInspector ? "Informationen ausblenden" : "Informationen einblenden") { model.showInspector.toggle() }
                .keyboardShortcut("i")
        }
    }
}

extension Notification.Name {
    static let newFolderRequest = Notification.Name("MacZipNewFolder")
    static let renameRequest = Notification.Name("MacZipRename")
    static let saveAsRequest = Notification.Name("MacZipSaveAs")
}
