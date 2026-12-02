import Foundation

/// `MacZip --selftest`: prüft die Archiv-Engine ohne Fenster (legt nur Dateien in einem Zwischenordner an).
enum SelfTest {
    static func run() -> Never {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MacZip-Selbsttest-\(UUID().uuidString)")
        var failures = 0
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "  ✓ \(what)" : "  ✗ \(what)")
            if !ok { failures += 1 }
        }
        do {
            let src = dir.appendingPathComponent("Quelle")
            try fm.createDirectory(at: src.appendingPathComponent("Ordner/Unterordner"), withIntermediateDirectories: true)
            try "Hallo Welt – äöü ß".write(to: src.appendingPathComponent("Grüße.txt"), atomically: true, encoding: .utf8)
            try Data(repeating: 65, count: 300_000).write(to: src.appendingPathComponent("Ordner/groß.bin"))
            try "x".write(to: src.appendingPathComponent("Ordner/Unterordner/klein.txt"), atomically: true, encoding: .utf8)
            try "junk".write(to: src.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
            let inputs = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)

            for format in CompressFormat.allCases {
                print("Format \(format.shortTitle):")
                var o = CompressOptions(); o.format = format; o.level = .best
                let a = dir.appendingPathComponent("test.\(format.fileExtension)")
                let made = try ArchiveEngine.create(at: a, from: inputs, options: o, control: OperationControl())
                check(made == [a], "erstellt")
                let l = try ArchiveEngine.list(a, password: nil)
                let paths = Set(l.items.map(\.path))
                check(paths.contains("Grüße.txt") && paths.contains("Ordner/groß.bin") && paths.contains("Ordner/Unterordner/klein.txt"), "Inhalt mit Umlauten")
                check(!paths.contains(".DS_Store"), ".DS_Store weggelassen")
                let out = dir.appendingPathComponent("out-\(format.rawValue)")
                try ArchiveEngine.extract(a, password: nil, selection: nil, to: out, skipJunk: true, control: OperationControl())
                let text = try? String(contentsOf: out.appendingPathComponent("Grüße.txt"), encoding: .utf8)
                check(text == "Hallo Welt – äöü ß", "entpackt, Text stimmt")
                let sel = dir.appendingPathComponent("sel-\(format.rawValue)")
                try ArchiveEngine.extract(a, password: nil, selection: ["Ordner/Unterordner"], to: sel, skipJunk: true, control: OperationControl())
                check(fm.fileExists(atPath: sel.appendingPathComponent("Unterordner/klein.txt").path), "Auswahl entpackt")
                var c = ArchiveEngine.Changes()
                c.remove = ["Ordner/groß.bin"]; c.rename = ["Grüße.txt": "Hallo.txt"]; c.newFolders = ["Neu"]
                c.add = [src.appendingPathComponent("Grüße.txt")]; c.addInto = "Ordner"
                try ArchiveEngine.modify(a, password: nil, changes: c, excludeMac: true, control: OperationControl())
                let p2 = Set(try ArchiveEngine.list(a, password: nil).items.map(\.path))
                check(!p2.contains("Ordner/groß.bin") && p2.contains("Hallo.txt") && p2.contains("Neu")
                      && p2.contains("Ordner/Grüße.txt"), "löschen/umbenennen/hinzufügen/neuer Ordner")
                let t = try ArchiveEngine.test(a, password: nil, control: OperationControl())
                check(t.errors.isEmpty, "Test ohne Fehler (\(t.files) Einträge)")
            }

            print("Passwort (ZIP AES-256 und ZipCrypto):")
            for enc in ZipEncryption.allCases {
                var o = CompressOptions(); o.password = "geheim"; o.encryption = enc
                let a = dir.appendingPathComponent("pw-\(enc.rawValue).zip")
                _ = try ArchiveEngine.create(at: a, from: inputs, options: o, control: OperationControl())
                let l = try ArchiveEngine.list(a, password: nil)
                check(l.hasEncryptedEntries, "\(enc.rawValue): als verschlüsselt erkannt")
                do {
                    try ArchiveEngine.extract(a, password: nil, selection: nil, to: dir.appendingPathComponent("x1"), skipJunk: true, control: OperationControl())
                    check(false, "ohne Passwort abgelehnt")
                } catch ArchiveError.needsPassword { check(true, "ohne Passwort → fragt nach Passwort") }
                do {
                    try ArchiveEngine.extract(a, password: "falsch", selection: nil, to: dir.appendingPathComponent("x2"), skipJunk: true, control: OperationControl())
                    check(false, "falsches Passwort abgelehnt")
                } catch ArchiveError.wrongPassword { check(true, "falsches Passwort erkannt") }
                let out = dir.appendingPathComponent("pwout-\(enc.rawValue)")
                try ArchiveEngine.extract(a, password: "geheim", selection: nil, to: out, skipJunk: true, control: OperationControl())
                check((try? String(contentsOf: out.appendingPathComponent("Grüße.txt"), encoding: .utf8)) == "Hallo Welt – äöü ß", "mit Passwort entpackt")
                var c = ArchiveEngine.Changes(); c.remove = ["Grüße.txt"]
                try ArchiveEngine.modify(a, password: "geheim", changes: c, excludeMac: true, control: OperationControl())
                check(try ArchiveEngine.list(a, password: nil).hasEncryptedEntries, "bleibt nach Änderung verschlüsselt")
            }

            print("7-Zip (\(SevenZip.available ? "eingebaut" : "FEHLT")):")
            if SevenZip.available {
                var o7 = CompressOptions(); o7.format = .sevenZip; o7.password = "geheim"
                let a7 = dir.appendingPathComponent("pw.7z")
                _ = try ArchiveEngine.create(at: a7, from: inputs, options: o7, control: OperationControl())
                do { _ = try ArchiveEngine.list(a7, password: nil); check(false, "7z: Namen verborgen") }
                catch ArchiveError.needsPassword { check(true, "7z mit Passwort: fragt nach Passwort") }
                do { _ = try ArchiveEngine.list(a7, password: "falsch"); check(false, "7z: falsches Passwort") }
                catch ArchiveError.wrongPassword { check(true, "7z: falsches Passwort erkannt") }
                let l7 = try ArchiveEngine.list(a7, password: "geheim")
                check(l7.items.contains { $0.path == "Ordner/Unterordner/klein.txt" } && l7.hasEncryptedEntries, "7z: Inhalt mit Passwort gelistet")
                let o7out = dir.appendingPathComponent("7zout")
                try ArchiveEngine.extract(a7, password: "geheim", selection: ["Ordner/Unterordner"], to: o7out, skipJunk: true, control: OperationControl())
                check(fm.fileExists(atPath: o7out.appendingPathComponent("Unterordner/klein.txt").path), "7z: Auswahl entpackt")
                var c7 = ArchiveEngine.Changes()
                c7.remove = ["Ordner/groß.bin"]; c7.rename = ["Grüße.txt": "Hallo.txt"]; c7.newFolders = ["Neu"]
                c7.add = [src.appendingPathComponent("Grüße.txt")]; c7.addInto = "Ordner"
                try ArchiveEngine.modify(a7, password: "geheim", changes: c7, excludeMac: true, control: OperationControl())
                let p7 = Set(try ArchiveEngine.list(a7, password: "geheim").items.map(\.path))
                check(!p7.contains("Ordner/groß.bin") && p7.contains("Hallo.txt") && p7.contains("Neu") && p7.contains("Ordner/Grüße.txt"),
                      "7z: löschen/umbenennen/hinzufügen/neuer Ordner (verschlüsselt)")
                do { _ = try ArchiveEngine.list(a7, password: nil); check(false, "7z bleibt verschlüsselt") }
                catch ArchiveError.needsPassword { check(true, "7z bleibt nach Änderung verschlüsselt") }
                let t7 = try ArchiveEngine.test(a7, password: "geheim", control: OperationControl())
                check(t7.errors.isEmpty, "7z: Test ohne Fehler")
            }

            print("Geteiltes Archiv:")
            var o = CompressOptions(); o.level = .store; o.splitBytes = 100_000
            let parts = try ArchiveEngine.create(at: dir.appendingPathComponent("geteilt.zip"), from: inputs, options: o, control: OperationControl())
            check(parts.count == 4, "\(parts.count) Teile")
            let l = try ArchiveEngine.list(parts[1], password: nil)
            check(l.items.contains { $0.path == "Ordner/groß.bin" }, "über Teil 2 geöffnet")

            print("Einzeldatei .gz:")
            let gz = dir.appendingPathComponent("notiz.txt.gz")
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "echo Notiz | gzip > '\(gz.path)'"]; try p.run(); p.waitUntilExit()
            let gl = try ArchiveEngine.list(gz, password: nil)
            check(gl.items.first?.path == "notiz.txt", "als notiz.txt erkannt")
        } catch {
            print("  ✗ Ausnahme: \(error.localizedDescription)")
            failures += 1
        }
        try? fm.removeItem(at: dir)
        print(failures == 0 ? "Selbsttest: alles bestanden ✓" : "Selbsttest: \(failures) Fehler ✗")
        exit(failures == 0 ? 0 : 1)
    }
}
