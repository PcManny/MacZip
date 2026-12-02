import Foundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Baum der Archiv-Einträge

final class Node: Identifiable, Hashable {
    let path: String
    let name: String
    var isDirectory: Bool
    var isSymlink = false
    var size: Int64 = 0
    var modified: Date?
    var encrypted = false
    var childNodes: [Node] = []
    var fileCount = 0

    init(path: String, isDirectory: Bool) {
        self.path = path
        self.name = (path as NSString).lastPathComponent
        self.isDirectory = isDirectory
    }
    var id: String { path }
    static func == (a: Node, b: Node) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    var parentPath: String { (path as NSString).deletingLastPathComponent }
}

/// Eine Zeile der Tabelle. Für die Suche gibt es flache Zeilen ohne Kinder.
struct Row: Identifiable, Hashable {
    let node: Node
    var children: [Row]?
    var id: String { node.path }
    var name: String { node.name }
    var size: Int64 { node.size }
    var modified: Date { node.modified ?? .distantPast }
    var kind: String { node.isDirectory ? "Ordner" : Icons.kindCached(node.name) }
    static func == (a: Row, b: Row) -> Bool { a.node === b.node && a.children?.count == b.children?.count }
    func hash(into h: inout Hasher) { h.combine(node.path) }
}

extension Icons {
    @MainActor private static var kindCache: [String: String] = [:]
    nonisolated static func kindCached(_ name: String) -> String {
        MainActor.assumeIsolated {
            let ext = (name as NSString).pathExtension.lowercased()
            if let k = kindCache[ext] { return k }
            let k = kind(forName: name, isDirectory: false)
            kindCache[ext] = k
            return k
        }
    }
}

// MARK: - Laufende Aufgabe (Fortschrittsanzeige)

@MainActor
final class Operation: ObservableObject, Identifiable {
    let id = UUID()
    let title: String
    let symbol: String
    @Published var fraction: Double = 0
    @Published var detail: String = ""
    let control: OperationControl

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
        weak var weakSelf: Operation?
        control = OperationControl { f, d in
            Task { @MainActor in weakSelf?.fraction = f; weakSelf?.detail = d }
        }
        weakSelf = self
    }
}

// MARK: - Ein geöffnetes Archiv

@MainActor
final class ArchiveDocument: ObservableObject, Identifiable {
    let id = UUID()
    @Published private(set) var url: URL
    @Published var rows: [Row] = []
    @Published var selection: Set<String> = []
    @Published var search = "" { didSet { rebuildRows() } }
    @Published var sortOrder: [KeyPathComparator<Row>] = [KeyPathComparator(\Row.name, comparator: .localizedStandard)] {
        didSet { rebuildRows() }
    }
    @Published var operation: Operation?
    @Published var message: AppMessage?
    @Published var needsPassword = false
    @Published var passwordWasWrong = false
    @Published var previewURL: URL?
    @Published private(set) var loaded = false
    @Published private(set) var formatName = ""
    @Published private(set) var hasEncryptedEntries = false
    @Published private(set) var totalSize: Int64 = 0
    @Published private(set) var fileCount = 0
    @Published private(set) var folderCount = 0
    @Published private(set) var archiveSize: Int64 = 0

    var password: String?
    private var allNodes: [String: Node] = [:]
    private var root = Node(path: "", isDirectory: true)
    private var pendingAfterPassword: (() -> Void)?
    private var editedFiles: [(archivePath: String, file: URL, date: Date)] = []

    init(url: URL) {
        self.url = url
    }

    var displayName: String { url.lastPathComponent }
    var isEditable: Bool { ArchiveEngine.forExistingFormat(url) != nil }
    var canUsePassword: Bool { CompressFormat.forExisting(url) == .zip }

    func node(_ path: String) -> Node? { allNodes[path] }
    var selectedNodes: [Node] { selection.compactMap { allNodes[$0] }.sorted { $0.path < $1.path } }

    /// Ausgewählte Pfade ohne solche, deren Ordner ohnehin ausgewählt ist.
    var selectionRoots: Set<String> {
        let s = selection
        return Set(s.filter { p in !s.contains { p.hasPrefix($0 + "/") } })
    }

    // MARK: Laden

    func load() {
        let url = self.url, pw = password
        Task {
            do {
                let listing = try await Task.detached { try ArchiveEngine.list(url, password: pw) }.value
                apply(listing)
            } catch let e as ArchiveError {
                if case .needsPassword = e { askPassword { [weak self] in self?.load() } }
                else { message = AppMessage(title: "Archiv kann nicht geöffnet werden", text: e.localizedDescription) ; loaded = true }
            } catch {
                message = AppMessage(title: "Archiv kann nicht geöffnet werden", text: error.localizedDescription)
                loaded = true
            }
        }
    }

    private func apply(_ listing: ArchiveListing) {
        let hide = Prefs.shared.hideMacFiles
        root = Node(path: "", isDirectory: true)
        allNodes = ["": root]
        var files = 0, folders = 0
        var total: Int64 = 0
        func folder(_ p: String) -> Node {
            if let n = allNodes[p] { if !n.isDirectory { n.isDirectory = true }; return n }
            let n = Node(path: p, isDirectory: true)
            allNodes[p] = n
            folder((p as NSString).deletingLastPathComponent).childNodes.append(n)
            return n
        }
        for item in listing.items {
            if hide && MacJunk.isJunk(item.path) { continue }
            let n: Node
            if item.isDirectory {
                n = folder(item.path)
            } else if let existing = allNodes[item.path] {
                n = existing
            } else {
                n = Node(path: item.path, isDirectory: false)
                allNodes[item.path] = n
                folder((item.path as NSString).deletingLastPathComponent).childNodes.append(n)
            }
            n.isSymlink = item.isSymlink
            n.modified = item.modified ?? n.modified
            n.encrypted = item.encrypted
            if !item.isDirectory { n.size = item.size; files += 1; total += item.size }
        }
        func sum(_ n: Node) {
            guard n.isDirectory else { n.fileCount = 1; return }
            n.childNodes.forEach(sum)
            n.size = n.childNodes.reduce(0) { $0 + $1.size }
            n.fileCount = n.childNodes.reduce(0) { $0 + $1.fileCount }
            if n.modified == nil { n.modified = n.childNodes.compactMap(\.modified).max() }
        }
        sum(root)
        folders = allNodes.values.filter { $0.isDirectory }.count - 1
        formatName = Self.prettyFormat(listing, url: url)
        hasEncryptedEntries = listing.hasEncryptedEntries
        fileCount = files; folderCount = folders; totalSize = total
        archiveSize = ArchiveEngine.volumes(for: url).reduce(0) {
            $0 + ((try? FileManager.default.attributesOfItem(atPath: $1.path)[.size] as? Int64) ?? 0)
        }
        selection = selection.filter { allNodes[$0] != nil }
        loaded = true
        rebuildRows()
    }

    private static func prettyFormat(_ l: ArchiveListing, url: URL) -> String {
        var f = l.formatName
        if f.hasPrefix("ZIP") { f = "ZIP" } else if f.hasPrefix("7-Zip") { f = "7-Zip" }
        else if f.lowercased().contains("rar") { f = "RAR" } else if f.lowercased().contains("tar") { f = "TAR" }
        else if f == "raw" { f = "Einzeldatei" }
        let flt = l.filterName.lowercased()
        if !flt.isEmpty, flt != "none" { f += " + " + l.filterName.uppercased() }
        if ArchiveEngine.volumes(for: url).count > 1 { f += " (geteilt)" }
        return f
    }

    func rebuildRows() {
        let comparators = sortOrder
        func sorted(_ nodes: [Node]) -> [Row] {
            var rows = nodes.map { n in Row(node: n, children: n.isDirectory ? sorted(n.childNodes) : nil) }
            rows.sort { a, b in
                // Ordner wie im Finder nicht vor Dateien zwingen – nur nach gewählter Spalte sortieren.
                for c in comparators {
                    switch c.compare(a, b) {
                    case .orderedAscending: return true
                    case .orderedDescending: return false
                    case .orderedSame: continue
                    }
                }
                return false
            }
            return rows
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            rows = sorted(root.childNodes)
        } else {
            let hits = allNodes.values.filter { !$0.path.isEmpty && $0.name.localizedCaseInsensitiveContains(q) }
            rows = sorted(Array(hits)).map { Row(node: $0.node, children: nil) }
        }
    }

    // MARK: Passwort

    func askPassword(then action: @escaping () -> Void) {
        passwordWasWrong = password != nil
        pendingAfterPassword = action
        needsPassword = true
    }

    func submitPassword(_ pw: String) {
        password = pw
        needsPassword = false
        let a = pendingAfterPassword
        pendingAfterPassword = nil
        a?()
    }

    func cancelPassword() {
        needsPassword = false
        pendingAfterPassword = nil
        if !loaded { loaded = true; message = AppMessage(title: "Ohne Passwort", text: "Das Archiv bleibt verschlossen.") }
    }

    // MARK: Hintergrundaufgaben

    /// Führt eine Aufgabe im Hintergrund aus, mit Fortschritt; fragt bei Bedarf nach dem Passwort und wiederholt.
    func run<T: Sendable>(_ title: String, symbol: String,
                          _ work: @escaping @Sendable (String?, OperationControl) throws -> T,
                          retry: @escaping () -> Void,
                          done: @escaping (T) -> Void) {
        guard operation == nil else { NSSound.beep(); return }
        let op = Operation(title: title, symbol: symbol)
        operation = op
        let pw = password
        let control = op.control
        Task {
            let result = await Task.detached { Result { try work(pw, control) } }.value
            self.operation = nil
            switch result {
            case .success(let v): done(v)
            case .failure(let e as ArchiveError):
                switch e {
                case .needsPassword, .wrongPassword: askPassword(then: retry)
                case .cancelled: break
                default: message = AppMessage(title: "\(title) fehlgeschlagen", text: e.localizedDescription)
                }
            case .failure(let e):
                message = AppMessage(title: "\(title) fehlgeschlagen", text: e.localizedDescription)
            }
        }
    }

    // MARK: Entpacken

    /// Entpackt die Auswahl (oder alles, wenn nichts ausgewählt ist) mit einer Voreinstellung.
    func extract(preset: ExtractPreset, onlySelection: Bool = true) {
        let sel: Set<String>? = (onlySelection && !selection.isEmpty) ? selectionRoots : nil
        var chosen: URL
        switch preset.destination {
        case .nextToArchive: chosen = url.deletingLastPathComponent()
        case .desktop: chosen = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        case .downloads: chosen = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        case .custom: chosen = URL(fileURLWithPath: (preset.customPath as NSString).expandingTildeInPath)
        case .ask:
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
            panel.prompt = "Hier entpacken"
            panel.message = "Wohin soll „\(displayName)“ entpackt werden?"
            panel.directoryURL = url.deletingLastPathComponent()
            guard panel.runModal() == .OK, let u = panel.url else { return }
            chosen = u
        }
        if !FileManager.default.isWritableFile(atPath: chosen.path) {
            chosen = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        let archive = url
        let skip = Prefs.shared.excludeMacFiles
        let baseName = Self.baseName(of: archive)
        let dest = chosen
        let topCount = sel?.count ?? root.childNodes.count
        let wantFolder = preset.folderMode == .always || (preset.folderMode == .smart && topCount > 1 && sel == nil)
        run("Entpacken", symbol: "arrow.down.circle.fill", { pw, control in
            // Erst in einen versteckten Zwischenordner, dann ohne Überschreiben an die richtige Stelle schieben.
            let fm = FileManager.default
            let staging = dest.appendingPathComponent(".maczip-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: staging) }
            let tops = try ArchiveEngine.extract(archive, password: pw, selection: sel, to: staging, skipJunk: skip, control: control)
            var results: [URL] = []
            if wantFolder {
                let folder = Self.unique(dest.appendingPathComponent(baseName))
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                for t in tops where fm.fileExists(atPath: t.path) {
                    try fm.moveItem(at: t, to: folder.appendingPathComponent(t.lastPathComponent))
                }
                results = [folder]
            } else {
                for t in tops where fm.fileExists(atPath: t.path) {
                    let target = Self.unique(dest.appendingPathComponent(t.lastPathComponent))
                    try fm.moveItem(at: t, to: target)
                    results.append(target)
                }
            }
            return results
        }, retry: { [weak self] in self?.extract(preset: preset, onlySelection: onlySelection) }) { [weak self] (results: [URL]) in
            guard let self else { return }
            if preset.revealInFinder, !results.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(results) }
            if preset.trashArchive && sel == nil {
                for v in ArchiveEngine.volumes(for: archive) { try? FileManager.default.trashItem(at: v, resultingItemURL: nil) }
                AppModel.shared.close(self)
            }
        }
    }

    nonisolated static func baseName(of url: URL) -> String {
        var name = url.lastPathComponent
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst"] where name.lowercased().hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        let ext = url.pathExtension
        if ext.count == 3, Int(ext) != nil { name = url.deletingPathExtension().lastPathComponent; return (name as NSString).deletingPathExtension }
        return (name as NSString).deletingPathExtension
    }

    /// „Name“, „Name 2“, „Name 3“ … – nie etwas überschreiben.
    nonisolated static func unique(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var i = 2
        while true {
            var name = "\(base) \(i)"
            if !ext.isEmpty { name += ".\(ext)" }
            let u = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: u.path) { return u }
            i += 1
        }
    }

    // MARK: Ansehen, Öffnen, Ziehen

    /// Entpackt einzelne Dateien in einen Zwischenordner (für Quick Look, Öffnen, Ziehen).
    private func extractTemp(_ paths: Set<String>, kind: String, then: @escaping ([URL]) -> Void) {
        let archive = url
        let dir = TempDirs.fresh(kind)
        run("Vorbereiten", symbol: "eye.fill", { pw, control in
            try ArchiveEngine.extract(archive, password: pw, selection: paths, to: dir, skipJunk: false, control: control)
        }, retry: { [weak self] in self?.extractTemp(paths, kind: kind, then: then) }, done: then)
    }

    func quickLook() {
        if previewURL != nil { previewURL = nil; return }
        guard let n = selectedNodes.first else { return }
        extractTemp([n.path], kind: "Vorschau") { [weak self] urls in self?.previewURL = urls.first }
    }

    func open(_ node: Node) {
        if node.isDirectory { return }
        let path = node.path
        extractTemp([path], kind: "Bearbeiten") { [weak self] urls in
            guard let self, let u = urls.first else { return }
            let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            if self.isEditable { self.editedFiles.append((path, u, date)) }
            NSWorkspace.shared.open(u)
        }
    }

    /// Wird aufgerufen, wenn MacZip wieder nach vorne kommt: wurde eine geöffnete Datei geändert?
    func checkEditedFiles() {
        guard operation == nil, message == nil else { return }
        for (i, e) in editedFiles.enumerated() {
            let d = (try? e.file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? e.date
            if d > e.date {
                editedFiles[i].date = d
                let entry = e
                message = AppMessage(title: "„\(e.file.lastPathComponent)“ wurde geändert",
                                     text: "Soll die geänderte Datei ins Archiv „\(displayName)“ übernommen werden?",
                                     confirm: "Übernehmen") { [weak self] in
                    var c = ArchiveEngine.Changes()
                    c.replace = [entry.archivePath: entry.file]
                    self?.modify(c, title: "Übernehmen")
                }
                return
            }
        }
    }

    /// Für Ziehen in den Finder: Datei wird erst beim Loslassen entpackt.
    func dragProvider(for node: Node) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = node.name
        let archive = url, pw = password, path = node.path
        let type = node.isDirectory ? UTType.folder : (UTType(filenameExtension: (node.name as NSString).pathExtension) ?? .data)
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let dir = TempDirs.fresh("Ziehen")
                    let urls = try ArchiveEngine.extract(archive, password: pw, selection: [path], to: dir,
                                                         skipJunk: false, control: OperationControl())
                    completion(urls.first, false, nil)
                } catch { completion(nil, false, error) }
            }
            return nil
        }
        return provider
    }

    // MARK: Ändern

    func modify(_ changes: ArchiveEngine.Changes, title: String) {
        guard isEditable else {
            message = AppMessage(title: "Nicht veränderbar",
                                 text: "„\(formatName)“-Archive kann MacZip nur lesen. Tipp: Mit „Sichern unter …“ als ZIP oder 7z speichern, dann lässt es sich bearbeiten.")
            return
        }
        let archive = url
        let skip = Prefs.shared.excludeMacFiles
        run(title, symbol: "pencil.circle.fill", { pw, control in
            try ArchiveEngine.modify(archive, password: pw, changes: changes, excludeMac: skip, control: control)
        }, retry: { [weak self] in self?.modify(changes, title: title) }) { [weak self] _ in self?.load() }
    }

    func delete() {
        let roots = selectionRoots
        guard !roots.isEmpty else { return }
        let names = roots.sorted().prefix(3).map { "„\(($0 as NSString).lastPathComponent)“" }.joined(separator: ", ")
        let more = roots.count > 3 ? " und \(roots.count - 3) weitere" : ""
        let action = { [weak self] in
            var c = ArchiveEngine.Changes(); c.remove = roots
            self?.selection = []
            self?.modify(c, title: "Löschen")
        }
        if Prefs.shared.confirmDelete {
            message = AppMessage(title: "Aus dem Archiv löschen?", text: "\(names)\(more) wird aus dem Archiv entfernt. Das lässt sich nicht widerrufen.",
                                 confirm: "Löschen", destructive: true, action: action)
        } else { action() }
    }

    func rename(_ node: Node, to newName: String) {
        let clean = newName.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty, clean != node.name else { return }
        let parent = node.parentPath
        let newPath = parent.isEmpty ? clean : parent + "/" + clean
        guard allNodes[newPath] == nil else {
            message = AppMessage(title: "Name schon vergeben", text: "Es gibt bereits „\(clean)“ an dieser Stelle."); return
        }
        var c = ArchiveEngine.Changes(); c.rename = [node.path: newPath]
        modify(c, title: "Umbenennen")
    }

    /// Ordner, in den hinzugefügt wird: ausgewählter Ordner bzw. Ordner der ausgewählten Datei.
    var targetFolder: String {
        guard selection.count == 1, let n = selectedNodes.first else { return "" }
        return n.isDirectory ? n.path : n.parentPath
    }

    func newFolder(named name: String) {
        let clean = name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        let base = targetFolder
        let p = base.isEmpty ? clean : base + "/" + clean
        guard allNodes[p] == nil else { message = AppMessage(title: "Name schon vergeben", text: "„\(clean)“ gibt es hier schon."); return }
        var c = ArchiveEngine.Changes(); c.newFolders = [p]
        modify(c, title: "Neuer Ordner")
    }

    func add(_ urls: [URL], into folder: String? = nil) {
        let files = urls.filter { !TempDirs.isInside($0) && $0.standardizedFileURL != url.standardizedFileURL }
        guard !files.isEmpty else { return }
        var c = ArchiveEngine.Changes()
        c.add = files
        c.addInto = folder ?? targetFolder
        modify(c, title: "Hinzufügen")
    }

    func chooseFilesToAdd() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.prompt = "Hinzufügen"
        let folder = targetFolder
        panel.message = folder.isEmpty ? "Dateien zu „\(displayName)“ hinzufügen" : "Dateien in den Ordner „\(folder)“ hinzufügen"
        guard panel.runModal() == .OK else { return }
        add(panel.urls, into: folder)
    }

    // MARK: Testen

    func test() {
        let archive = url
        run("Testen", symbol: "checkmark.seal.fill", { pw, control in
            try ArchiveEngine.test(archive, password: pw, control: control)
        }, retry: { [weak self] in self?.test() }) { [weak self] r in
            if r.errors.isEmpty {
                self?.message = AppMessage(title: "Alles in Ordnung ✓", text: "Alle \(r.files) Einträge wurden geprüft – das Archiv ist unbeschädigt.", success: true)
            } else {
                self?.message = AppMessage(title: "Fehler gefunden", text: "\(r.errors.count) Problem(e):\n" + r.errors.prefix(8).joined(separator: "\n"))
            }
        }
    }

    // MARK: Sichern unter (umwandeln)

    func convert(to dest: URL, options: CompressOptions) {
        let archive = url
        let skip = Prefs.shared.excludeMacFiles
        run("Umwandeln", symbol: "arrow.triangle.2.circlepath.circle.fill", { pw, control in
            let tmp = TempDirs.fresh("Konvertieren")
            defer { try? FileManager.default.removeItem(at: tmp) }
            let half = OperationControl { f, d in control.progress(f / 2, d) }
            try ArchiveEngine.extract(archive, password: pw, selection: nil, to: tmp, skipJunk: skip, control: half)
            let items = try FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
            let second = OperationControl { f, d in control.progress(0.5 + f / 2, d) }
            if control.isCancelled { throw ArchiveError.cancelled }
            return try ArchiveEngine.create(at: dest, from: items, options: options, control: second)
        }, retry: { [weak self] in self?.convert(to: dest, options: options) }) { urls in
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    func rename(archiveTo newURL: URL) { url = newURL }
}

// MARK: - Meldungen

struct AppMessage: Identifiable {
    let id = UUID()
    var title: String
    var text: String
    var confirm: String? = nil
    var destructive = false
    var success = false
    var action: (() -> Void)? = nil
}
