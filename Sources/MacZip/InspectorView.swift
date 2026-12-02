import SwiftUI
import AppKit
import QuickLookThumbnailing

struct InspectorView: View {
    @ObservedObject var doc: ArchiveDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let nodes = doc.selectedNodes
                if nodes.count == 1, let n = nodes.first {
                    EntryInfo(doc: doc, node: n).id(n.path)
                } else if nodes.count > 1 {
                    MultiInfo(nodes: nodes)
                } else {
                    ArchiveInfo(doc: doc)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct InfoRow: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout).textSelection(.enabled)
        }
    }
}

private struct ArchiveInfo: View {
    @ObservedObject var doc: ArchiveDocument
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Spacer()
                Image(nsImage: NSWorkspace.shared.icon(forFile: doc.url.path)).resizable().frame(width: 110, height: 110)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                Spacer()
            }
            Text(doc.displayName).font(.title3.bold()).multilineTextAlignment(.leading).lineLimit(3)
            if doc.loaded {
                HStack { Badge(text: doc.formatName, color: Theme.color(for: doc.formatName))
                    if doc.hasEncryptedEntries { Badge(text: "Passwort", symbol: "lock.fill", color: Theme.orange) } }

                CompressionBar(original: doc.totalSize, packed: doc.archiveSize)

                VStack(alignment: .leading, spacing: 12) {
                    InfoRow(label: "Inhalt", value: "\(doc.fileCount) Dateien in \(doc.folderCount) Ordnern")
                    InfoRow(label: "Entpackte Größe", value: Fmt.bytes(doc.totalSize))
                    InfoRow(label: "Archivgröße", value: Fmt.bytes(doc.archiveSize))
                    InfoRow(label: "Ort", value: doc.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    if let d = try? doc.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                        InfoRow(label: "Geändert", value: Fmt.date.string(from: d))
                    }
                    InfoRow(label: "Bearbeiten", value: doc.isEditable ? "Möglich (hinzufügen, löschen, umbenennen)" : "Nur lesen")
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([doc.url])
                } label: { Label("Im Finder zeigen", systemImage: "macwindow") }
            }
            Text("Tipp: Wähle eine Datei aus, um eine Vorschau zu sehen. Leertaste = Quick Look, Doppelklick = öffnen.")
                .font(.caption).foregroundStyle(.tertiary)
        }
    }
}

struct CompressionBar: View {
    let original: Int64
    let packed: Int64
    var body: some View {
        let ratio = original > 0 ? min(1, Double(packed) / Double(original)) : 1
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Kompression").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(((1 - ratio) * 100).rounded())) % gespart").font(.caption.bold()).foregroundStyle(Theme.pink)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.brand.opacity(0.25))
                    Capsule().fill(Theme.brand).frame(width: max(6, g.size.width * ratio))
                }
            }
            .frame(height: 10)
        }
    }
}

private struct MultiInfo: View {
    let nodes: [Node]
    var body: some View {
        let roots = nodes.filter { n in !nodes.contains { n.path.hasPrefix($0.path + "/") } }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer()
                ZStack {
                    ForEach(Array(roots.prefix(3).enumerated()), id: \.offset) { i, n in
                        Image(nsImage: Icons.icon(forName: n.name, isDirectory: n.isDirectory)).resizable().frame(width: 84, height: 84)
                            .rotationEffect(.degrees(Double(i - 1) * 9)).offset(x: CGFloat(i - 1) * 16)
                    }
                }
                .frame(height: 110)
                Spacer()
            }
            Text("\(nodes.count) Objekte ausgewählt").font(.title3.bold())
            InfoRow(label: "Zusammen", value: Fmt.bytes(roots.reduce(0) { $0 + $1.size }))
            InfoRow(label: "Dateien", value: "\(roots.reduce(0) { $0 + $1.fileCount })")
        }
    }
}

private struct EntryInfo: View {
    @ObservedObject var doc: ArchiveDocument
    let node: Node
    @State private var thumbnail: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer()
                Group {
                    if let t = thumbnail {
                        Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                    } else {
                        Image(nsImage: Icons.icon(forName: node.name, isDirectory: node.isDirectory)).resizable()
                            .aspectRatio(contentMode: .fit).frame(width: 110)
                    }
                }
                .frame(maxWidth: 230, maxHeight: 200)
                Spacer()
            }
            Text(node.name).font(.title3.bold()).lineLimit(3)
            HStack {
                Badge(text: node.isDirectory ? "Ordner" : Icons.kindCached(node.name), color: node.isDirectory ? Theme.teal : Theme.violet)
                if node.encrypted { Badge(text: "Verschlüsselt", symbol: "lock.fill", color: Theme.orange) }
            }
            VStack(alignment: .leading, spacing: 12) {
                InfoRow(label: "Größe", value: Fmt.bytes(node.size) + (node.size > 0 ? " (\(node.size.formatted()) Bytes)" : ""))
                if node.isDirectory { InfoRow(label: "Enthält", value: "\(node.fileCount) Dateien") }
                if let d = node.modified { InfoRow(label: "Geändert", value: Fmt.date.string(from: d)) }
                InfoRow(label: "Pfad im Archiv", value: node.path)
            }
            if !node.isDirectory {
                HStack {
                    Button { doc.quickLook() } label: { Label("Quick Look", systemImage: "eye") }
                    Button { doc.open(node) } label: { Label("Öffnen", systemImage: "arrow.up.forward.app") }
                }
                .controlSize(.small)
            }
        }
        .task { await loadThumbnail() }
    }

    /// Vorschaubild für kleinere Dateien: kurz in einen Zwischenordner entpacken und vom System rendern lassen.
    private func loadThumbnail() async {
        guard !node.isDirectory, node.size > 0, node.size < 40_000_000, !node.encrypted || doc.password != nil else { return }
        let archive = doc.url, pw = doc.password, path = node.path
        let dir = TempDirs.fresh("Vorschau")
        let found: URL?? = try? await Task.detached(operation: {
            try ArchiveEngine.extract(archive, password: pw, selection: [path], to: dir, skipJunk: false, control: OperationControl()).first
        }).value
        guard let file = found ?? nil else { return }
        let req = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 460, height: 400),
                                               scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
            thumbnail = rep.nsImage
        }
    }
}
