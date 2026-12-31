import AppKit

// Usage: make_icon <out.iconset>  — draws every size directly (no downscaling).
@main enum MakeIcon {
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try render(points * scale).write(to: out.appendingPathComponent(name))
            }
        }
    }

    static func render(_ px: Int) -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

        // Apple macOS icon grid: 824pt tile centred on a 1024pt canvas.
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                          cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.addPath(tile)
        ctx.clip()
        let top = CGColor(srgbRed: 0.165, green: 0.165, blue: 0.18, alpha: 1)
        let bottom = CGColor(srgbRed: 0.055, green: 0.055, blue: 0.065, alpha: 1)
        let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

        // Slightly larger and heavier mark at small sizes to stay legible.
        let small = px <= 32
        let side: CGFloat = small ? 540 : 460
        drawKalmGlyph(in: ctx, rect: CGRect(x: 512 - side / 2, y: 512 - side / 2, width: side, height: side),
                      lineWidth: small ? 76 : 54,
                      color: CGColor(srgbRed: 1, green: 0.86, blue: 0.1, alpha: 1), filled: true)
        return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    }
}
