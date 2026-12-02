// Erzeugt das App-Icon. Zwei Varianten:
//   A = blauer, halb geöffneter Reißverschluss (von unten, 180° gedreht), aus dem bunte Archiv-Dateien (ZIP, RAR, 7Z, TAR) nach oben kommen
//   B = bunte Kachel mit Päckchen + goldenem Reißverschluss, ringsum Format-Etiketten
// Aufruf im Projektordner: swift Tools/make_icon.swift A   (oder B)
//   && iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
// Vorschauen beider Varianten: Resources/Icon-Variante-A.png und -B.png
import AppKit

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

func sparkle(at c: NSPoint, size s: CGFloat, alpha: CGFloat = 1) {
    let p = NSBezierPath()
    let w = s * 0.2
    p.move(to: NSPoint(x: c.x, y: c.y + s))
    p.curve(to: NSPoint(x: c.x + s, y: c.y), controlPoint1: NSPoint(x: c.x + w, y: c.y + w), controlPoint2: NSPoint(x: c.x + w, y: c.y + w))
    p.curve(to: NSPoint(x: c.x, y: c.y - s), controlPoint1: NSPoint(x: c.x + w, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w))
    p.curve(to: NSPoint(x: c.x - s, y: c.y), controlPoint1: NSPoint(x: c.x - w, y: c.y - w), controlPoint2: NSPoint(x: c.x - w, y: c.y - w))
    p.curve(to: NSPoint(x: c.x, y: c.y + s), controlPoint1: NSPoint(x: c.x - w, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w))
    p.close()
    color(0xFFFFFF, alpha).setFill()
    p.fill()
}

func drawOriginal() {
    // Hintergrund: Violett → Pink → Orange
    let bg = rounded(NSRect(x: 100, y: 100, width: 824, height: 824), 185)
    NSGradient(colors: [color(0x6A4BFF), color(0xC04CFF), color(0xFF4FA3), color(0xFF9F43)])!.draw(in: bg, angle: -55)
    NSGraphicsContext.saveGraphicsState()
    bg.addClip()
    NSGradient(colors: [color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)])!.draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
    // weiche Lichtkreise
    color(0xFFFFFF, 0.08).setFill()
    NSBezierPath(ovalIn: NSRect(x: 560, y: 600, width: 460, height: 460)).fill()
    NSBezierPath(ovalIn: NSRect(x: 20, y: 40, width: 360, height: 360)).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Päckchen mit Schatten
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = color(0x2A0B4F, 0.45); sh.shadowBlurRadius = 46; sh.shadowOffset = NSSize(width: 0, height: -22)
    sh.set()
    let box = rounded(NSRect(x: 252, y: 210, width: 520, height: 560), 70)
    NSGradient(colors: [color(0xFFFFFF), color(0xF1ECFF)])!.draw(in: box, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Deckel-Streifen oben
    NSGraphicsContext.saveGraphicsState()
    box.addClip()
    NSGradient(colors: [color(0xEDE6FF), color(0xDCD0FF)])!.draw(in: NSRect(x: 252, y: 640, width: 520, height: 130), angle: -90)
    color(0xC9B8FF).setFill()
    NSRect(x: 252, y: 636, width: 520, height: 8).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Reißverschluss: Band
    let cx: CGFloat = 512
    let tape = rounded(NSRect(x: cx - 46, y: 210, width: 92, height: 560), 18)
    NSGraphicsContext.saveGraphicsState()
    box.addClip()
    NSGradient(colors: [color(0x3B2A7A), color(0x2A1D5C)])!.draw(in: tape, angle: 0)
    // Zähne – abwechselnd links/rechts, golden
    let toothH: CGFloat = 26, gap: CGFloat = 13
    var y: CGFloat = 222
    var left = true
    var i = 0
    while y < 600 {
        let r = NSRect(x: left ? cx - 36 : cx - 4, y: y, width: 40, height: toothH - 6)
        let t = rounded(r, 7)
        NSGradient(colors: [color(0xFFE08A), color(0xFFC53D), color(0xE89B0C)])!.draw(in: t, angle: -90)
        y += gap; left.toggle(); i += 1
    }
    NSGraphicsContext.restoreGraphicsState()

    // Zipper-Schieber + Lasche
    NSGraphicsContext.saveGraphicsState()
    let sh2 = NSShadow()
    sh2.shadowColor = color(0x2A0B4F, 0.4); sh2.shadowBlurRadius = 14; sh2.shadowOffset = NSSize(width: 0, height: -6)
    sh2.set()
    let slider = NSBezierPath()
    slider.move(to: NSPoint(x: cx - 62, y: 650))
    slider.line(to: NSPoint(x: cx + 62, y: 650))
    slider.line(to: NSPoint(x: cx + 44, y: 572))
    slider.line(to: NSPoint(x: cx - 44, y: 572))
    slider.close()
    NSGradient(colors: [color(0xFFE9A8), color(0xFFC53D), color(0xD98A00)])!.draw(in: slider, angle: -90)
    // Lasche
    let tab = rounded(NSRect(x: cx - 34, y: 410, width: 68, height: 190), 34)
    NSGradient(colors: [color(0xFFE08A), color(0xFFB21E), color(0xE08A00)])!.draw(in: tab, angle: 0)
    NSGraphicsContext.restoreGraphicsState()
    // Loch in der Lasche
    color(0x3B2A7A).setFill()
    rounded(NSRect(x: cx - 15, y: 436, width: 30, height: 74), 15).fill()
    // Glanz auf der Lasche
    color(0xFFFFFF, 0.45).setFill()
    rounded(NSRect(x: cx - 24, y: 525, width: 10, height: 58), 5).fill()

    // Funkeln
    sparkle(at: NSPoint(x: 780, y: 790), size: 46)
    sparkle(at: NSPoint(x: 838, y: 708), size: 22, alpha: 0.85)
    sparkle(at: NSPoint(x: 220, y: 300), size: 26, alpha: 0.8)
}


// MARK: - Hilfen für Kurven

func bez(_ p0: NSPoint, _ p1: NSPoint, _ p2: NSPoint, _ p3: NSPoint, _ t: CGFloat) -> NSPoint {
    let u = 1 - t
    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
    return NSPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
}
func bezTangent(_ p0: NSPoint, _ p1: NSPoint, _ p2: NSPoint, _ p3: NSPoint, _ t: CGFloat) -> CGFloat {
    let u = 1 - t
    let dx = 3 * u * u * (p1.x - p0.x) + 6 * u * t * (p2.x - p1.x) + 3 * t * t * (p3.x - p2.x)
    let dy = 3 * u * u * (p1.y - p0.y) + 6 * u * t * (p2.y - p1.y) + 3 * t * t * (p3.y - p2.y)
    return atan2(dy, dx)
}

/// Ein metallischer Zahn, gedreht um `angle` (Bogenmaß), Mittelpunkt `c`.
func tooth(at c: NSPoint, angle: CGFloat, length: CGFloat, width: CGFloat, offset: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: c.x, yBy: c.y)
    t.rotate(byRadians: angle)
    t.concat()
    let r = NSRect(x: -width / 2, y: offset, width: width, height: length)
    let path = rounded(r, width * 0.35)
    NSGradient(colors: [color(0xFFFFFF), color(0xC9D3E0), color(0x8C9AAE)])!.draw(in: path, angle: 0)
    color(0x3A4A63, 0.5).setStroke()
    path.lineWidth = 1.5
    path.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

/// Dokument mit Eselsohr und großer Beschriftung.
func docCard(center: NSPoint, angle: CGFloat, w: CGFloat, h: CGFloat, top: UInt32, bottom: UInt32, label: String, symbol: String? = nil) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: center.x, yBy: center.y)
    t.rotate(byDegrees: angle)
    t.concat()
    let sh = NSShadow()
    sh.shadowColor = color(0x031540, 0.45); sh.shadowBlurRadius = 18; sh.shadowOffset = NSSize(width: 4, height: -10)
    sh.set()
    let fold = w * 0.28
    let r = NSRect(x: -w / 2, y: -h / 2, width: w, height: h)
    let p = NSBezierPath()
    let rad: CGFloat = 16
    p.move(to: NSPoint(x: r.minX + rad, y: r.minY))
    p.line(to: NSPoint(x: r.maxX - rad, y: r.minY))
    p.curve(to: NSPoint(x: r.maxX, y: r.minY + rad), controlPoint1: NSPoint(x: r.maxX, y: r.minY), controlPoint2: NSPoint(x: r.maxX, y: r.minY))
    p.line(to: NSPoint(x: r.maxX, y: r.maxY - fold))
    p.line(to: NSPoint(x: r.maxX - fold, y: r.maxY))
    p.line(to: NSPoint(x: r.minX + rad, y: r.maxY))
    p.curve(to: NSPoint(x: r.minX, y: r.maxY - rad), controlPoint1: NSPoint(x: r.minX, y: r.maxY), controlPoint2: NSPoint(x: r.minX, y: r.maxY))
    p.line(to: NSPoint(x: r.minX, y: r.minY + rad))
    p.curve(to: NSPoint(x: r.minX + rad, y: r.minY), controlPoint1: NSPoint(x: r.minX, y: r.minY), controlPoint2: NSPoint(x: r.minX, y: r.minY))
    p.close()
    NSGradient(colors: [color(top), color(bottom)])!.draw(in: p, angle: -90)
    NSShadow().set()
    // Eselsohr
    let f = NSBezierPath()
    f.move(to: NSPoint(x: r.maxX - fold, y: r.maxY))
    f.line(to: NSPoint(x: r.maxX - fold, y: r.maxY - fold + 8))
    f.curve(to: NSPoint(x: r.maxX - fold + 8, y: r.maxY - fold), controlPoint1: NSPoint(x: r.maxX - fold, y: r.maxY - fold), controlPoint2: NSPoint(x: r.maxX - fold, y: r.maxY - fold))
    f.line(to: NSPoint(x: r.maxX, y: r.maxY - fold))
    f.close()
    color(0xFFFFFF, 0.55).setFill()
    f.fill()
    // Symbol oben
    if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: w * 0.30, weight: .bold)) {
        let tinted = NSImage(size: img.size, flipped: false) { rect in
            img.draw(in: rect); color(0xFFFFFF, 0.95).set(); rect.fill(using: .sourceAtop); return true
        }
        let s = tinted.size
        tinted.draw(in: NSRect(x: -s.width / 2, y: h * 0.02, width: s.width, height: s.height))
    }
    // Beschriftungs-Band
    let band = rounded(NSRect(x: -w / 2 + 10, y: -h / 2 + 14, width: w - 20, height: h * 0.34), 12)
    color(0xFFFFFF, 0.95).setFill()
    band.fill()
    let font = NSFont.systemFont(ofSize: h * 0.21, weight: .black)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(bottom)]
    let str = NSAttributedString(string: label, attributes: attrs)
    let sz = str.size()
    str.draw(at: NSPoint(x: -sz.width / 2, y: band.bounds.midY - sz.height / 2))
    NSGraphicsContext.restoreGraphicsState()
}

// MARK: - Variante A

func drawVariantA() {
    let bg = rounded(NSRect(x: 100, y: 100, width: 824, height: 824), 185)
    NSGradient(colors: [color(0x2B9BFF), color(0x1565E0), color(0x0B3A9E)])!.draw(in: bg, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    bg.addClip()
    NSGradient(colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)])!.draw(in: NSRect(x: 100, y: 640, width: 824, height: 284), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Wunsch (02.12.): ganze Szene um 180° gedreht – Reißverschluss kommt von unten,
    // die Dateien quellen nach oben heraus. Die Dateikarten werden zurückgedreht, damit die Schrift lesbar bleibt.
    NSGraphicsContext.saveGraphicsState()
    let turn = NSAffineTransform()
    turn.translateX(by: 512, yBy: 512); turn.rotate(byDegrees: 180); turn.translateX(by: -512, yBy: -512)
    turn.concat()
    NSGraphicsContext.saveGraphicsState()
    bg.addClip()

    // Geschlossener Teil oben (Mitte) und offener Teil, der sich nach unten auseinanderzieht
    let slider = NSPoint(x: 500, y: 600)
    let topY: CGFloat = 960
    let L = (NSPoint(x: slider.x - 10, y: slider.y), NSPoint(x: 440, y: 470), NSPoint(x: 230, y: 330), NSPoint(x: 130, y: 60))
    let R = (NSPoint(x: slider.x + 10, y: slider.y), NSPoint(x: 600, y: 470), NSPoint(x: 840, y: 380), NSPoint(x: 1000, y: 330))

    // Öffnung: dunkles Inneres zwischen den beiden Strängen
    let hole = NSBezierPath()
    hole.move(to: L.0)
    hole.curve(to: L.3, controlPoint1: L.1, controlPoint2: L.2)
    hole.line(to: NSPoint(x: 990, y: 40))
    hole.line(to: R.3)
    hole.curve(to: R.0, controlPoint1: R.2, controlPoint2: R.1)
    hole.close()
    NSGradient(colors: [color(0x062A75), color(0x0A1F55)])!.draw(in: hole, angle: -60)

    // Band (Stoff) der Stränge
    func strand(_ c: (NSPoint, NSPoint, NSPoint, NSPoint), side: CGFloat) {
        let tape = NSBezierPath()
        tape.move(to: c.0); tape.curve(to: c.3, controlPoint1: c.1, controlPoint2: c.2)
        tape.lineWidth = 44
        tape.lineCapStyle = .butt
        color(0x0A2A6E).setStroke()
        tape.stroke()
        var t: CGFloat = 0.0
        while t < 1.0 {
            let p = bez(c.0, c.1, c.2, c.3, t)
            let a = bezTangent(c.0, c.1, c.2, c.3, t)
            // Zähne zeigen zur Öffnung hin
            tooth(at: p, angle: a + (side < 0 ? -.pi / 2 : .pi / 2) - .pi / 2 + (side < 0 ? .pi : 0), length: 30, width: 20, offset: 0)
            t += 0.045
        }
    }
    strand(L, side: -1)
    strand(R, side: 1)

    // Dateien, die herausquellen (vor den Strängen, als würden sie herausfallen)
    docCard(center: NSPoint(x: 569, y: 479), angle: -9 + 180, w: 150, h: 190, top: 0xFF7AB6, bottom: 0xE0287A, label: "RAR", symbol: "doc.zipper")
    docCard(center: NSPoint(x: 435, y: 330), angle: 10 + 180, w: 150, h: 190, top: 0xFFD45E, bottom: 0xF29A00, label: "ZIP", symbol: "archivebox.fill")
    docCard(center: NSPoint(x: 790, y: 305), angle: -20 + 180, w: 150, h: 190, top: 0x5EE6A0, bottom: 0x14A85A, label: "TAR", symbol: "shippingbox.fill")
    docCard(center: NSPoint(x: 615, y: 225), angle: 4 + 180, w: 150, h: 190, top: 0xB89BFF, bottom: 0x7048F0, label: "7Z", symbol: "lock.fill")


    // Geschlossener Teil: Band + ineinandergreifende Zähne
    let closed = NSRect(x: slider.x - 42, y: slider.y, width: 84, height: topY - slider.y)
    color(0x0A2A6E).setFill()
    closed.fill()
    var y = slider.y + 30
    var left = true
    while y < topY {
        let r = NSRect(x: left ? slider.x - 34 : slider.x - 4, y: y, width: 38, height: 18)
        let p = rounded(r, 6)
        NSGradient(colors: [color(0xFFFFFF), color(0xC9D3E0), color(0x8C9AAE)])!.draw(in: p, angle: -90)
        y += 17; left.toggle()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Schieber + Lasche (silbern, mit pinkem Knopf)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = color(0x031540, 0.55); sh.shadowBlurRadius = 22; sh.shadowOffset = NSSize(width: 6, height: -12)
    sh.set()
    let body = NSBezierPath()
    body.move(to: NSPoint(x: slider.x - 70, y: slider.y + 95))
    body.line(to: NSPoint(x: slider.x + 70, y: slider.y + 95))
    body.line(to: NSPoint(x: slider.x + 48, y: slider.y - 10))
    body.line(to: NSPoint(x: slider.x - 48, y: slider.y - 10))
    body.close()
    NSGradient(colors: [color(0xF4F7FB), color(0xB7C3D3), color(0x7F8DA3)])!.draw(in: body, angle: -90)
    // Lasche schräg nach rechts unten
    let tabT = NSAffineTransform()
    tabT.translateX(by: slider.x + 10, yBy: slider.y + 40)
    tabT.rotate(byDegrees: 208)   // hängt nach der 180°-Drehung nach unten rechts
    NSGraphicsContext.saveGraphicsState()
    tabT.concat()
    let tab = rounded(NSRect(x: -45, y: -250, width: 90, height: 260), 45)
    NSGradient(colors: [color(0xFFFFFF), color(0xC4CEDC), color(0x8392AA)])!.draw(in: tab, angle: 0)
    NSShadow().set()
    let knob = NSBezierPath(ovalIn: NSRect(x: -32, y: -215, width: 64, height: 64))
    NSGradient(colors: [color(0xFF6FB0), color(0xC0218A)])!.draw(in: knob, angle: -90)
    color(0xFFFFFF).setStroke()
    knob.lineWidth = 6
    knob.stroke()
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 0, y: -200)); arrow.line(to: NSPoint(x: 0, y: -165))
    arrow.move(to: NSPoint(x: -13, y: -177)); arrow.line(to: NSPoint(x: 0, y: -164)); arrow.line(to: NSPoint(x: 13, y: -177))
    arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.stroke()
    color(0xFFFFFF, 0.7).setFill()
    rounded(NSRect(x: -30, y: -120, width: 10, height: 110), 5).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()

    sparkle(at: NSPoint(x: 790, y: 800), size: 40, alpha: 0.9)
    sparkle(at: NSPoint(x: 245, y: 770), size: 22, alpha: 0.7)
    NSGraphicsContext.restoreGraphicsState()   // Drehung
}

// MARK: - Variante B

func label(_ text: String, at c: NSPoint, angle: CGFloat, fill: UInt32) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform(); t.translateX(by: c.x, yBy: c.y); t.rotate(byDegrees: angle); t.concat()
    let font = NSFont.systemFont(ofSize: 62, weight: .black)
    let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
    let sz = str.size()
    let r = NSRect(x: -sz.width / 2 - 26, y: -sz.height / 2 - 6, width: sz.width + 52, height: sz.height + 12)
    let sh = NSShadow(); sh.shadowColor = color(0x2A0B4F, 0.45); sh.shadowBlurRadius = 14; sh.shadowOffset = NSSize(width: 0, height: -6); sh.set()
    let pill = rounded(r, r.height / 2)
    color(fill).setFill(); pill.fill()
    NSShadow().set()
    color(0xFFFFFF).setStroke(); pill.lineWidth = 7; pill.stroke()
    str.draw(at: NSPoint(x: -sz.width / 2, y: -sz.height / 2))
    NSGraphicsContext.restoreGraphicsState()
}

func drawVariantB() {
    drawOriginal()
    label("ZIP", at: NSPoint(x: 250, y: 790), angle: 12, fill: 0x2F7BFF)
    label("RAR", at: NSPoint(x: 790, y: 560), angle: -10, fill: 0xE8287D)
    label("7Z", at: NSPoint(x: 225, y: 420), angle: -8, fill: 0x13A85A)
    label("TAR", at: NSPoint(x: 770, y: 230), angle: 8, fill: 0xF28A00)
}

// MARK: - Ausgabe

func render(_ px: Int, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(px) / 1024)
    scale.concat()
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let choice = CommandLine.arguments.dropFirst().first?.uppercased() ?? "A"
let chosen: () -> Void = choice == "B" ? drawVariantB : drawVariantA
try! render(1024, drawVariantA).write(to: URL(fileURLWithPath: "Resources/Icon-Variante-A.png"))
try! render(1024, drawVariantB).write(to: URL(fileURLWithPath: "Resources/Icon-Variante-B.png"))
let dir = URL(fileURLWithPath: "Resources/AppIcon.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base, chosen).write(to: dir.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2, chosen).write(to: dir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(1024, chosen).write(to: URL(fileURLWithPath: "Resources/AppIcon-Vorschau.png"))
print("Icon-Variante \(choice) gesetzt")
