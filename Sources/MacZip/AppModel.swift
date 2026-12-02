import Foundation
import AppKit
import SwiftUI

enum SidebarItem: Hashable {
    case start
    case archive(UUID)
    case place(URL)
}

/// Daten für das Fenster „Neues Archiv“.
struct CompressRequest: Identifiable {
    let id = UUID()
    var files: [URL]
    var preset: CompressPreset? = nil
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var documents: [ArchiveDocument] = []
    @Published var sidebar: SidebarItem? = .start
    @Published var compressRequest: CompressRequest?
    @Published var operation: Operation?
    @Published var message: AppMessage?
    @Published var showInspector = true

    var current: ArchiveDocument? {
        if case .archive(let id) = sidebar { return documents.first { $0.id == id } }
        return nil
    }

    // MARK: Öffnen

    /// Archive werden geöffnet, alles andere wird zum Komprimieren angeboten (wie bei BetterZip).
    func open(_ urls: [URL]) {
        let archives = urls.filter(ArchiveTypes.isArchive)
        let others = urls.filter { !ArchiveTypes.isArchive($0) }
        for a in archives { openArchive(a) }
        if !others.isEmpty { compressRequest = CompressRequest(files: others) }
        NSApp.activate()
    }

    func openArchive(_ url: URL) {
        let vols = ArchiveEngine.volumes(for: url)
        let main = vols.first ?? url
        if let doc = documents.first(where: { $0.url.standardizedFileURL == main.standardizedFileURL }) {
            sidebar = .archive(doc.id); return
        }
        let doc = ArchiveDocument(url: main)
        documents.append(doc)
        sidebar = .archive(doc.id)
        Prefs.shared.noteRecent(main)
        NSDocumentController.shared.noteNewRecentDocumentURL(main)
        doc.load()
    }

    func close(_ doc: ArchiveDocument) {
        guard let i = documents.firstIndex(where: { $0.id == doc.id }) else { return }
        documents.remove(at: i)
        if case .archive(let id) = sidebar, id == doc.id {
            sidebar = documents.indices.contains(i) ? .archive(documents[i].id)
                : documents.last.map { .archive($0.id) } ?? .start
        }
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Öffnen"
        panel.message = "Archiv zum Öffnen auswählen"
        if panel.runModal() == .OK { open(panel.urls) }
    }

    func showNewArchivePanel(preset: CompressPreset? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Auswählen"
        panel.message = "Welche Dateien und Ordner sollen ins neue Archiv?"
        if panel.runModal() == .OK { compressRequest = CompressRequest(files: panel.urls, preset: preset) }
    }

    // MARK: Komprimieren

    func compress(_ files: [URL], to dest: URL, options: CompressOptions, openAfter: Bool) {
        guard operation == nil else { NSSound.beep(); return }
        let op = Operation(title: "Komprimieren", symbol: "archivebox.fill")
        operation = op
        let control = op.control
        Task {
            let result = await Task.detached { Result { try ArchiveEngine.create(at: dest, from: files, options: options, control: control) } }.value
            self.operation = nil
            switch result {
            case .success(let urls):
                if Prefs.shared.revealAfterCompress { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                if openAfter, let first = urls.first { openArchive(first) }
            case .failure(ArchiveError.cancelled): break
            case .failure(let e):
                message = AppMessage(title: "Komprimieren fehlgeschlagen", text: e.localizedDescription)
            }
        }
    }

    /// Schnell-Komprimieren ohne Fenster (für Finder-Dienste): ZIP neben die Dateien.
    func quickCompress(_ files: [URL]) {
        guard let first = files.first else { return }
        let dir = first.deletingLastPathComponent()
        let name = files.count == 1 ? first.lastPathComponent : "Archiv"
        let dest = ArchiveDocument.unique(dir.appendingPathComponent(name + ".zip"))
        var o = CompressOptions()
        o.format = .zip
        o.level = Prefs.shared.defaultLevel
        o.excludeMacFiles = Prefs.shared.excludeMacFiles
        compress(files, to: dest, options: o, openAfter: false)
    }

    /// Schnell-Entpacken ohne Fenster (für Finder-Dienste) mit der Standard-Voreinstellung.
    func quickExtract(_ files: [URL]) {
        for f in files where ArchiveTypes.isArchive(f) {
            openArchive(f)
            if let doc = current {
                // Erst nach dem Laden entpacken (falls ein Passwort gebraucht wird, fragt das Archivfenster).
                waitUntilLoaded(doc) { doc.extract(preset: Prefs.shared.defaultPreset, onlySelection: false) }
            }
        }
    }

    private func waitUntilLoaded(_ doc: ArchiveDocument, then action: @escaping () -> Void) {
        if doc.loaded { action(); return }
        Task { @MainActor in
            while !doc.loaded { try? await Task.sleep(nanoseconds: 100_000_000) }
            if doc.message == nil { action() }
        }
    }
}
