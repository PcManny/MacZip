import SwiftUI
import AppKit
import QuickLook
import UniformTypeIdentifiers

struct ArchiveView: View {
    @ObservedObject var doc: ArchiveDocument
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var prefs: Prefs
    @State private var dropTargeted = false
    @State private var showRename = false
    @State private var showNewFolder = false
    @State private var showSaveAs = false
    @State private var nameText = ""
    @State private var renameNode: Node?

    var body: some View {
        VStack(spacing: 0) {
            ArchiveHeader(doc: doc)
            Divider()
            content
            Divider()
            StatusBar(doc: doc)
        }
        .navigationTitle(doc.displayName)
        .navigationSubtitle(doc.loaded ? doc.formatName : "Wird gelesen …")
        .toolbar { toolbar }
        .background(ToolbarLabels())
        .searchable(text: $doc.search, placement: .toolbar, prompt: "Im Archiv suchen")
        .inspector(isPresented: $model.showInspector) {
            InspectorView(doc: doc)
                .inspectorColumnWidth(min: 240, ideal: 280, max: 380)
        }
        .overlay(alignment: .bottom) {
            if let op = doc.operation { OperationCard(op: op) }
        }
        .animation(.spring(duration: 0.3), value: doc.operation?.id)
        .quickLookPreview($doc.previewURL)
        .sheet(isPresented: $doc.needsPassword) { PasswordSheet(doc: doc) }
        .sheet(isPresented: $showSaveAs) {
            CompressSheet(files: [], preset: nil, convert: doc)
        }
        .messageAlert($doc.message)
        .alert("Umbenennen", isPresented: $showRename) {
            TextField("Neuer Name", text: $nameText)
            Button("Umbenennen") { if let n = renameNode { doc.rename(n, to: nameText) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Neuer Name für „\(renameNode?.name ?? "")“:") }
        .alert("Neuer Ordner", isPresented: $showNewFolder) {
            TextField("Name", text: $nameText)
            Button("Anlegen") { doc.newFolder(named: nameText) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(doc.targetFolder.isEmpty ? "Ordner auf der obersten Ebene anlegen:" : "Ordner in „\(doc.targetFolder)“ anlegen:")
        }
        .onReceive(NotificationCenter.default.publisher(for: .renameRequest)) { _ in startRename() }
        .onReceive(NotificationCenter.default.publisher(for: .newFolderRequest)) { _ in startNewFolder() }
        .onReceive(NotificationCenter.default.publisher(for: .saveAsRequest)) { _ in showSaveAs = true }
    }

    @ViewBuilder private var content: some View {
        if !doc.loaded {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Archiv wird gelesen …").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if doc.rows.isEmpty && !doc.search.isEmpty {
            ContentUnavailableView.search(text: doc.search)
        } else if doc.rows.isEmpty {
            ContentUnavailableView {
                Label("Leeres Archiv", systemImage: "archivebox")
            } description: {
                Text(doc.isEditable ? "Ziehe Dateien hierher, um sie hinzuzufügen." : "Dieses Archiv enthält nichts.")
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { drop($0) }
        } else {
            table
        }
    }

    private var table: some View {
        Table(doc.rows, children: \.children, selection: $doc.selection, sortOrder: $doc.sortOrder) {
            TableColumn("Name", value: \.name) { row in
                NameCell(row: row, doc: doc, showPath: !doc.search.isEmpty)
            }
            .width(min: 180, ideal: 300)
            TableColumn("Größe", value: \.size) { row in
                Text(Fmt.bytes(row.size)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)
            TableColumn("Geändert", value: \.modified) { row in
                Text(row.node.modified.map { Fmt.date.string(from: $0) } ?? "–").foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 140)
            TableColumn("Art", value: \.kind) { row in
                Text(row.kind).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 120)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            contextMenu(ids)
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first, let n = doc.node(id), !n.isDirectory { doc.open(n) }
        }
        .onKeyPress(.space) { doc.quickLook(); return .handled }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { drop($0) }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.brand, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(6)
                    .overlay(alignment: .bottom) {
                        Badge(text: doc.isEditable ? "Zum Archiv hinzufügen" : "Dieses Format ist schreibgeschützt",
                              symbol: "plus.circle.fill", color: doc.isEditable ? Theme.pink : Theme.red)
                            .padding(16)
                    }
                    .allowsHitTesting(false)
            }
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        loadURLs(providers) { urls in doc.add(urls) }
        return true
    }

    @ViewBuilder private func contextMenu(_ ids: Set<String>) -> some View {
        let nodes = ids.compactMap { doc.node($0) }
        if let n = nodes.first, nodes.count == 1, !n.isDirectory {
            Button("Öffnen") { doc.open(n) }
            Button("Quick Look") { doc.selection = ids; doc.quickLook() }
            Divider()
        }
        Menu("Entpacken") {
            ForEach(prefs.extractPresets) { p in
                Button(p.name) { doc.selection = ids; doc.extract(preset: p) }
            }
        }
        if doc.isEditable {
            Divider()
            if nodes.count == 1 { Button("Umbenennen …") { doc.selection = ids; startRename() } }
            Button("Neuer Ordner …") { doc.selection = ids; startNewFolder() }
            Button("Dateien hinzufügen …") { doc.selection = ids; doc.chooseFilesToAdd() }
            Divider()
            Button("Aus dem Archiv löschen", role: .destructive) { doc.selection = ids; doc.delete() }
        }
        Divider()
        Button("Pfad kopieren") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(nodes.map(\.path).joined(separator: "\n"), forType: .string)
        }
    }

    private func startRename() {
        guard doc.isEditable, let n = doc.selectedNodes.first, doc.selection.count == 1 else { NSSound.beep(); return }
        renameNode = n; nameText = n.name; showRename = true
    }

    private func startNewFolder() {
        guard doc.isEditable else { NSSound.beep(); return }
        nameText = "Neuer Ordner"; showNewFolder = true
    }

    // MARK: Werkzeugleiste

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { doc.extract(preset: prefs.defaultPreset) } label: {
                Label { Text("Entpacken") } icon: { ToolIcon(symbol: "arrow.down.circle.fill", color: Theme.green) }
            }
            .help(doc.selection.isEmpty ? "Alles entpacken (\(prefs.defaultPreset.name))" : "Auswahl entpacken (\(prefs.defaultPreset.name))")

            Menu {
                ForEach(prefs.extractPresets) { p in
                    Button { doc.extract(preset: p) } label: { Label(p.name, systemImage: p.symbol) }
                }
                Divider()
                Button("Alles entpacken (Auswahl ignorieren)") { doc.extract(preset: prefs.defaultPreset, onlySelection: false) }
                SettingsLink { Text("Voreinstellungen bearbeiten …") }
            } label: {
                Label("Entpacken nach", systemImage: "chevron.down.circle")
            }
            .menuIndicator(.hidden)
            .help("Entpacken mit Voreinstellung …")

            Button { doc.chooseFilesToAdd() } label: {
                Label { Text("Hinzufügen") } icon: { ToolIcon(symbol: "plus.circle.fill", color: Theme.blue) }
            }
            .disabled(!doc.isEditable)
            .help("Dateien hinzufügen")

            Button { startNewFolder() } label: {
                Label { Text("Neuer Ordner") } icon: { ToolIcon(symbol: "folder.fill.badge.plus", color: Theme.teal) }
            }
            .disabled(!doc.isEditable)
            .help("Neuer Ordner im Archiv")

            Button { doc.delete() } label: {
                Label { Text("Löschen") } icon: { ToolIcon(symbol: "trash.fill", color: Theme.red) }
            }
            .disabled(!doc.isEditable || doc.selection.isEmpty)
            .help("Auswahl aus dem Archiv löschen")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { doc.quickLook() } label: {
                Label { Text("Ansehen") } icon: { ToolIcon(symbol: "eye.fill", color: Theme.violet) }
            }
            .disabled(doc.selection.count != 1)
            .help("Quick Look (Leertaste)")

            Button { doc.test() } label: {
                Label { Text("Testen") } icon: { ToolIcon(symbol: "checkmark.seal.fill", color: Theme.orange) }
            }
            .help("Archiv auf Fehler prüfen")

            Button { showSaveAs = true } label: {
                Label { Text("Sichern unter") } icon: { ToolIcon(symbol: "square.and.arrow.down.on.square.fill", color: Theme.pink) }
            }
            .help("In anderem Format speichern")

            Button { NSWorkspace.shared.activateFileViewerSelecting([doc.url]) } label: {
                Label { Text("Finder") } icon: { ToolIcon(symbol: "macwindow.on.rectangle", color: Theme.blue) }
            }
            .help("Archiv im Finder zeigen")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showInspector.toggle() } label: {
                Label("Informationen", systemImage: "sidebar.trailing")
            }
            .help("Informationen ein-/ausblenden")
        }
    }
}

// MARK: - Bausteine

struct NameCell: View {
    let row: Row
    let doc: ArchiveDocument
    let showPath: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: Icons.icon(forName: row.name, isDirectory: row.node.isDirectory))
                .resizable().frame(width: 18, height: 18)
            Text(row.name).lineLimit(1).truncationMode(.middle)
            if showPath, !row.node.parentPath.isEmpty {
                Text(row.node.parentPath).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            }
            if row.node.encrypted {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.orange)
            }
            if row.node.isDirectory {
                Text("\(row.node.fileCount)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 5).background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
        .onDrag { doc.dragProvider(for: row.node) }
    }
}

struct ArchiveHeader: View {
    @ObservedObject var doc: ArchiveDocument
    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: doc.url.path)).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(doc.displayName).font(.title3.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    if doc.loaded {
                        Badge(text: doc.formatName, symbol: "archivebox.fill", color: Theme.color(for: doc.formatName))
                        if doc.hasEncryptedEntries { Badge(text: "Verschlüsselt", symbol: "lock.fill", color: Theme.orange) }
                        if !doc.isEditable { Badge(text: "Nur lesen", symbol: "eye", color: .secondary) }
                        Text(doc.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                    }
                }
            }
            Spacer()
            if doc.loaded { RatioRing(original: doc.totalSize, packed: doc.archiveSize).frame(width: 44, height: 44) }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(LinearGradient(colors: [Theme.violet.opacity(0.10), Theme.pink.opacity(0.06), .clear],
                                   startPoint: .leading, endPoint: .trailing))
    }
}

/// Ring, der zeigt, wie viel Platz die Kompression spart.
struct RatioRing: View {
    let original: Int64
    let packed: Int64
    var saved: Double { original > 0 ? max(0, 1 - Double(packed) / Double(original)) : 0 }
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 6)
            Circle().trim(from: 0, to: saved)
                .stroke(AngularGradient(colors: [Theme.violet, Theme.pink, Theme.orange], center: .center),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((saved * 100).rounded()))%").font(.system(size: 11, weight: .bold).monospacedDigit())
        }
        .help("Platzersparnis durch Kompression")
    }
}

struct StatusBar: View {
    @ObservedObject var doc: ArchiveDocument
    var body: some View {
        HStack(spacing: 10) {
            if doc.selection.isEmpty {
                Label("\(doc.fileCount) Dateien, \(doc.folderCount) Ordner", systemImage: "doc.on.doc")
                Text("·")
                Text("\(Fmt.bytes(doc.totalSize)) entpackt → \(Fmt.bytes(doc.archiveSize)) im Archiv")
            } else {
                let nodes = doc.selectedNodes
                let size = nodes.filter { n in !nodes.contains { n.path.hasPrefix($0.path + "/") } }.reduce(Int64(0)) { $0 + $1.size }
                Label("\(doc.selection.count) ausgewählt", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.pink)
                Text("·")
                Text(Fmt.bytes(size))
            }
            Spacer()
            if !doc.isEditable && doc.loaded {
                Text("Schreibgeschützt – zum Bearbeiten „Sichern unter“ ZIP/7z").foregroundStyle(.tertiary)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 6)
    }
}

// MARK: - Passwort

struct PasswordSheet: View {
    @ObservedObject var doc: ArchiveDocument
    @State private var text = ""
    var body: some View {
        VStack(spacing: 16) {
            IconTile(symbol: "lock.fill", gradient: Theme.warm, size: 56)
            Text("Passwort für „\(doc.displayName)“").font(.headline)
            Text("Dieses Archiv ist verschlüsselt. Bitte gib das Passwort ein.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            SecureField("Passwort", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
                .onSubmit { submit() }
            if doc.passwordWasWrong {
                Label("Das Passwort war falsch. Bitte noch einmal versuchen.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(Theme.red)
            }
            HStack {
                Button("Abbrechen", role: .cancel) { doc.cancelPassword() }.keyboardShortcut(.cancelAction)
                Button("Öffnen") { submit() }.keyboardShortcut(.defaultAction).disabled(text.isEmpty)
                    .tint(Theme.pink).buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(width: 380)
    }
    private func submit() { guard !text.isEmpty else { return }; doc.submitPassword(text) }
}

/// Werkzeugleiste immer mit Symbol UND Text zeigen (wie BetterZip).
struct ToolbarLabels: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { apply(v) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { apply(v) }
    }
    private func apply(_ v: NSView) {
        guard let tb = v.window?.toolbar, tb.displayMode != .iconAndLabel else { return }
        tb.displayMode = .iconAndLabel
    }
}
