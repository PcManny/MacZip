import Foundation

/// Anbindung an das offizielle 7-Zip (`7zz`, liegt in MacZip.app/Contents/Helpers).
/// Wird genutzt für 7z und RAR (auch verschlüsselt), für Formate, die libarchive nicht kann (DMG, WIM …),
/// und zum Erstellen/Bearbeiten von 7z-Archiven (auch mit Passwort).
enum SevenZip {

    static let binary: URL? = {
        let fm = FileManager.default
        var candidates = [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/7zz")]
        // Beim Entwickeln (swift run) liegt die Datei im Projektordner
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        var dir = exe.deletingLastPathComponent()
        for _ in 0..<6 {
            candidates.append(dir.appendingPathComponent("Resources/Helpers/7zz"))
            dir = dir.deletingLastPathComponent()
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/7zz"))
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }()

    static var available: Bool { binary != nil }

    // MARK: Welche Archive gehen an 7-Zip?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var fallbackURLs: Set<String> = []

    /// 7z und RAR immer über 7-Zip (auch verschlüsselt, RAR5, mehrteilige RAR).
    static func prefers(_ url: URL) -> Bool {
        guard available else { return false }
        var name = url.lastPathComponent.lowercased()
        if let ext = name.split(separator: ".").last, ext.count == 3, Int(ext) != nil {
            name = (name as NSString).deletingPathExtension
        }
        if name.hasSuffix(".7z") || name.hasSuffix(".rar") || name.hasSuffix(".cbr") { return true }
        if let ext = name.split(separator: ".").last, ext.count == 3, ext.hasPrefix("r"), Int(ext.dropFirst()) != nil { return true } // .r00
        lock.lock(); defer { lock.unlock() }
        return fallbackURLs.contains(url.standardizedFileURL.path)
    }

    static func rememberFallback(_ url: URL) {
        lock.lock(); fallbackURLs.insert(url.standardizedFileURL.path); lock.unlock()
    }

    // MARK: Ausführen

    struct Output { var text: String; var status: Int32 }

    @discardableResult
    static func run(_ args: [String], cwd: URL? = nil, control: OperationControl? = nil,
                    hasPassword: Bool, allowWarnings: Bool = true) throws -> Output {
        guard let bin = binary else { throw ArchiveError.read("7-Zip fehlt") }
        let p = Process()
        p.executableURL = bin
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        p.standardInput = FileHandle.nullDevice   // nie auf eine Passwort-Eingabe warten
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"; env["LANG"] = "en_US.UTF-8"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let collected = LockedData()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            collected.append(d)
            if let control, let s = String(data: d, encoding: .utf8) {
                // Fortschritt: 7-Zip schreibt „ 42% 12 - Datei“ (mit Rückschritt-Zeichen dazwischen)
                let parts = s.replacingOccurrences(of: "\u{8}", with: "\n").components(separatedBy: "\n")
                for line in parts.reversed() {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    if let r = t.range(of: #"^(\d{1,3})%"#, options: .regularExpression),
                       let n = Double(t[r].dropLast()) {
                        let rest = t[r.upperBound...].trimmingCharacters(in: .whitespaces)
                        let name = rest.components(separatedBy: " - ").last ?? rest
                        control.progress(n / 100, name.components(separatedBy: " + ").last ?? name)
                        break
                    }
                }
            }
        }
        try p.run()
        while p.isRunning {
            if control?.isCancelled == true { p.terminate(); p.waitUntilExit(); pipe.fileHandleForReading.readabilityHandler = nil; throw ArchiveError.cancelled }
            Thread.sleep(forTimeInterval: 0.05)
        }
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        collected.append(pipe.fileHandleForReading.readDataToEndOfFile())
        let text = String(decoding: collected.data, as: UTF8.self)
        let status = p.terminationStatus
        if text.contains("Enter password") || (text.contains("Wrong password") && !hasPassword) { throw ArchiveError.needsPassword }
        if text.contains("Wrong password") { throw ArchiveError.wrongPassword }
        if status == 255 { throw ArchiveError.cancelled }
        if status >= 2 || (status == 1 && !allowWarnings) {
            let errLines = text.components(separatedBy: "\n").filter { $0.contains("ERROR") || $0.contains("Error") || $0.contains("Can not") || $0.contains("Cannot") }
            throw ArchiveError.read(errLines.prefix(4).joined(separator: " ").replacingOccurrences(of: "ERROR: ", with: "").trimmingCharacters(in: .whitespaces).nonEmpty ?? "7-Zip meldet Fehler \(status)")
        }
        return Output(text: text, status: status)
    }

    private static func pw(_ password: String?) -> [String] {
        guard let p = password, !p.isEmpty else { return [] }
        return ["-p" + p]
    }

    // MARK: Auflisten

    static func list(_ url: URL, password: String?) throws -> ArchiveListing {
        let out = try run(["l", "-slt", "-ba", "-sccUTF-8"] + pw(password) + ["--", url.path], hasPassword: !(password ?? "").isEmpty)
        var items: [ArchiveItem] = []
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var format = ""
        for block in out.text.components(separatedBy: "\n\n") {
            var f: [String: String] = [:]
            for line in block.components(separatedBy: "\n") {
                guard let r = line.range(of: " = ") else { continue }
                f[String(line[..<r.lowerBound])] = String(line[r.upperBound...])
            }
            if let t = f["Type"], format.isEmpty { format = t }
            guard let rawPath = f["Path"], f["Size"] != nil || f["Folder"] != nil || f["Attributes"] != nil else { continue }
            let path = ArchiveEngine.normalize(rawPath)
            guard !path.isEmpty else { continue }
            let attrs = f["Attributes"] ?? ""
            let isDir = f["Folder"] == "+" || attrs.hasPrefix("D")
            let isLink = attrs.contains(" l")
            let date = f["Modified"].flatMap { df.date(from: String($0.prefix(19))) }
            items.append(ArchiveItem(path: path, isDirectory: isDir, isSymlink: isLink,
                                     size: Int64(f["Size"] ?? "") ?? 0, modified: date,
                                     encrypted: f["Encrypted"] == "+"))
        }
        if format.isEmpty { format = url.pathExtension.uppercased() }
        return ArchiveListing(items: items, formatName: format, filterName: "", hasEncryptedEntries: items.contains { $0.encrypted }
                              || (!(password ?? "").isEmpty))
    }

    // MARK: Entpacken

    static func extract(_ url: URL, password: String?, selection: Set<String>?, to destination: URL,
                        skipJunk: Bool, control: OperationControl) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let tmp = destination.appendingPathComponent(".maczip-7z-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        var args = ["x", "-y", "-bso0", "-bse1", "-bsp1", "-sccUTF-8", "-o" + tmp.path] + pw(password)
        if skipJunk { args += ["-xr!.DS_Store", "-xr!._*", "-xr!__MACOSX"] }
        args += ["--", url.path]
        if let selection { args += selection.sorted() }
        try run(args, control: control, hasPassword: !(password ?? "").isEmpty)

        var results: [URL] = []
        if let selection {
            for s in selection.sorted() {
                let src = tmp.appendingPathComponent(s)
                guard fm.fileExists(atPath: src.path) || (try? fm.destinationOfSymbolicLink(atPath: src.path)) != nil else { continue }
                let dst = destination.appendingPathComponent((s as NSString).lastPathComponent)
                try fm.moveItem(at: src, to: dst)
                results.append(dst)
            }
        } else {
            for item in (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? [] {
                let dst = destination.appendingPathComponent(item.lastPathComponent)
                try fm.moveItem(at: item, to: dst)
                results.append(dst)
            }
        }
        control.progress(1, "", force: true)
        return results
    }

    // MARK: Testen

    static func test(_ url: URL, password: String?, control: OperationControl) throws -> ArchiveEngine.TestResult {
        let hasPw = !(password ?? "").isEmpty
        let count = (try? list(url, password: password).items.filter { !$0.isDirectory }.count) ?? 0
        do {
            try run(["t", "-bso1", "-bse1", "-bsp1", "-sccUTF-8"] + pw(password) + ["--", url.path], control: control, hasPassword: hasPw, allowWarnings: false)
            return ArchiveEngine.TestResult(files: count, errors: [])
        } catch ArchiveError.read(let msg) {
            return ArchiveEngine.TestResult(files: count, errors: [msg])
        }
    }

    // MARK: Erstellen (7z)

    static func level(_ l: CompressionLevel) -> String {
        switch l { case .store: return "-mx=0"; case .fast: return "-mx=1"; case .normal: return "-mx=5"; case .best: return "-mx=9" }
    }

    static func create(at dest: URL, from urls: [URL], options o: CompressOptions, control: OperationControl) throws -> [URL] {
        var args = ["a", "-t7z", level(o.level), "-mmt=on", "-bso0", "-bse1", "-bsp1", "-sccUTF-8"]
        if !o.password.isEmpty { args += ["-p" + o.password, "-mhe=on"] }
        if o.excludeMacFiles { args += ["-xr!.DS_Store", "-xr!._*", "-xr!__MACOSX"] }
        if o.splitBytes > 0 { args.append("-v\(o.splitBytes)b") }
        args += ["--", dest.path] + urls.map(\.path)
        do {
            try run(args, control: control, hasPassword: true)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            for v in ArchiveEngine.volumes(for: dest.appendingPathExtension("001")) { try? FileManager.default.removeItem(at: v) }
            throw error
        }
        control.progress(1, "", force: true)
        if o.splitBytes > 0 { return ArchiveEngine.volumes(for: dest.appendingPathExtension("001")) }
        return [dest]
    }

    // MARK: Bearbeiten (7z) – Verschlüsselung und Kompression bleiben erhalten

    static func modify(_ url: URL, password: String?, changes c: ArchiveEngine.Changes, excludeMac: Bool, control: OperationControl) throws {
        let hasPw = !(password ?? "").isEmpty
        let p = pw(password)
        if !c.remove.isEmpty {
            try run(["d", "-bso0", "-bse1", "-sccUTF-8"] + p + ["--", url.path] + c.remove.sorted(), hasPassword: hasPw)
        }
        for (old, new) in c.rename {
            try run(["rn", "-bso0", "-bse1", "-sccUTF-8"] + p + ["--", url.path, old, new], hasPassword: hasPw)
        }
        guard !c.add.isEmpty || !c.replace.isEmpty || !c.newFolders.isEmpty else { return }
        // Neue Dateien in einem Zwischenordner so anordnen, wie sie im Archiv liegen sollen.
        let fm = FileManager.default
        let stage = TempDirs.fresh("7z-Hinzufuegen")
        defer { try? fm.removeItem(at: stage) }
        func place(_ file: URL, at archivePath: String) throws {
            let target = stage.appendingPathComponent(archivePath)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: target)
            try fm.copyItem(at: file, to: target)   // auf APFS ein schneller Klon
        }
        for f in c.add {
            let ap = c.addInto.isEmpty ? f.lastPathComponent : c.addInto + "/" + f.lastPathComponent
            try place(f, at: ap)
        }
        for (ap, f) in c.replace { try place(f, at: ap) }
        for folder in c.newFolders {
            try fm.createDirectory(at: stage.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let tops = ((try? fm.contentsOfDirectory(atPath: stage.path)) ?? []).sorted()
        var args = ["a", "-bso0", "-bse1", "-bsp1", "-sccUTF-8", "-mmt=on"] + p
        if hasPw { args.append("-mhe=on") }
        if excludeMac { args += ["-xr!.DS_Store", "-xr!._*", "-xr!__MACOSX"] }
        args += ["--", url.path] + tops
        try run(args, cwd: stage, control: control, hasPassword: hasPw)
        control.progress(1, "", force: true)
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var _data = Data()
    func append(_ d: Data) { lock.lock(); _data.append(d); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return _data }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
