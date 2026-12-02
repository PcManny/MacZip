import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Allgemein", systemImage: "gearshape") }
            PresetSettings().tabItem { Label("Entpacken", systemImage: "arrow.down.circle") }
            CompressSettings().tabItem { Label("Komprimieren", systemImage: "archivebox") }
            AboutView().tabItem { Label("Über", systemImage: "info.circle") }
        }
        .frame(width: 620, height: 440)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Toggle("Mac-Hilfsdateien in Archiven ausblenden (__MACOSX, ._*, .DS_Store)", isOn: $prefs.hideMacFiles)
            Toggle("Beim Entpacken Mac-Hilfsdateien weglassen", isOn: $prefs.excludeMacFiles)
            Toggle("Vor dem Löschen aus einem Archiv nachfragen", isOn: $prefs.confirmDelete)
            Section("Finder") {
                Text("Im Finder per Rechtsklick → Dienste (bzw. Schnellaktionen):\n• Mit MacZip komprimieren (sofort ZIP)\n• Mit MacZip komprimieren …  (mit Einstellungen)\n• Mit MacZip entpacken\n• Mit MacZip öffnen")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Dienste-Einstellungen öffnen …") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
                Button("MacZip als Standard für ZIP-Dateien festlegen") { makeDefault() }
            }
        }
        .formStyle(.grouped)
    }

    private func makeDefault() {
        let app = Bundle.main.bundleURL
        for type in ["public.zip-archive", "org.7-zip.7-zip-archive", "com.rarlab.rar-archive", "org.gnu.gnu-zip-archive",
                     "public.tar-archive", "org.gnu.gnu-zip-tar-archive", "org.tukaani.xz-archive", "public.bzip2-archive"] {
            if let ut = UTType(type) {
                NSWorkspace.shared.setDefaultApplication(at: app, toOpen: ut) { _ in }
            }
        }
    }
}

import UniformTypeIdentifiers

private struct PresetSettings: View {
    @EnvironmentObject var prefs: Prefs
    @State private var selected: UUID?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selected) {
                    ForEach(prefs.extractPresets) { p in
                        HStack {
                            Image(systemName: p.symbol).foregroundStyle(Theme.green)
                            Text(p.name)
                            Spacer()
                            if p.id == prefs.defaultPreset.id {
                                Text("Standard").font(.caption2.bold()).foregroundStyle(Theme.pink)
                            }
                        }
                        .tag(p.id)
                    }
                    .onMove { prefs.extractPresets.move(fromOffsets: $0, toOffset: $1) }
                }
                HStack(spacing: 2) {
                    Button { add() } label: { Image(systemName: "plus") }
                    Button { remove() } label: { Image(systemName: "minus") }.disabled(selected == nil || prefs.extractPresets.count < 2)
                    Spacer()
                    Button("Zurücksetzen") { prefs.extractPresets = ExtractPreset.defaults; prefs.defaultPresetID = nil }
                }
                .buttonStyle(.borderless)
                .padding(6)
            }
            .frame(width: 230)
            Divider()
            if let i = prefs.extractPresets.firstIndex(where: { $0.id == selected }) {
                PresetEditor(preset: $prefs.extractPresets[i])
            } else {
                Text("Voreinstellung links auswählen").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { selected = selected ?? prefs.extractPresets.first?.id }
    }

    private func add() {
        let p = ExtractPreset(name: "Neue Voreinstellung", destination: .nextToArchive)
        prefs.extractPresets.append(p); selected = p.id
    }
    private func remove() {
        prefs.extractPresets.removeAll { $0.id == selected }; selected = prefs.extractPresets.first?.id
    }
}

private struct PresetEditor: View {
    @Binding var preset: ExtractPreset
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            TextField("Name", text: $preset.name)
            Picker("Ziel", selection: $preset.destination) {
                ForEach(ExtractDestination.allCases) { d in Text(d.title).tag(d) }
            }
            if preset.destination == .custom {
                HStack {
                    Text(preset.customPath.isEmpty ? "Kein Ordner gewählt" : preset.customPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Wählen …") {
                        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                        if p.runModal() == .OK, let u = p.url { preset.customPath = u.path }
                    }
                }
            }
            Picker("Ordner anlegen", selection: $preset.folderMode) {
                ForEach(FolderMode.allCases) { m in Text(m.title).tag(m) }
            }
            Toggle("Danach im Finder zeigen", isOn: $preset.revealInFinder)
            Toggle("Archiv danach in den Papierkorb legen", isOn: $preset.trashArchive)
            Button(preset.id == prefs.defaultPreset.id ? "Ist Standard (Entpacken-Knopf, ⌘E)" : "Als Standard festlegen") {
                prefs.defaultPresetID = preset.id
            }
            .disabled(preset.id == prefs.defaultPreset.id)
        }
        .formStyle(.grouped)
    }
}

private struct CompressSettings: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Picker("Standardformat", selection: $prefs.defaultFormat) {
                ForEach(CompressFormat.allCases) { f in Text(f.title).tag(f) }
            }
            Picker("Standard-Kompression", selection: $prefs.defaultLevel) {
                ForEach(CompressionLevel.allCases) { l in Text(l.title).tag(l) }
            }
            Toggle("Neue Archive ohne Mac-Hilfsdateien (.DS_Store, ._*)", isOn: $prefs.excludeMacFiles)
            Toggle("Fertiges Archiv im Finder zeigen", isOn: $prefs.revealAfterCompress)
        }
        .formStyle(.grouped)
    }
}

private struct AboutView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 110, height: 110)
            Text("MacZip").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(Theme.brand)
            Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                .foregroundStyle(.secondary)
            Text("Lesen: ZIP, 7z, RAR (auch verschlüsselt), TAR, GZ, BZ2, XZ, ISO, DMG, XAR/PKG, CAB, CPIO, LHA, ARJ, DEB, RPM, WIM …\nErstellen: ZIP und 7z (mit Passwort), TAR, TAR.GZ, TAR.BZ2, TAR.XZ")
                .font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text("Nutzt die in macOS eingebaute libarchive und das offizielle 7-Zip 26.00 von Igor Pavlov (www.7-zip.org, GNU LGPL – Lizenz liegt in der App).").font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal, 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
