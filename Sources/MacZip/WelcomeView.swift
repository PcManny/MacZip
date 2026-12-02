import SwiftUI
import AppKit

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var prefs: Prefs
    @State private var openTargeted = false
    @State private var newTargeted = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                hero
                HStack(spacing: 18) {
                    DropCard(title: "Archiv öffnen", subtitle: "ZIP, 7z, RAR, TAR, GZ, XZ, ISO … hierher ziehen oder klicken",
                             symbol: "archivebox.fill", gradient: Theme.cool, targeted: $openTargeted) {
                        model.showOpenPanel()
                    } onDrop: { urls in model.open(urls) }

                    DropCard(title: "Neues Archiv", subtitle: "Dateien und Ordner hierher ziehen oder klicken",
                             symbol: "plus.rectangle.on.folder.fill", gradient: Theme.warm, targeted: $newTargeted) {
                        model.showNewArchivePanel()
                    } onDrop: { urls in model.compressRequest = CompressRequest(files: urls) }
                }
                .frame(maxWidth: 820)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Schnell komprimieren").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                        ForEach(CompressPreset.all) { p in
                            Button { model.showNewArchivePanel(preset: p) } label: {
                                HStack(spacing: 10) {
                                    IconTile(symbol: p.symbol, gradient: gradient(for: p.format), size: 30)
                                    Text(p.name).font(.callout.weight(.medium))
                                    Spacer()
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 820)

                let recents = prefs.recents.filter { FileManager.default.fileExists(atPath: $0) }
                if !recents.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Zuletzt geöffnet").font(.headline)
                        ForEach(recents.prefix(6), id: \.self) { path in
                            Button { model.openArchive(URL(fileURLWithPath: path)) } label: {
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 26, height: 26)
                                    VStack(alignment: .leading) {
                                        Text((path as NSString).lastPathComponent).font(.callout.weight(.medium))
                                        Text((path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 6).padding(.horizontal, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 820)
                }

                Text("Tipp: Im Finder Rechtsklick → Dienste → „Mit MacZip komprimieren“ oder „Mit MacZip entpacken“.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("MacZip")
    }

    private func gradient(for f: CompressFormat) -> LinearGradient {
        switch f {
        case .zip: return Theme.cool
        case .sevenZip: return Theme.brand
        default: return Theme.warm
        }
    }

    private var hero: some View {
        HStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                .shadow(color: Theme.pink.opacity(0.35), radius: 16, y: 6)
            VStack(alignment: .leading, spacing: 6) {
                Text("MacZip").font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.brand)
                Text("Archive öffnen, durchsehen, bearbeiten und erstellen – ohne sie vorher auszupacken.")
                    .font(.title3).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: 820)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Theme.violet.opacity(0.14), Theme.pink.opacity(0.10), Theme.orange.opacity(0.10)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }
}

struct DropCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let gradient: LinearGradient
    @Binding var targeted: Bool
    let action: () -> Void
    let onDrop: ([URL]) -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 86, height: 86)
                    .background(Circle().fill(.white.opacity(0.18)))
                Text(title).font(.title2.bold()).foregroundStyle(.white)
                Text(subtitle).font(.callout).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            }
            .padding(26)
            .frame(maxWidth: .infinity, minHeight: 240)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(gradient))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(targeted ? 0.95 : 0), style: StrokeStyle(lineWidth: 4, dash: [12, 8]))
                    .padding(8)
            )
            .scaleEffect(targeted ? 1.03 : 1)
            .shadow(color: .black.opacity(0.18), radius: targeted ? 18 : 10, y: 6)
            .animation(.spring(duration: 0.25), value: targeted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadURLs(providers) { onDrop($0) }
            return true
        }
    }
}
