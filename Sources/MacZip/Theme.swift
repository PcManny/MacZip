import SwiftUI
import AppKit

enum Theme {
    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    static let violet = hex(0x7B5CFF)
    static let pink = hex(0xFF4FA3)
    static let orange = hex(0xFF9F43)
    static let teal = hex(0x22C1C3)
    static let blue = hex(0x3D8BFF)
    static let green = hex(0x2BC46B)
    static let red = hex(0xFF5A5F)
    static let yellow = hex(0xFFC53D)

    static let brand = LinearGradient(colors: [violet, pink, orange], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let cool = LinearGradient(colors: [blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let warm = LinearGradient(colors: [pink, orange], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let fresh = LinearGradient(colors: [teal, green], startPoint: .topLeading, endPoint: .bottomTrailing)

    static func color(for format: String) -> Color {
        let f = format.lowercased()
        if f.hasPrefix("zip") { return blue }
        if f.hasPrefix("7") { return violet }
        if f.hasPrefix("rar") { return pink }
        if f.hasPrefix("tar") { return orange }
        if f.contains("iso") { return teal }
        return green
    }
}

/// Farbiges Symbol für Werkzeugleiste und Menüs.
struct ToolIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(color)
    }
}

/// Runde, farbige Kachel mit weißem Symbol.
struct IconTile: View {
    let symbol: String
    var gradient: LinearGradient = Theme.brand
    var size: CGFloat = 34
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(gradient)
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white))
            .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
    }
}

/// Kleines farbiges Etikett (Format, verschlüsselt …).
struct Badge: View {
    let text: String
    var symbol: String? = nil
    var color: Color = Theme.blue
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
            Text(text).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.16)))
        .foregroundStyle(color)
    }
}

/// Fortschrittskarte für laufende Aufgaben.
struct OperationCard: View {
    @ObservedObject var op: Operation
    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: op.symbol, gradient: Theme.brand, size: 38)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(op.title).font(.headline)
                    Spacer()
                    Text("\(Int(op.fraction * 100)) %").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(Theme.brand).frame(width: max(8, g.size.width * op.fraction))
                            .animation(.easeOut(duration: 0.2), value: op.fraction)
                    }
                }
                .frame(height: 8)
                Text(op.detail.isEmpty ? " " : op.detail)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Button {
                op.control.cancel()
            } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Abbrechen")
        }
        .padding(16)
        .frame(width: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.2), radius: 18, y: 6)
        .padding(.bottom, 28)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Zeigt AppMessage als Hinweis-Dialog.
struct MessageAlert: ViewModifier {
    @Binding var message: AppMessage?
    func body(content: Content) -> some View {
        content.alert(message?.title ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
                      presenting: message) { m in
            if let c = m.confirm {
                Button(c, role: m.destructive ? .destructive : nil) { m.action?() }
                Button("Abbrechen", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { m in
            Text(m.text)
        }
    }
}

extension View {
    func messageAlert(_ m: Binding<AppMessage?>) -> some View { modifier(MessageAlert(message: m)) }
}
