// Draws the installer window background: a welcome, what to do, an arrow, and the first-open hint.
// Usage: make_dmg_background <out.tiff>   (1x and 2x in one file)
// The window shows the top left part. The colour runs on beyond it, so a larger window has
// no white edge, and the text stays high enough for Finder's tab, path and status bars.
import AppKit

let size = NSSize(width: 1600, height: 1000)
let window = NSSize(width: 560, height: 352)
let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)

func text(_ s: String, _ font: NSFont, _ color: NSColor, top: CGFloat) {
    let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
    let w = a.size()
    a.draw(at: NSPoint(x: (window.width - w.width) / 2, y: size.height - top - w.height))
}

func draw() {
    let top = NSColor(srgbRed: 1, green: 0.97, blue: 0.84, alpha: 1)
    let bottom = NSColor(srgbRed: 1, green: 0.88, blue: 0.38, alpha: 1)
    bottom.setFill()
    NSRect(origin: .zero, size: size).fill()
    NSGradient(starting: bottom, ending: top)!.draw(
        in: NSRect(x: 0, y: size.height - window.height, width: size.width, height: window.height), angle: 90)

    let title = NSFont.systemFont(ofSize: 25, weight: .heavy)
    text("Welcome to Kalm World", title.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 25) } ?? title,
         ink, top: 15)
    text("Kalm을 Applications 폴더로 드래그", .systemFont(ofSize: 12.5, weight: .medium), ink.withAlphaComponent(0.6), top: 49)

    // Plates behind the two icons (centres match make_dmg.sh).
    for x in [150.0, 410.0] {
        let plate = NSBezierPath(roundedRect: NSRect(x: x - 82, y: size.height - 246, width: 164, height: 166),
                                 xRadius: 26, yRadius: 26)
        NSColor.white.withAlphaComponent(0.6).setFill()
        plate.fill()
    }

    let y = size.height - 160
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 254, y: y))
    arrow.line(to: NSPoint(x: 306, y: y))
    arrow.move(to: NSPoint(x: 291, y: y + 15))
    arrow.line(to: NSPoint(x: 306, y: y))
    arrow.line(to: NSPoint(x: 291, y: y - 15))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink.setStroke()
    arrow.stroke()

    text("처음 열 때 막히면: 시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기",
         .systemFont(ofSize: 11.5, weight: .medium), ink.withAlphaComponent(0.75), top: 258)
}

var reps: [NSBitmapImageRep] = []
for scale in [1, 2] {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    reps.append(rep)
}
let data = NSBitmapImageRep.representationOfImageReps(in: reps, using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
