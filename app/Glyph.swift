import CoreGraphics

/// Kalm mark: ∅ inside a chat bubble whose tail continues the slash.
/// `filled` inverts it: a solid bubble with the slash cut out (menu bar, while blocking).
/// Shared by the menu bar item and scripts/make_icon.swift.
func drawKalmGlyph(in ctx: CGContext, rect: CGRect, lineWidth: CGFloat, color: CGColor,
                   filled: Bool = false) {
    let r = rect.width / 2
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let corner = r * 0.2

    let ring = CGMutablePath()
    ring.move(to: CGPoint(x: c.x, y: rect.minY))
    ring.addArc(center: c, radius: r, startAngle: -.pi / 2, endAngle: .pi, clockwise: false)
    ring.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                tangent2End: CGPoint(x: c.x, y: rect.minY), radius: corner)
    ring.closeSubpath()
    if !filled { ring.addEllipse(in: rect.insetBy(dx: lineWidth, dy: lineWidth)) }
    ctx.beginTransparencyLayer(auxiliaryInfo: nil) // the cut-out must not reach what is behind
    ctx.setFillColor(color)
    ctx.addPath(ring)
    ctx.fillPath(using: .evenOdd)

    let d = (r - lineWidth * (filled ? 1.5 : 0.5)) * CGFloat(0.5).squareRoot()
    ctx.setBlendMode(filled ? .clear : .normal)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(lineWidth)
    ctx.setLineCap(filled ? .round : .butt)
    ctx.move(to: CGPoint(x: c.x - d, y: c.y - d))
    ctx.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
    ctx.strokePath()
    ctx.endTransparencyLayer()
}
