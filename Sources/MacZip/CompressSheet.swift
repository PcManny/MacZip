import SwiftUI
import AppKit

/// „Neues Archiv“ bzw. „Sichern unter“ (wenn `convert` gesetzt ist).
struct CompressSheet: View {
    let files: [URL]
    let convert: ArchiveDocument?
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var prefs: Prefs
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var folder: URL
    @State private var options = CompressOptions()
    @State private var usePassword = false
    @State private var password2 = ""
    @State private var splitChoice: Int64 = 0
    @State private var customSplitMB = 100
    @State private var openAfter = false
    @State private var sourceSize: Int64 = 0
    @State private var presetName: String?

    private static let splitChoices: [(String, Int64)] = [
        ("Nicht teilen", 0), ("10 MB (E-Mail)", 10_000_000), ("25 MB (E-Mail)", 25_000_000), ("100 MB", 100_000_000),
        ("700 MB (CD)", 700_000_000), ("2 GB", 2_000_000_000), ("4,7 GB (DVD)", 4_700_000_000), ("Eigene Größe …", -1),
    ]

    init(files: [URL], preset: CompressPreset?, convert: ArchiveDocument?) {
        self.files = files
        self.convert = convert
        let first = convert?.url ?? files.first ?? FileManager.default.homeDirectoryForCurrentUser
        _folder = State(initialValue: first.deletingLastPathComponent())
        let base: String
        if let c = convert { base = ArchiveDocument.baseName(of: c.url) }
        else if files.count == 1 { base = (first.lastPathComponent as NSString).deletingPathExtension.isEmpty ? first.lastPathComponent : first.lastPathComponent }
        else { base = "Archiv" }
        _name = State(initialValue: base)
        var o = CompressOptions()
        o.format = MainActor.assumeIsolated { Prefs.shared.defaultFormat }
        o.level = MainActor.assumeIsolated { Prefs.shared.defaultLevel }
        o.excludeMacFiles = MainActor.assumeIsolated { Prefs.shared.excludeMacFiles }
        if let p = preset { o.format = p.format; o.level = p.level }
        _options = State(initialValue: o)
        _usePassword = State(initialValue: preset?.askPassword ?? false)
        _presetName = State(initialValue: preset?.name)
    }

    private var fileName: String { name.trimmingCharacters(in: .whitespaces) + "." + options.format.fileExtension }
    private var passwordOK: Bool { !usePassword || (!options.password.isEmpty && options.password == password2) }
    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && passwordOK }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                Section {
                    presets
                }
                Section("Archiv") {
                    LabeledContent("Name") {
                        HStack(spacing: 4) {
                            TextField("Name", text: $name).labelsHidden()
                            Text(".\(options.format.fileExtension)").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Speichern in") {
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable().frame(width: 16, height: 16)
                            Text(FileManager.default.displayName(atPath: folder.path)).lineLimit(1)
                            Spacer()
                            Menu("Ändern") {
                                Button("Schreibtisch") { folder = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0] }
                                Button("Downloads") { folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
                                Button("Dokumente") { folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
                                Divider()
                                Button("Anderer Ordner …") { chooseFolder() }
                            }
                            .fixedSize()
                        }
                    }
                }
                Section("Format und Kompression") {
                    Picker("Format", selection: $options.format) {
                        ForEach(CompressFormat.allCases) { f in Text(f.title).tag(f) }
                    }
                    Picker("Kompression", selection: $options.level) {
                        ForEach(CompressionLevel.allCases) { l in Text(l.title).tag(l) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Mac-Hilfsdateien weglassen (.DS_Store, __MACOSX …)", isOn: $options.excludeMacFiles)
                }
                Section("Schutz") {
                    Toggle(isOn: $usePassword) {
                        Label { Text("Mit Passwort verschlüsseln") } icon: { ToolIcon(symbol: "lock.fill", color: Theme.orange) }
                    }
                    .disabled(!options.format.supportsPassword)
                    if !options.format.supportsPassword {
                        Text("Passwörter gibt es nur bei ZIP und 7z.").font(.caption).foregroundStyle(.secondary)
                    } else if usePassword {
                        SecureField("Passwort", text: $options.password)
                        SecureField("Passwort wiederholen", text: $password2)
                        if !password2.isEmpty && options.password != password2 {
                            Text("Die Passwörter stimmen nicht überein.").font(.caption).foregroundStyle(Theme.red)
                        }
                        if options.format == .zip {
                            Picker("Verschlüsselung", selection: $options.encryption) {
                                ForEach(ZipEncryption.allCases) { e in Text(e.title).tag(e) }
                            }
                        } else {
                            Text("7z: AES-256, auch die Dateinamen werden verborgen.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Aufteilen") {
                    Picker("In Teile aufteilen", selection: $splitChoice) {
                        ForEach(Self.splitChoices, id: \.1) { c in Text(c.0).tag(c.1) }
                    }
                    if splitChoice == -1 {
                        Stepper(value: $customSplitMB, in: 1...100_000, step: 10) {
                            Text("Teilgröße: \(customSplitMB) MB")
                        }
                    }
                    if splitChoice != 0 {
                        Text("Es entstehen Dateien „\(fileName).001“, „.002“ … – zum Öffnen einfach die erste Datei öffnen.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if convert == nil {
                    Section { Toggle("Danach in MacZip öffnen", isOn: $openAfter) }
                }
            }
            .formStyle(.grouped)
            footer
        }
        .frame(width: 560, height: 520)
        .task { await computeSize() }
        .onChange(of: options.format) { _, f in if !f.supportsPassword { usePassword = false } }
    }

    private var header: some View {
        HStack(spacing: 14) {
            IconTile(symbol: convert == nil ? "archivebox.fill" : "arrow.triangle.2.circlepath", gradient: Theme.brand, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(convert == nil ? "Neues Archiv" : "Sichern unter").font(.title2.bold())
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
        .padding(20)
        .background(LinearGradient(colors: [Theme.violet.opacity(0.14), Theme.pink.opacity(0.08), .clear],
                                   startPoint: .leading, endPoint: .trailing))
    }

    private var subtitle: String {
        if let c = convert { return "„\(c.displayName)“ in ein anderes Format umwandeln (\(Fmt.bytes(c.totalSize)))" }
        let names = files.prefix(2).map { "„\($0.lastPathComponent)“" }.joined(separator: ", ")
        let more = files.count > 2 ? " und \(files.count - 2) weitere" : ""
        return "\(names)\(more) · \(sourceSize > 0 ? Fmt.bytes(sourceSize) : "Größe wird ermittelt …")"
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CompressPreset.all) { p in
                    Button {
                        options.format = p.format; options.level = p.level; usePassword = p.askPassword; presetName = p.name
                    } label: {
                        Label(p.name, systemImage: p.symbol)
                            .font(.callout)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(presetName == p.name ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.06))))
                            .foregroundStyle(presetName == p.name ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(FileManager.default.fileExists(atPath: folder.appendingPathComponent(fileName).path)
                 ? "Gibt es schon – es wird ein neuer Name gewählt." : "")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(convert == nil ? "Erstellen" : "Sichern") { create() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent).tint(Theme.pink)
                .disabled(!canCreate)
        }
        .padding(16)
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = folder
        p.prompt = "Auswählen"
        if p.runModal() == .OK, let u = p.url { folder = u }
    }

    private func create() {
        var o = options
        if !usePassword { o.password = "" }
        o.splitBytes = splitChoice == -1 ? Int64(customSplitMB) * 1_000_000 : splitChoice
        var target = folder.appendingPathComponent(fileName)
        if !FileManager.default.isWritableFile(atPath: folder.path) {
            model.message = AppMessage(title: "Kein Schreibzugriff", text: "In „\(folder.path)“ darf MacZip nicht speichern. Bitte einen anderen Ordner wählen.")
            return
        }
        target = ArchiveDocument.unique(target)
        if let c = convert {
            c.convert(to: target, options: o)
        } else {
            model.compress(files, to: target, options: o, openAfter: openAfter)
        }
        dismiss()
    }

    private func computeSize() async {
        guard convert == nil else { return }
        let urls = files
        sourceSize = await Task.detached {
            ArchiveEngine.collect(urls, into: "", excludeMac: false).reduce(Int64(0)) { sum, s in
                sum + Int64((try? s.file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }.value
    }
}
