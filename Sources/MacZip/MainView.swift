import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
        } detail: {
            detail
        }
        .sheet(item: $model.compressRequest) { req in
            CompressSheet(files: req.files, preset: req.preset, convert: nil)
        }
        .overlay(alignment: .bottom) {
            if let op = model.operation { OperationCard(op: op) }
        }
        .animation(.spring(duration: 0.3), value: model.operation?.id)
        .messageAlert($model.message)
    }

    @ViewBuilder private var detail: some View {
        switch model.sidebar {
        case .archive(let id):
            if let doc = model.documents.first(where: { $0.id == id }) {
                ArchiveView(doc: doc).id(doc.id)
            } else { WelcomeView() }
        case .place(let url):
            PlaceBrowser(folder: url).id(url)
        default:
            WelcomeView()
        }
    }
}

// MARK: - Seitenleiste

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var prefs: Prefs

    private var places: [(String, String, Color, URL)] {
        let fm = FileManager.default
        return [
            ("Downloads", "arrow.down.circle.fill", Theme.green, fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]),
            ("Schreibtisch", "menubar.dock.rectangle", Theme.blue, fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]),
            ("Dokumente", "doc.fill", Theme.orange, fm.urls(for: .documentDirectory, in: .userDomainMask)[0]),
        ]
    }

    var body: some View {
        List(selection: $model.sidebar) {
            Label { Text("Start") } icon: { ToolIcon(symbol: "sparkles", color: Theme.pink) }
                .tag(SidebarItem.start)

            Section("Geöffnete Archive") {
                if model.documents.isEmpty {
                    Text("Noch keines – Archiv hierher ziehen")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(model.documents) { doc in
                    SidebarArchiveRow(doc: doc)
                        .tag(SidebarItem.archive(doc.id))
                        .contextMenu {
                            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([doc.url]) }
                            Button("Schließen") { model.close(doc) }
                        }
                }
            }

            Section("Archive durchsuchen") {
                ForEach(places, id: \.0) { p in
                    Label { Text(p.0) } icon: { ToolIcon(symbol: p.1, color: p.2) }
                        .tag(SidebarItem.place(p.3))
                }
            }

            let recents = prefs.recents.filter { FileManager.default.fileExists(atPath: $0) }
            if !recents.isEmpty {
                Section("Zuletzt geöffnet") {
                    ForEach(recents.prefix(6), id: \.self) { path in
                        Button {
                            model.openArchive(URL(fileURLWithPath: path))
                        } label: {
                            Label {
                                Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                            } icon: {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 16, height: 16)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            loadURLs(providers) { model.open($0) }
            return true
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Button { model.showNewArchivePanel() } label: {
                    Label("Neues Archiv", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.pink)
                Button { model.showOpenPanel() } label: {
                    Image(systemName: "folder.fill").accessibilityLabel("Archiv öffnen")
                }
                .help("Archiv öffnen …")
            }
            .controlSize(.large)
            .padding(12)
        }
    }
}

struct SidebarArchiveRow: View {
    @ObservedObject var doc: ArchiveDocument
    var body: some View {
        Label {
            HStack {
                Text(doc.displayName).lineLimit(1).truncationMode(.middle)
                Spacer()
                if doc.operation != nil { ProgressView().controlSize(.mini) }
                else if doc.hasEncryptedEntries { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.orange) }
            }
        } icon: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: doc.url.path)).resizable().frame(width: 18, height: 18)
        }
    }
}

/// Liest Datei-URLs aus einem Drop.
func loadURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var urls: [URL] = []
    for p in providers where p.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { u, _ in
            if let u { lock.lock(); urls.append(u); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) {
        let result = urls
        MainActor.assumeIsolated { completion(result) }
    }
}

// MARK: - Ordner nach Archiven durchsuchen

struct PlaceBrowser: View {
    let folder: URL
    @EnvironmentObject var model: AppModel
    @State private var files: [PlaceFile] = []
    @State private var selection: Set<URL> = []
    @State private var sortOrder = [KeyPathComparator(\PlaceFile.date, order: .reverse)]

    struct PlaceFile: Identifiable, Hashable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
        let size: Int64
        let date: Date
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading) {
                    Text("Archive in „\(FileManager.default.displayName(atPath: folder.path))“").font(.title3.bold())
                    Text("\(files.count) Archive · Doppelklick öffnet").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            Divider()
            if files.isEmpty {
                ContentUnavailableView("Keine Archive gefunden", systemImage: "archivebox",
                                       description: Text("In diesem Ordner liegen keine ZIP-, 7z-, RAR- oder ähnliche Dateien."))
            } else {
                Table(files, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("Name", value: \.name) { f in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path)).resizable().frame(width: 18, height: 18)
                            Text(f.name)
                        }
                    }
                    TableColumn("Größe", value: \.size) { f in Text(Fmt.bytes(f.size)).monospacedDigit().foregroundStyle(.secondary) }
                        .width(90)
                    TableColumn("Geändert", value: \.date) { f in Text(Fmt.date.string(from: f.date)).foregroundStyle(.secondary) }
                        .width(160)
                }
                .contextMenu(forSelectionType: URL.self) { urls in
                    Button("Öffnen") { model.open(Array(urls)) }
                    Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
                } primaryAction: { urls in model.open(Array(urls)) }
                .onChange(of: sortOrder) { _, o in files.sort(using: o) }
            }
        }
        .navigationTitle("MacZip")
        .task { load() }
    }

    private func load() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        files = items.filter(ArchiveTypes.isArchive).map { u in
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return PlaceFile(url: u, size: Int64(v?.fileSize ?? 0), date: v?.contentModificationDate ?? .distantPast)
        }
        files.sort(using: sortOrder)
    }
}
