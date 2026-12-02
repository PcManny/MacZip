import Foundation
import CArchive

// MARK: - Datentypen

/// Ein Eintrag im Archiv, so wie libarchive ihn liefert (Pfad ohne führendes "./" und ohne "/" am Ende).
struct ArchiveItem: Sendable {
    var path: String
    var isDirectory: Bool
    var isSymlink: Bool
    var size: Int64
    var modified: Date?
    var encrypted: Bool
}

struct ArchiveListing: Sendable {
    var items: [ArchiveItem]
    var formatName: String
    var filterName: String
    var hasEncryptedEntries: Bool
}

enum ArchiveError: LocalizedError {
    case open(String)
    case needsPassword
    case wrongPassword
    case unsupportedEncryption
    case read(String)
    case write(String)
    case notEditable
    case cancelled

    var errorDescription: String? {
        switch self {
        case .open(let s): return "Das Archiv lässt sich nicht öffnen: \(s)"
        case .needsPassword: return "Dieses Archiv ist mit einem Passwort geschützt."
        case .wrongPassword: return "Das Passwort ist falsch."
        case .unsupportedEncryption:
            return "Dieses Archiv ist auf eine Art verschlüsselt, die macOS nicht entschlüsseln kann (z. B. verschlüsseltes 7z oder RAR)."
        case .read(let s): return "Fehler beim Lesen: \(s)"
        case .write(let s): return "Fehler beim Schreiben: \(s)"
        case .notEditable: return "Dieses Archivformat kann nur gelesen, aber nicht verändert werden."
        case .cancelled: return "Abgebrochen."
        }
    }
}

/// Für Fortschritt und Abbrechen. Wird vom Hintergrund-Thread gelesen und geschrieben.
final class OperationControl: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancelled = false
    private var lastReport = Date.distantPast
    let report: @Sendable (Double, String) -> Void

    init(report: @escaping @Sendable (Double, String) -> Void = { _, _ in }) { self.report = report }

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }

    /// Meldet höchstens ~20× pro Sekunde, damit die Oberfläche nicht überflutet wird.
    func progress(_ fraction: Double, _ text: String, force: Bool = false) {
        let now = Date()
        lock.lock()
        let due = force || now.timeIntervalSince(lastReport) > 0.05
        if due { lastReport = now }
        lock.unlock()
        if due { report(min(max(fraction, 0), 1), text) }
    }
}

// MARK: - Formate zum Erstellen

enum CompressFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case zip, sevenZip = "7z", tar, tgz = "tar.gz", tbz = "tar.bz2", txz = "tar.xz"
    var id: String { rawValue }
    var fileExtension: String { rawValue }
    var title: String {
        switch self {
        case .zip: return "ZIP (empfohlen, überall lesbar)"
        case .sevenZip: return "7-Zip (7z, sehr klein)"
        case .tar: return "TAR (unkomprimiert)"
        case .tgz: return "TAR + GZip (tar.gz)"
        case .tbz: return "TAR + BZip2 (tar.bz2)"
        case .txz: return "TAR + XZ (tar.xz, sehr klein)"
        }
    }
    var shortTitle: String {
        switch self {
        case .zip: return "ZIP"; case .sevenZip: return "7z"; case .tar: return "TAR"
        case .tgz: return "TAR.GZ"; case .tbz: return "TAR.BZ2"; case .txz: return "TAR.XZ"
        }
    }
    var supportsPassword: Bool { self == .zip || (self == .sevenZip && SevenZip.available) }

    /// Format eines vorhandenen Archivs anhand des Namens – nur für Formate, die wir auch schreiben können.
    static func forExisting(_ url: URL) -> CompressFormat? {
        let n = url.lastPathComponent.lowercased()
        if n.hasSuffix(".tar.gz") || n.hasSuffix(".tgz") { return .tgz }
        if n.hasSuffix(".tar.bz2") || n.hasSuffix(".tbz") || n.hasSuffix(".tbz2") { return .tbz }
        if n.hasSuffix(".tar.xz") || n.hasSuffix(".txz") { return .txz }
        if n.hasSuffix(".tar") { return .tar }
        if n.hasSuffix(".7z") { return .sevenZip }
        if n.hasSuffix(".zip") || n.hasSuffix(".cbz") { return .zip }
        return nil
    }
}

enum CompressionLevel: Int, CaseIterable, Identifiable, Codable, Sendable {
    case store = 0, fast = 1, normal = 6, best = 9
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .store: return "Nur speichern"; case .fast: return "Schnell"
        case .normal: return "Normal"; case .best: return "Maximal"
        }
    }
}

enum ZipEncryption: String, CaseIterable, Identifiable, Codable, Sendable {
    case aes256, zipcrypt
    var id: String { rawValue }
    var title: String { self == .aes256 ? "AES-256 (sicher)" : "ZipCrypto (kompatibel mit Windows)" }
}

struct CompressOptions: Sendable {
    var format: CompressFormat = .zip
    var level: CompressionLevel = .normal
    var password: String = ""
    var encryption: ZipEncryption = .aes256
    var excludeMacFiles = true
    var splitBytes: Int64 = 0
}

/// Mac-eigene Hilfsdateien, die auf anderen Rechnern nur stören.
enum MacJunk {
    static func isJunk(_ path: String) -> Bool {
        let comps = path.split(separator: "/")
        if comps.contains("__MACOSX") { return true }
        guard let last = comps.last else { return false }
        return last == ".DS_Store" || last.hasPrefix("._") || last == ".Spotlight-V100"
            || last == ".Trashes" || last == ".fseventsd" || last == "Icon\r"
    }
}

// MARK: - Lese-Handle

private final class Reader {
    let a: OpaquePointer

    init(urls: [URL], password: String?, raw: Bool) throws {
        guard let a = archive_read_new() else { throw ArchiveError.open("Kein Speicher") }
        self.a = a
        archive_read_support_filter_all(a)
        if raw {
            archive_read_support_format_raw(a)
        } else {
            archive_read_support_format_all(a)
            archive_read_support_format_empty(a)
        }
        if let p = password, !p.isEmpty { archive_read_add_passphrase(a, p) }
        let r: Int32
        if urls.count == 1 {
            r = archive_read_open_filename(a, urls[0].path, 1 << 16)
        } else {
            let ptrs = UnsafeMutablePointer<UnsafePointer<CChar>?>.allocate(capacity: urls.count + 1)
            let dups = urls.map { strdup($0.path) }
            for (i, d) in dups.enumerated() { ptrs[i] = UnsafePointer(d) }
            ptrs[urls.count] = nil
            r = archive_read_open_filenames(a, ptrs, 1 << 16)
            dups.forEach { free($0) }
            ptrs.deallocate()
        }
        if r != ARCHIVE_OK {
            let msg = Reader.error(a)
            archive_read_free(a)
            throw ArchiveError.open(msg)
        }
    }

    deinit { archive_read_free(a) }

    static func error(_ a: OpaquePointer) -> String {
        if let e = archive_error_string(a) { return String(cString: e) }
        return "Unbekannter Fehler"
    }
    var errorText: String { Reader.error(a) }

    /// Nächster Eintrag. nil = Ende.
    func next() throws -> OpaquePointer? {
        var entry: OpaquePointer?
        while true {
            let r = archive_read_next_header(a, &entry)
            if r == ARCHIVE_EOF { return nil }
            if r == ARCHIVE_OK || r == ARCHIVE_WARN { return entry }
            if r == ARCHIVE_RETRY { continue }
            throw ArchiveEngine.mapError(errorText, hasPassword: false)
        }
    }
}

// MARK: - Engine

enum ArchiveEngine {

    static func mapError(_ text: String, hasPassword: Bool) -> ArchiveError {
        let t = text.lowercased()
        if t.contains("incorrect passphrase") || t.contains("wrong passphrase") { return .wrongPassword }
        if t.contains("passphrase") { return hasPassword ? .wrongPassword : .needsPassword }
        if t.contains("encrypt") && (t.contains("not supported") || t.contains("unsupported")) { return .unsupportedEncryption }
        return .read(text)
    }

    /// Alle Teile eines geteilten Archivs (name.001, name.002 …) oder nur die Datei selbst.
    static func volumes(for url: URL) -> [URL] {
        let ext = url.pathExtension
        guard ext.count == 3, let n = Int(ext), n >= 1 else { return [url] }
        let base = url.deletingPathExtension()
        var parts: [URL] = []
        var i = 1
        while true {
            let u = base.appendingPathExtension(String(format: "%03d", i))
            guard FileManager.default.fileExists(atPath: u.path) else { break }
            parts.append(u); i += 1
        }
        return parts.isEmpty ? [url] : parts
    }

    static func normalize(_ raw: String) -> String {
        var p = raw
        while p.hasPrefix("./") { p.removeFirst(2) }
        while p.hasPrefix("/") { p.removeFirst() }
        while p.hasSuffix("/") { p.removeLast() }
        // „..“ niemals zulassen (Schutz vor Archiven, die außerhalb des Ziels schreiben wollen)
        let comps = p.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != ".." && $0 != "." }
        return comps.joined(separator: "/")
    }

    private static func path(of e: OpaquePointer) -> String {
        if let p = archive_entry_pathname_utf8(e) { return String(cString: p) }
        if let p = archive_entry_pathname(e) { return String(cString: p) }
        return ""
    }

    /// Öffnet normal; ist es kein Archiv, aber komprimiert (z. B. datei.txt.gz), wird es als Einzeldatei gelesen.
    private static func openReader(_ url: URL, password: String?) throws -> (Reader, raw: Bool) {
        let vols = volumes(for: url)
        do {
            // Probe: Text in .gz wird sonst fälschlich als „mtree“-Liste erkannt → dann als Einzeldatei lesen.
            let probe = try Reader(urls: vols, password: password, raw: false)
            if (try? probe.next()) != nil, archive_filter_count(probe.a) > 1,
               let f = archive_format_name(probe.a), String(cString: f).lowercased().contains("mtree") {
                return (try Reader(urls: vols, password: password, raw: true), true)
            }
            let r = try Reader(urls: vols, password: password, raw: false)
            return (r, false)
        } catch {
            let r = try Reader(urls: vols, password: password, raw: true)
            guard archive_filter_count(r.a) > 1 else { throw error }
            return (r, true)
        }
    }

    /// Name für eine komprimierte Einzeldatei (bild.png.gz → bild.png).
    private static func rawName(_ url: URL) -> String {
        let n = url.deletingPathExtension().lastPathComponent
        return n.isEmpty ? "Inhalt" : n
    }

    // MARK: Auflisten

    static func list(_ url: URL, password: String?) throws -> ArchiveListing {
        if SevenZip.prefers(url) { return try SevenZip.list(url, password: password) }
        do {
            return try listLibarchive(url, password: password)
        } catch {
            // Was macOS nicht kann (verschlüsselte Archive, DMG, WIM, NSIS …), versucht 7-Zip.
            guard SevenZip.available else { throw error }
            if case ArchiveError.needsPassword = error { throw error }
            if case ArchiveError.wrongPassword = error { throw error }
            let l = try SevenZip.list(url, password: password)
            SevenZip.rememberFallback(url)
            return l
        }
    }

    private static func listLibarchive(_ url: URL, password: String?) throws -> ArchiveListing {
        var (reader, raw) = try openReader(url, password: password)
        var items: [ArchiveItem] = []
        do {
            while let e = try reader.next() {
                appendItem(e, raw: raw, url: url, into: &items)
                archive_read_data_skip(reader.a)
            }
        } catch {
            // „Unrecognized archive format“ erst beim ersten Eintrag → als Einzeldatei versuchen
            guard items.isEmpty, !raw else { throw error }
            let r = try Reader(urls: volumes(for: url), password: password, raw: true)
            guard archive_filter_count(r.a) > 1 else { throw error }
            reader = r; raw = true
            while let e = try reader.next() {
                appendItem(e, raw: raw, url: url, into: &items)
                archive_read_data_skip(reader.a)
            }
        }
        let fmt = archive_format_name(reader.a).map { String(cString: $0) } ?? ""
        let flt = archive_filter_name(reader.a, 0).map { String(cString: $0) } ?? ""
        let enc = items.contains { $0.encrypted } || archive_read_has_encrypted_entries(reader.a) > 0
        return ArchiveListing(items: items, formatName: fmt, filterName: flt, hasEncryptedEntries: enc)
    }

    private static func appendItem(_ e: OpaquePointer, raw: Bool, url: URL, into items: inout [ArchiveItem]) {
        let p = raw ? rawName(url) : normalize(path(of: e))
        guard !p.isEmpty else { return }
        let type = Int32(archive_entry_filetype(e)) & Int32(AE_IFMT)
        let mtime = archive_entry_mtime_is_set(e) != 0 ? Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(e))) : nil
        items.append(ArchiveItem(path: p,
                                 isDirectory: type == Int32(AE_IFDIR),
                                 isSymlink: type == Int32(AE_IFLNK),
                                 size: archive_entry_size_is_set(e) != 0 ? archive_entry_size(e) : 0,
                                 modified: mtime,
                                 encrypted: archive_entry_is_encrypted(e) != 0))
    }

    // MARK: Entpacken

    /// Entpackt in `destination`. `selection` = ausgewählte Pfade (nil = alles). Ausgewählte Einträge landen
    /// mit ihrem eigenen Namen im Ziel (der übergeordnete Pfad im Archiv wird weggelassen).
    /// `skipJunk` lässt __MACOSX und ._-Dateien weg. Gibt die erzeugten obersten Objekte zurück.
    @discardableResult
    static func extract(_ url: URL, password: String?, selection: Set<String>?, to destination: URL,
                        skipJunk: Bool, control: OperationControl) throws -> [URL] {
        if SevenZip.prefers(url) {
            return try SevenZip.extract(url, password: password, selection: selection, to: destination, skipJunk: skipJunk, control: control)
        }
        do {
            return try extractLibarchive(url, password: password, selection: selection, to: destination, skipJunk: skipJunk, control: control)
        } catch ArchiveError.unsupportedEncryption where SevenZip.available {
            SevenZip.rememberFallback(url)
            return try SevenZip.extract(url, password: password, selection: selection, to: destination, skipJunk: skipJunk, control: control)
        }
    }

    private static func extractLibarchive(_ url: URL, password: String?, selection: Set<String>?, to destination: URL,
                                          skipJunk: Bool, control: OperationControl) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        // Symlinks im Zielpfad (z. B. /var → /private/var) auflösen, sonst lehnt der Symlink-Schutz ab.
        let destination: URL = {
            guard let r = realpath(destination.path, nil) else { return destination }
            defer { free(r) }
            return URL(fileURLWithPath: String(cString: r), isDirectory: true)
        }()
        let (reader, raw) = try openReader(url, password: password)
        guard let disk = archive_write_disk_new() else { throw ArchiveError.write("Kein Speicher") }
        defer { archive_write_free(disk) }
        archive_write_disk_set_options(disk, ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM
                                       | ARCHIVE_EXTRACT_SECURE_SYMLINKS | ARCHIVE_EXTRACT_SECURE_NODOTDOT)
        archive_write_disk_set_standard_lookup(disk)

        // Für den Fortschritt: komprimierte Größe des Archivs
        let total = Double(volumes(for: url).reduce(Int64(0)) {
            $0 + ((try? fm.attributesOfItem(atPath: $1.path)[.size] as? Int64) ?? 0)
        })
        var topLevel: [String] = []
        let sel = selection.map { Array($0) }
        let hasPassword = !(password ?? "").isEmpty
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 1 << 20, alignment: 16)
        defer { buffer.deallocate() }

        while let e = try reader.next() {
            if control.isCancelled { throw ArchiveError.cancelled }
            let p = raw ? rawName(url) : normalize(path(of: e))
            guard !p.isEmpty, !(skipJunk && MacJunk.isJunk(p)) else { archive_read_data_skip(reader.a); continue }

            var relative = p
            if let sel {
                guard let s = sel.first(where: { p == $0 || p.hasPrefix($0 + "/") }) else {
                    archive_read_data_skip(reader.a); continue
                }
                let parent = (s as NSString).deletingLastPathComponent
                relative = parent.isEmpty ? p : String(p.dropFirst(parent.count + 1))
            }
            let first = String(relative.split(separator: "/").first ?? "")
            if !topLevel.contains(first) { topLevel.append(first) }

            let target = destination.appendingPathComponent(relative).path
            guard let copy = archive_entry_clone(e) else { continue }
            defer { archive_entry_free(copy) }
            archive_entry_set_pathname_utf8(copy, target)
            if let h = archive_entry_hardlink(e) {
                let hp = normalize(String(cString: h))
                archive_entry_set_hardlink(copy, destination.appendingPathComponent(hp).path)
            }
            var r = archive_write_header(disk, copy)
            if r < ARCHIVE_WARN { throw ArchiveError.write(Reader.error(disk)) }
            r = ARCHIVE_OK
            while true {
                let n = archive_read_data(reader.a, buffer, 1 << 20)
                if n == 0 { break }
                if n < 0 { throw mapError(reader.errorText, hasPassword: hasPassword) }
                if archive_write_data(disk, buffer, n) < 0 { throw ArchiveError.write(Reader.error(disk)) }
                if control.isCancelled { throw ArchiveError.cancelled }
                control.progress(total > 0 ? Double(archive_filter_bytes(reader.a, -1)) / total : 0, relative)
            }
            archive_write_finish_entry(disk)
            control.progress(total > 0 ? Double(archive_filter_bytes(reader.a, -1)) / total : 0, relative)
        }
        control.progress(1, "", force: true)
        return topLevel.map { destination.appendingPathComponent($0) }
    }

    // MARK: Testen

    struct TestResult: Sendable { var files: Int; var errors: [String] }

    static func test(_ url: URL, password: String?, control: OperationControl) throws -> TestResult {
        if SevenZip.prefers(url) { return try SevenZip.test(url, password: password, control: control) }
        return try testLibarchive(url, password: password, control: control)
    }

    private static func testLibarchive(_ url: URL, password: String?, control: OperationControl) throws -> TestResult {
        let (reader, raw) = try openReader(url, password: password)
        let total = Double((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0)
        var result = TestResult(files: 0, errors: [])
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 1 << 20, alignment: 16)
        defer { buffer.deallocate() }
        let hasPassword = !(password ?? "").isEmpty
        while true {
            let e: OpaquePointer?
            do { e = try reader.next() } catch {
                result.errors.append(error.localizedDescription); break
            }
            guard let e else { break }
            if control.isCancelled { throw ArchiveError.cancelled }
            let p = raw ? rawName(url) : normalize(path(of: e))
            result.files += 1
            while true {
                let n = archive_read_data(reader.a, buffer, 1 << 20)
                if n == 0 { break }
                if n < 0 {
                    let err = mapError(reader.errorText, hasPassword: hasPassword)
                    if case .needsPassword = err { throw err }
                    if case .wrongPassword = err { throw err }
                    result.errors.append("\(p): \(reader.errorText)"); break
                }
                control.progress(total > 0 ? Double(archive_filter_bytes(reader.a, -1)) / total : 0, p)
            }
        }
        control.progress(1, "", force: true)
        return result
    }

    // MARK: Schreiben (gemeinsam für Neu und Ändern)

    private final class Writer {
        let a: OpaquePointer
        init(to url: URL, options o: CompressOptions) throws {
            guard let a = archive_write_new() else { throw ArchiveError.write("Kein Speicher") }
            self.a = a
            let lvl = o.level.rawValue
            var opts: [String] = []
            switch o.format {
            case .zip:
                archive_write_set_format_zip(a)
                opts.append(o.level == .store ? "zip:compression=store" : "zip:compression-level=\(lvl)")
                if !o.password.isEmpty { opts.append("zip:encryption=\(o.encryption.rawValue)") }
            case .sevenZip:
                archive_write_set_format_7zip(a)
                opts.append(o.level == .store ? "7zip:compression=store" : "7zip:compression-level=\(lvl)")
            case .tar:
                archive_write_set_format_pax_restricted(a)
            case .tgz:
                archive_write_set_format_pax_restricted(a); archive_write_add_filter_gzip(a)
                opts.append("gzip:compression-level=\(lvl)")
            case .tbz:
                archive_write_set_format_pax_restricted(a); archive_write_add_filter_bzip2(a)
                opts.append("bzip2:compression-level=\(max(lvl, 1))")
            case .txz:
                archive_write_set_format_pax_restricted(a); archive_write_add_filter_xz(a)
                opts.append("xz:compression-level=\(lvl)")
            }
            for opt in opts { archive_write_set_options(a, opt) }
            if o.format == .zip, !o.password.isEmpty {
                if archive_write_set_passphrase(a, o.password) != ARCHIVE_OK {
                    archive_write_free(a); throw ArchiveError.write("Passwort konnte nicht gesetzt werden")
                }
            }
            if archive_write_open_filename(a, url.path) != ARCHIVE_OK {
                let msg = Reader.error(a); archive_write_free(a); throw ArchiveError.write(msg)
            }
        }
        func close() throws {
            if archive_write_close(a) != ARCHIVE_OK { throw ArchiveError.write(Reader.error(a)) }
        }
        deinit { archive_write_free(a) }
        var errorText: String { Reader.error(a) }
    }

    /// Eine Datei vom Mac, die ins Archiv soll.
    struct Source: Sendable { var file: URL; var archivePath: String }

    /// Sammelt Dateien und Ordner (rekursiv). `base` = Ordner im Archiv, in den sie kommen ("" = oberste Ebene).
    static func collect(_ urls: [URL], into base: String, excludeMac: Bool) -> [Source] {
        var out: [Source] = []
        let fm = FileManager.default
        for url in urls {
            let top = base.isEmpty ? url.lastPathComponent : base + "/" + url.lastPathComponent
            if excludeMac && MacJunk.isJunk(top) { continue }
            out.append(Source(file: url, archivePath: top))
            var isDir: ObjCBool = false
            let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
            guard !isLink, fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else { continue }
            let rootLen = url.standardizedFileURL.path.count
            for case let child as URL in en {
                let rel = String(child.standardizedFileURL.path.dropFirst(rootLen + 1))
                let ap = top + "/" + rel
                if excludeMac && MacJunk.isJunk(ap) {
                    if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { en.skipDescendants() }
                    continue
                }
                out.append(Source(file: child, archivePath: ap))
            }
        }
        return out
    }

    private static func writeSource(_ s: Source, to w: Writer, buffer: UnsafeMutableRawPointer,
                                    done: inout Int64, total: Int64, control: OperationControl) throws {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: s.file.path) else { return }
        let type = attrs[.type] as? FileAttributeType
        guard let e = archive_entry_new() else { return }
        defer { archive_entry_free(e) }
        let perm = (attrs[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644
        archive_entry_set_perm(e, mode_t(perm))
        if let d = attrs[.modificationDate] as? Date { archive_entry_set_mtime(e, time_t(d.timeIntervalSince1970), 0) }
        if type == .typeDirectory {
            archive_entry_set_pathname_utf8(e, s.archivePath + "/")
            archive_entry_set_filetype(e, UInt32(AE_IFDIR))
            archive_entry_set_size(e, 0)
            if archive_write_header(w.a, e) < ARCHIVE_WARN { throw ArchiveError.write(w.errorText) }
        } else if type == .typeSymbolicLink {
            archive_entry_set_pathname_utf8(e, s.archivePath)
            archive_entry_set_filetype(e, UInt32(AE_IFLNK))
            archive_entry_set_size(e, 0)
            let dest = (try? fm.destinationOfSymbolicLink(atPath: s.file.path)) ?? ""
            archive_entry_set_symlink_utf8(e, dest)
            if archive_write_header(w.a, e) < ARCHIVE_WARN { throw ArchiveError.write(w.errorText) }
        } else if type == .typeRegular {
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            archive_entry_set_pathname_utf8(e, s.archivePath)
            archive_entry_set_filetype(e, UInt32(AE_IFREG))
            archive_entry_set_size(e, size)
            if archive_write_header(w.a, e) < ARCHIVE_WARN { throw ArchiveError.write(w.errorText) }
            guard let fh = FileHandle(forReadingAtPath: s.file.path) else { throw ArchiveError.read(s.file.path) }
            defer { try? fh.close() }
            while true {
                if control.isCancelled { throw ArchiveError.cancelled }
                let data = fh.readData(ofLength: 1 << 20)
                if data.isEmpty { break }
                let n = data.withUnsafeBytes { archive_write_data(w.a, $0.baseAddress, data.count) }
                if n < 0 { throw ArchiveError.write(w.errorText) }
                done += Int64(data.count)
                control.progress(total > 0 ? Double(done) / Double(total) : 0, s.archivePath)
            }
        }
        archive_write_finish_entry(w.a)
    }

    private static func totalSize(_ sources: [Source]) -> Int64 {
        sources.reduce(0) { sum, s in
            sum + ((try? s.file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0)
        }
    }

    // MARK: Neues Archiv

    /// Erstellt ein neues Archiv. Gibt die erzeugten Dateien zurück (mehrere bei geteilten Archiven).
    static func create(at dest: URL, from urls: [URL], options: CompressOptions, control: OperationControl) throws -> [URL] {
        if options.format == .sevenZip && SevenZip.available {
            return try SevenZip.create(at: dest, from: urls, options: options, control: control)
        }
        let sources = collect(urls, into: "", excludeMac: options.excludeMacFiles)
        let total = totalSize(sources)
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(".maczip-\(UUID().uuidString).\(options.format.fileExtension)")
        do {
            let w = try Writer(to: tmp, options: options)
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
            defer { buffer.deallocate() }
            var done: Int64 = 0
            for s in sources { try writeSource(s, to: w, buffer: buffer, done: &done, total: total, control: control) }
            try w.close()
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
        if options.splitBytes > 0 {
            let parts = try split(tmp, into: dest, size: options.splitBytes)
            try? FileManager.default.removeItem(at: tmp)
            control.progress(1, "", force: true)
            return parts
        }
        try FileManager.default.moveItem(at: tmp, to: dest)
        control.progress(1, "", force: true)
        return [dest]
    }

    /// Teilt eine Datei in name.ext.001, .002 … (wie 7-Zip; lässt sich mit MacZip, 7-Zip und BetterZip öffnen).
    private static func split(_ file: URL, into dest: URL, size: Int64) throws -> [URL] {
        guard let fh = FileHandle(forReadingAtPath: file.path) else { throw ArchiveError.read(file.path) }
        defer { try? fh.close() }
        var parts: [URL] = []
        var i = 1
        while true {
            let part = dest.appendingPathExtension(String(format: "%03d", i))
            FileManager.default.createFile(atPath: part.path, contents: nil)
            guard let out = FileHandle(forWritingAtPath: part.path) else { throw ArchiveError.write(part.path) }
            var written: Int64 = 0
            while written < size {
                let chunk = fh.readData(ofLength: Int(min(Int64(1 << 20), size - written)))
                if chunk.isEmpty { break }
                out.write(chunk); written += Int64(chunk.count)
            }
            try out.close()
            if written == 0 { try? FileManager.default.removeItem(at: part); break }
            parts.append(part); i += 1
            if written < size { break }
        }
        return parts
    }

    // MARK: Ändern (Löschen, Umbenennen, Hinzufügen, Neuer Ordner)

    struct Changes: Sendable {
        var remove: Set<String> = []
        var rename: [String: String] = [:]     // alter Pfad → neuer Pfad
        var add: [URL] = []
        var addInto: String = ""               // Zielordner im Archiv für `add`
        var replace: [String: URL] = [:]       // Archivpfad → neue Datei (für „Bearbeiten“)
        var newFolders: [String] = []
    }

    /// Schreibt das Archiv mit den Änderungen neu (in eine Hilfsdatei, dann wird das Original ersetzt).
    static func modify(_ url: URL, password: String?, changes: Changes, excludeMac: Bool, control: OperationControl) throws {
        guard let format = forExistingFormat(url) else { throw ArchiveError.notEditable }
        if format == .sevenZip && SevenZip.available {
            return try SevenZip.modify(url, password: password, changes: changes, excludeMac: excludeMac, control: control)
        }
        let fm = FileManager.default
        var opts = CompressOptions()
        opts.format = format
        opts.level = .normal
        opts.password = password ?? ""
        opts.encryption = .aes256

        var added = collect(changes.add, into: changes.addInto, excludeMac: excludeMac)
        for (path, file) in changes.replace { added.append(Source(file: file, archivePath: path)) }
        let addedPaths = Set(added.map(\.archivePath))
        let total = totalSize(added) + ((try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0)

        let tmp = url.deletingLastPathComponent().appendingPathComponent(".maczip-\(UUID().uuidString).\(format.fileExtension)")
        do {
            let (reader, _) = try openReader(url, password: password)
            let w = try Writer(to: tmp, options: opts)
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: 1 << 20, alignment: 16)
            defer { buffer.deallocate() }
            var done: Int64 = 0
            let hasPassword = !(password ?? "").isEmpty
            let removals = Array(changes.remove)
            let renames = changes.rename.sorted { $0.key.count > $1.key.count }

            while let e = try reader.next() {
                if control.isCancelled { throw ArchiveError.cancelled }
                let p = normalize(path(of: e))
                if p.isEmpty || removals.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) {
                    archive_read_data_skip(reader.a); continue
                }
                var newPath = p
                if let (old, new) = renames.first(where: { p == $0.key || p.hasPrefix($0.key + "/") }) {
                    newPath = new + p.dropFirst(old.count)
                }
                if addedPaths.contains(newPath) { archive_read_data_skip(reader.a); continue }
                guard let copy = archive_entry_clone(e) else { continue }
                defer { archive_entry_free(copy) }
                let isDir = (Int32(archive_entry_filetype(e)) & Int32(AE_IFMT)) == Int32(AE_IFDIR)
                archive_entry_set_pathname_utf8(copy, isDir ? newPath + "/" : newPath)
                if archive_write_header(w.a, copy) < ARCHIVE_WARN { throw ArchiveError.write(w.errorText) }
                while true {
                    let n = archive_read_data(reader.a, buffer, 1 << 20)
                    if n == 0 { break }
                    if n < 0 { throw mapError(reader.errorText, hasPassword: hasPassword) }
                    if archive_write_data(w.a, buffer, n) < 0 { throw ArchiveError.write(w.errorText) }
                    control.progress(total > 0 ? Double(done + archive_filter_bytes(reader.a, -1)) / Double(total) : 0, newPath)
                }
                archive_write_finish_entry(w.a)
            }
            done = archive_filter_bytes(reader.a, -1)
            for folder in changes.newFolders {
                guard let e = archive_entry_new() else { continue }
                archive_entry_set_pathname_utf8(e, folder + "/")
                archive_entry_set_filetype(e, UInt32(AE_IFDIR))
                archive_entry_set_perm(e, 0o755)
                archive_entry_set_mtime(e, time_t(Date().timeIntervalSince1970), 0)
                archive_write_header(w.a, e)
                archive_write_finish_entry(w.a)
                archive_entry_free(e)
            }
            for s in added { try writeSource(s, to: w, buffer: buffer, done: &done, total: total, control: control) }
            try w.close()
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        _ = try fm.replaceItemAt(url, withItemAt: tmp)
        control.progress(1, "", force: true)
    }

    static func forExistingFormat(_ url: URL) -> CompressFormat? {
        guard volumes(for: url).count == 1, url.pathExtension.count != 3 || Int(url.pathExtension) == nil else { return nil }
        return CompressFormat.forExisting(url)
    }
}
