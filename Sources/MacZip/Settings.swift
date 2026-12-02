import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - Entpacken-Voreinstellungen (wie die „Presets“ in BetterZip)

enum ExtractDestination: String, Codable, CaseIterable, Identifiable {
    case nextToArchive, desktop, downloads, ask, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nextToArchive: return "Neben dem Archiv"
        case .desktop: return "Schreibtisch"
        case .downloads: return "Downloads"
        case .ask: return "Jedes Mal fragen"
        case .custom: return "Fester Ordner"
        }
    }
}

enum FolderMode: String, Codable, CaseIterable, Identifiable {
    case smart, always, never
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart: return "Nur wenn nötig (mehrere Objekte)"
        case .always: return "Immer einen Ordner anlegen"
        case .never: return "Nie einen Ordner anlegen"
        }
    }
}

struct ExtractPreset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var destination: ExtractDestination
    var customPath: String = ""
    var folderMode: FolderMode = .smart
    var revealInFinder = true
    var trashArchive = false
    var symbol: String = "arrow.down.circle.fill"

    static let defaults: [ExtractPreset] = [
        ExtractPreset(name: "Hierher entpacken", destination: .nextToArchive, symbol: "arrow.down.circle.fill"),
        ExtractPreset(name: "Auf den Schreibtisch", destination: .desktop, symbol: "menubar.dock.rectangle"),
        ExtractPreset(name: "In Downloads", destination: .downloads, symbol: "arrow.down.to.line.circle.fill"),
        ExtractPreset(name: "Entpacken nach …", destination: .ask, symbol: "folder.badge.questionmark"),
        ExtractPreset(name: "Entpacken und Archiv löschen", destination: .nextToArchive, trashArchive: true, symbol: "trash.circle.fill"),
    ]
}

// MARK: - Komprimieren-Voreinstellungen

struct CompressPreset: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var format: CompressFormat
    var level: CompressionLevel
    var askPassword: Bool = false
    var symbol: String

    static let all: [CompressPreset] = [
        CompressPreset(name: "ZIP – Normal", format: .zip, level: .normal, symbol: "doc.zipper"),
        CompressPreset(name: "ZIP – mit Passwort", format: .zip, level: .normal, askPassword: true, symbol: "lock.doc.fill"),
        CompressPreset(name: "ZIP – Nur speichern", format: .zip, level: .store, symbol: "tray.full.fill"),
        CompressPreset(name: "7-Zip – Maximal", format: .sevenZip, level: .best, symbol: "archivebox.fill"),
        CompressPreset(name: "7-Zip – mit Passwort", format: .sevenZip, level: .best, askPassword: true, symbol: "lock.square.stack.fill"),
        CompressPreset(name: "TAR.XZ – Maximal", format: .txz, level: .best, symbol: "shippingbox.fill"),
        CompressPreset(name: "TAR.GZ – Normal", format: .tgz, level: .normal, symbol: "shippingbox"),
    ]
}

// MARK: - Gespeicherte Einstellungen

@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    @Published var extractPresets: [ExtractPreset] { didSet { save(extractPresets, "extractPresets") } }
    @Published var defaultPresetID: UUID? { didSet { d.set(defaultPresetID?.uuidString, forKey: "defaultPreset") } }
    @Published var hideMacFiles: Bool { didSet { d.set(hideMacFiles, forKey: "hideMacFiles") } }
    @Published var excludeMacFiles: Bool { didSet { d.set(excludeMacFiles, forKey: "excludeMacFiles") } }
    @Published var confirmDelete: Bool { didSet { d.set(confirmDelete, forKey: "confirmDelete") } }
    @Published var defaultFormat: CompressFormat { didSet { d.set(defaultFormat.rawValue, forKey: "defaultFormat") } }
    @Published var defaultLevel: CompressionLevel { didSet { d.set(defaultLevel.rawValue, forKey: "defaultLevel") } }
    @Published var revealAfterCompress: Bool { didSet { d.set(revealAfterCompress, forKey: "revealAfterCompress") } }
    @Published var recents: [String] { didSet { d.set(recents, forKey: "recents") } }

    private init() {
        d.register(defaults: ["hideMacFiles": true, "excludeMacFiles": true, "confirmDelete": true,
                              "revealAfterCompress": true])
        if let data = d.data(forKey: "extractPresets"),
           let p = try? JSONDecoder().decode([ExtractPreset].self, from: data), !p.isEmpty {
            extractPresets = p
        } else {
            extractPresets = ExtractPreset.defaults
        }
        defaultPresetID = d.string(forKey: "defaultPreset").flatMap(UUID.init(uuidString:))
        hideMacFiles = d.bool(forKey: "hideMacFiles")
        excludeMacFiles = d.bool(forKey: "excludeMacFiles")
        confirmDelete = d.bool(forKey: "confirmDelete")
        defaultFormat = CompressFormat(rawValue: d.string(forKey: "defaultFormat") ?? "") ?? .zip
        defaultLevel = CompressionLevel(rawValue: d.object(forKey: "defaultLevel") as? Int ?? 6) ?? .normal
        revealAfterCompress = d.bool(forKey: "revealAfterCompress")
        recents = d.stringArray(forKey: "recents") ?? []
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }

    var defaultPreset: ExtractPreset {
        extractPresets.first { $0.id == defaultPresetID } ?? extractPresets.first ?? ExtractPreset.defaults[0]
    }

    func noteRecent(_ url: URL) {
        var r = recents.filter { $0 != url.path }
        r.insert(url.path, at: 0)
        recents = Array(r.prefix(10))
    }
}

// MARK: - Hilfen

enum Fmt {
    static func bytes(_ n: Int64) -> String {
        n == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium; f.timeStyle = .short
        return f
    }()
}

enum ArchiveTypes {
    static let extensions: Set<String> = [
        "zip", "zipx", "jar", "war", "apk", "ipa", "cbz", "cbr", "xpi", "crx", "7z", "rar", "tar", "gz", "tgz",
        "bz2", "tbz", "tbz2", "xz", "txz", "lzma", "tlz", "z", "lz", "lz4", "zst", "tzst", "iso", "xar", "pkg",
        "cab", "cpio", "rpm", "deb", "lha", "lzh", "warc", "001", "taz", "cpgz", "dmg", "wim", "chm", "arj", "r00",
    ]
    static func isArchive(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        let ext = url.pathExtension.lowercased()
        if extensions.contains(ext) { return true }
        if ext.count == 3, Int(ext) != nil { return true }
        if let t = UTType(filenameExtension: ext), t.conforms(to: .archive) { return true }
        return false
    }
}

/// Symbole aus dem Finder, zwischengespeichert pro Dateiendung.
@MainActor
enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func icon(forName name: String, isDirectory: Bool) -> NSImage {
        let key = isDirectory ? "/folder" : (name as NSString).pathExtension.lowercased()
        if let i = cache[key] { return i }
        let type: UTType = isDirectory ? .folder : (UTType(filenameExtension: key) ?? .data)
        let img = NSWorkspace.shared.icon(for: type)
        cache[key] = img
        return img
    }
    static func kind(forName name: String, isDirectory: Bool) -> String {
        if isDirectory { return "Ordner" }
        let ext = (name as NSString).pathExtension
        if ext.isEmpty { return "Dokument" }
        return UTType(filenameExtension: ext)?.localizedDescription ?? "\(ext.uppercased())-Datei"
    }
}

enum TempDirs {
    static let base: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacZip", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func fresh(_ kind: String) -> URL {
        let u = base.appendingPathComponent(kind).appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func isInside(_ url: URL) -> Bool { url.standardizedFileURL.path.hasPrefix(base.standardizedFileURL.path) }
    static func cleanUp() {
        for k in ["Vorschau", "Ziehen", "Konvertieren"] {
            try? FileManager.default.removeItem(at: base.appendingPathComponent(k))
        }
    }
}
