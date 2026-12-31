import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

/// Light and dark design tokens matching the approved mockup.
struct Theme: Equatable {
    let isDark: Bool

    static let yellow = Color(hex: 0xFFDB1A)
    static let ink = Color(hex: 0x1B1B1E)
    static let mainBorder = Color(hex: 0xECC500)
    static let backupBorder = Color(hex: 0xB9A24A)
    static let switchOff = Color(hex: 0x8B8E96)
    static let focusRing = Color(hex: 0x3B82F6)
    static let okGreen = Color(hex: 0x2F9E57)
    static let warnAmber = Color(hex: 0xE59A00)

    init(_ scheme: ColorScheme) {
        self.isDark = (scheme == .dark)
    }

    var bg: Color { isDark ? Color(hex: 0x1D1D20) : Color(hex: 0xE9EBEE) }
    var card: Color { isDark ? Color(hex: 0x29292D) : Color(hex: 0xFFFFFF) }
    var text: Color { isDark ? Color(hex: 0xF4F4F5) : Color(hex: 0x1B1B1E) }
    var sub: Color { isDark ? Color(hex: 0xA5A7AF) : Color(hex: 0x62656D) }
    var line: Color { isDark ? Color(hex: 0x3A3A40) : Color(hex: 0xDFE1E5) }
    var well: Color { isDark ? Color(hex: 0x1F1F23) : Color(hex: 0xF0F1F4) }
    var chat: Color { isDark ? Color(hex: 0x34343A) : Color(hex: 0xFFFFFF) }
    var bone: Color { isDark ? Color(hex: 0x50525A) : Color(hex: 0xD9DDE3) }
    var sky: Color { isDark ? Color(hex: 0x5D7B91) : Color(hex: 0xB5CBDC) }
    var ad: Color { isDark ? Color(hex: 0xFF7450) : Color(hex: 0xF0532D) }
    var wash: Color { isDark ? Color(hex: 0x35321F) : Color(hex: 0xFFF8D1) }
    var heroOffBg: Color { isDark ? Color(hex: 0x4A4B52) : Color(hex: 0xB4B8BF) }
    var heroOffText: Color { isDark ? Color(hex: 0xF4F4F5) : Color(hex: 0x1B1B1E) }
    static let inkRGB: (CGFloat, CGFloat, CGFloat) = (0x1B / 255.0, 0x1B / 255.0, 0x1E / 255.0)
}

// MARK: - Kalm glyph rendering (always through drawKalmGlyph)

func kalmGlyphImage(size: CGFloat, filled: Bool, srgb: (CGFloat, CGFloat, CGFloat)) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let lw = size * (filled ? 0.117 : 0.10)
        let color = CGColor(srgbRed: srgb.0, green: srgb.1, blue: srgb.2, alpha: 1)
        drawKalmGlyph(in: ctx, rect: CGRect(x: 0, y: 0, width: size, height: size),
                      lineWidth: lw, color: color, filled: filled)
        return true
    }
}

/// Yellow Kalm badge with dark border and dark slash for the method scene flash.
func kalmHitBadgeImage(size: CGFloat = 30) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let ink = CGColor(srgbRed: 0x1B / 255.0, green: 0x1B / 255.0, blue: 0x1E / 255.0, alpha: 1)
        let yel = CGColor(srgbRed: 1.0, green: 0xDB / 255.0, blue: 0x1A / 255.0, alpha: 1)
        drawKalmGlyph(in: ctx, rect: CGRect(x: 0, y: 0, width: size, height: size),
                      lineWidth: size * 0.10, color: ink, filled: false)
        ctx.setFillColor(ink)
        ctx.fillEllipse(in: CGRect(x: size * 0.08, y: size * 0.08, width: size * 0.84, height: size * 0.84))
        let inset = size * 0.05
        drawKalmGlyph(in: ctx, rect: CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset),
                      lineWidth: size * 0.117, color: yel, filled: true)
        return true
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    enum Size { case regular, medium, wide }
    var size: Size = .regular

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let dark = (scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: size == .regular ? 7 : 11)
        configuration.label
            .font(.system(size: size == .regular ? 13 : 15, weight: .semibold))
            .padding(.horizontal, size == .regular ? 16 : 24)
            .frame(maxWidth: size == .wide ? .infinity : nil)
            .frame(height: size == .wide ? 46 : size == .medium ? 40 : 28)
            .foregroundColor(dark ? Theme.ink : .white)
            .background(shape.fill(dark ? Theme.yellow : Theme.ink))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.45)
    }
}

/// Plain text button: no box until the pointer is over it.
struct QuietButtonStyle: ButtonStyle {
    static let inset: CGFloat = 9

    func makeBody(configuration: Configuration) -> some View {
        HoverSurface(configuration: configuration, cornerRadius: 7) { theme in
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.text)
                .padding(.horizontal, Self.inset)
                .padding(.vertical, 5)
        }
    }
}

struct TileButtonStyle: ButtonStyle {
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        HoverSurface(configuration: configuration, cornerRadius: 10) { theme in
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(destructive ? theme.ad : theme.text)
                .frame(maxWidth: .infinity)
                .padding(.top, 13)
                .padding(.bottom, 10)
                .padding(.horizontal, 4)
        }
    }
}

/// Hover, press and disabled looks shared by all quiet buttons.
private struct HoverSurface<Label: View>: View {
    let configuration: ButtonStyleConfiguration
    let cornerRadius: CGFloat
    @ViewBuilder let label: (Theme) -> Label

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let theme = Theme(scheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        label(theme)
            .background(shape.fill(theme.text.opacity(hovering && isEnabled ? 0.08 : 0)))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
    }
}

struct PlusButton: View {
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PlusIcon()
                .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .frame(width: 15, height: 15)
                .padding(.vertical, 1)
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct PlusIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let inset = rect.width * 0.125
        p.move(to: CGPoint(x: rect.midX, y: rect.minY + inset))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - inset))
        p.move(to: CGPoint(x: rect.minX + inset, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.midY))
        return p
    }
}

// MARK: - Custom switch (shared across hero, app rows, and manage settings)

struct KalmSwitchStyle: ToggleStyle {
    var isHero: Bool = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        SwitchTrackButton(
            configuration: configuration,
            isHero: isHero,
            isDark: scheme == .dark,
            isEnabled: isEnabled,
            reduceMotion: reduceMotion
        )
    }
}

private struct SwitchTrackButton: View {
    let configuration: ToggleStyleConfiguration
    let isHero: Bool
    let isDark: Bool
    let isEnabled: Bool
    let reduceMotion: Bool

    @FocusState private var focused: Bool

    var body: some View {
        let s: CGFloat = isHero ? 1.35 : 1.0
        let w: CGFloat = 38 * s
        let h: CGFloat = 22 * s
        let pad: CGFloat = 2 * s
        let knob: CGFloat = 18 * s
        let travel: CGFloat = 16 * s

        let trackColor: Color = {
            guard configuration.isOn else { return Theme.switchOff }
            if isHero { return Theme.ink }
            return isDark ? Theme.yellow : Theme.ink
        }()
        let knobColor: Color = {
            guard configuration.isOn else { return .white }
            if isHero { return Theme.yellow }
            return isDark ? Theme.ink : .white
        }()

        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(width: w, height: h)
                Circle()
                    .fill(knobColor)
                    .frame(width: knob, height: knob)
                    .offset(x: pad + (configuration.isOn ? travel : 0))
            }
            .overlay(
                Capsule()
                    .stroke(Theme.focusRing, lineWidth: focused ? 2 : 0)
                    .padding(-3)
            )
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1.0, duration: 0.22),
                       value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .focused($focused)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
            .toggleStyle(.switch)
        }
    }
}

struct KalmSwitch: View {
    let label: String
    let isOn: Bool
    let enabled: Bool
    var isHero: Bool = false
    let set: (Bool) -> Void

    var body: some View {
        Toggle(label, isOn: Binding(get: { isOn }, set: set))
            .toggleStyle(KalmSwitchStyle(isHero: isHero))
            .disabled(!enabled)
    }
}
