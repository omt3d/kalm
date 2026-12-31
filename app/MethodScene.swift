import SwiftUI

enum EffectiveMode: Equatable {
    case main, backup, off

    static func resolve(masterOn: Bool, ownRole: Method, otherRole: Method) -> EffectiveMode {
        if !masterOn || ownRole == .off || ownRole == .unknown { return .off }
        if ownRole == .main || otherRole == .off || otherRole == .unknown { return .main }
        return .backup
    }
}

// MARK: - Pure scene animation math (6 s loop, cubic-bezier(0.2, 0.8, 0.2, 1.0))

struct SceneFrame: Equatable {
    var winOpacity: Double = 1
    var hitOpacity: Double = 0
    var hitScale: CGFloat = 1
    var krOffsetY: CGFloat = 0
    var usOffsetY: CGFloat = 17
    var usOpacity: Double = 0
    var bannerOffsetY: CGFloat = 0
    var adOpacity: Double = 1
    var adScale: CGFloat = 1
    var emptyOpacity: Double = 0
}

private func cubicBezier02_08_02_1(_ x: Double) -> Double {
    if x <= 0 { return 0 }
    if x >= 1 { return 1 }
    let x1 = 0.2, y1 = 0.8, x2 = 0.2, y2 = 1.0
    func bx(_ u: Double) -> Double {
        let m = 1 - u
        return 3 * m * m * u * x1 + 3 * m * u * u * x2 + u * u * u
    }
    func dbx(_ u: Double) -> Double {
        let m = 1 - u
        return 3 * m * m * x1 + 6 * m * u * (x2 - x1) + 3 * u * u * (1 - x2)
    }
    func by(_ u: Double) -> Double {
        let m = 1 - u
        return 3 * m * m * u * y1 + 3 * m * u * u * y2 + u * u * u
    }
    var lo = 0.0, hi = 1.0, u = x
    for _ in 0..<8 {
        let err = bx(u) - x
        if abs(err) < 1e-7 { break }
        if err < 0 { lo = u } else { hi = u }
        let d = dbx(u)
        if abs(d) > 1e-6 {
            let next = u - err / d
            u = (next > lo && next < hi) ? next : 0.5 * (lo + hi)
        } else {
            u = 0.5 * (lo + hi)
        }
    }
    return by(u)
}

private func ramp(_ p: Double, from a: Double, to b: Double, eased: Bool = true) -> Double {
    if p <= a { return 0 }
    if p >= b { return 1 }
    let raw = (p - a) / (b - a)
    return eased ? cubicBezier02_08_02_1(raw) : raw
}

private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}

let methodLoopDuration: TimeInterval = 6.0

/// Pure mapping `(elapsed, mode) -> SceneFrame`, ported from `play()` in `ui-mock.html`.
func methodSceneFrame(kind: MethodKind, elapsed: TimeInterval, mode: EffectiveMode) -> SceneFrame {
    guard mode != .off else { return SceneFrame() }

    let wrapped = elapsed.truncatingRemainder(dividingBy: methodLoopDuration)
    let p = max(0, min(1, (wrapped < 0 ? wrapped + methodLoopDuration : wrapped) / methodLoopDuration))
    let t = (mode == .main) ? 0.16 : 0.46
    let e = t + 0.07

    var f = SceneFrame()

    // .win opacity: 0->1 (0..0.05), 1 (0.05..0.95), 1->0 (0.95..1.0), linear
    if p < 0.05 {
        f.winOpacity = ramp(p, from: 0, to: 0.05, eased: false)
    } else if p > 0.95 {
        f.winOpacity = 1 - ramp(p, from: 0.95, to: 1.0, eased: false)
    } else {
        f.winOpacity = 1
    }

    // .hit flash: fade/scale in (t-0.05..t), hold (t..t+0.04), fade/scale out (t+0.04..e+0.03)
    if p < t - 0.05 {
        f.hitOpacity = 0
        f.hitScale = 0.9
    } else if p < t {
        let k = ramp(p, from: t - 0.05, to: t)
        f.hitOpacity = k
        f.hitScale = CGFloat(lerp(0.9, 1.0, k))
    } else if p < t + 0.04 {
        f.hitOpacity = 1
        f.hitScale = 1.0
    } else if p < e + 0.03 {
        let k = ramp(p, from: t + 0.04, to: e + 0.03)
        f.hitOpacity = 1 - k
        f.hitScale = CGFloat(lerp(1.0, 0.95, k))
    } else {
        f.hitOpacity = 0
        f.hitScale = 0.95
    }

    if kind == .country {
        f.usOpacity = 1
        let flip = ramp(p, from: t - 0.06, to: t)
        f.krOffsetY = CGFloat(lerp(0, -17, flip))
        f.usOffsetY = CGFloat(lerp(17, 0, flip))
        let slide = ramp(p, from: t + 0.04, to: e + 0.05)
        f.bannerOffsetY = CGFloat(lerp(0, 64, slide))
    } else {
        let hideAd = ramp(p, from: t + 0.01, to: e)
        f.adOpacity = 1 - hideAd
        f.adScale = CGFloat(lerp(1.0, 0.94, hideAd))
        f.emptyOpacity = ramp(p, from: t + 0.03, to: e + 0.02)
    }
    return f
}

// MARK: - Per-card loop tracker

struct CardAnimTracker: Equatable {
    var initialized = false
    var lastMasterOn = false
    var lastOwnRole: Method = .unknown
    var startDate = Date()
    var activeMode: EffectiveMode = .off
    var pendingMode: EffectiveMode?
    var switchDate: Date?

    mutating func update(ready: Bool, masterOn: Bool, ownRole: Method, otherRole: Method, now: Date, still: Bool) {
        guard ready else { return }
        if let pending = pendingMode, let boundary = switchDate, now >= boundary {
            activeMode = pending
            startDate = boundary
            pendingMode = nil
            switchDate = nil
        }
        let wanted = EffectiveMode.resolve(masterOn: masterOn, ownRole: ownRole, otherRole: otherRole)
        if !initialized || masterOn != lastMasterOn || ownRole != lastOwnRole {
            initialized = true
            lastMasterOn = masterOn
            lastOwnRole = ownRole
            activeMode = wanted
            pendingMode = nil
            switchDate = nil
            startDate = now
            return
        }
        if wanted == activeMode {
            pendingMode = nil
            switchDate = nil
            return
        }
        if wanted == pendingMode {
            return
        }
        if still || activeMode == .off {
            activeMode = wanted
            pendingMode = nil
            switchDate = nil
            startDate = now
            return
        }
        let elapsed = max(0, now.timeIntervalSince(startDate))
        let loops = floor(elapsed / methodLoopDuration)
        pendingMode = wanted
        switchDate = startDate.addingTimeInterval((loops + 1) * methodLoopDuration)
    }

    func resolveFrame(at now: Date, fallback: EffectiveMode, still: Bool) -> (EffectiveMode, TimeInterval) {
        if still {
            let mode = initialized ? (pendingMode ?? activeMode) : fallback
            return (mode, methodLoopDuration * 0.75)
        }
        guard initialized else {
            return (fallback, 0)
        }
        if let pending = pendingMode, let boundary = switchDate, now >= boundary {
            return (pending, now.timeIntervalSince(boundary))
        }
        return (activeMode, max(0, now.timeIntervalSince(startDate)))
    }
}

// MARK: - Sparse timeline schedule (ticks ~30 fps only while elements move)

private let sceneFrameStep: TimeInterval = 1.0 / 30.0
private let sceneScheduleEps: TimeInterval = 1e-4

func methodMovingIntervals(kind: MethodKind, mode: EffectiveMode) -> [(Double, Double)] {
    guard mode != .off else { return [] }
    let t = (mode == .main) ? 0.16 : 0.46
    let e = t + 0.07
    let d = methodLoopDuration
    if kind == .country {
        return [
            (0.00 * d, 0.05 * d),
            ((t - 0.06) * d, t * d),
            ((t + 0.04) * d, (e + 0.05) * d),
            (0.95 * d, 1.00 * d),
        ]
    }
    return [
        (0.00 * d, 0.05 * d),
        ((t - 0.05) * d, t * d),
        ((t + 0.01) * d, (e + 0.03) * d),
        (0.95 * d, 1.00 * d),
    ]
}

struct MethodSceneSchedule: TimelineSchedule, Equatable {
    let kind: MethodKind
    let tracker: CardAnimTracker
    let fallbackMode: EffectiveMode
    let paused: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(schedule: self, current: startDate, started: false)
    }

    struct Entries: Sequence, IteratorProtocol {
        let schedule: MethodSceneSchedule
        var current: Date
        var started: Bool

        mutating func next() -> Date? {
            if !started {
                started = true
                return current
            }
            guard let nextDate = schedule.nextTick(after: current) else { return nil }
            current = nextDate
            return nextDate
        }
    }

    func nextTick(after date: Date) -> Date? {
        guard !paused, tracker.initialized else { return nil }

        let mode: EffectiveMode
        let origin: Date
        var limit: Date?

        if let pending = tracker.pendingMode, let boundary = tracker.switchDate {
            if date < boundary.addingTimeInterval(-sceneScheduleEps) {
                mode = tracker.activeMode
                origin = tracker.startDate
                limit = boundary
            } else {
                mode = pending
                origin = boundary
            }
        } else {
            mode = tracker.activeMode
            origin = tracker.startDate
        }

        if mode == .off {
            return limit
        }

        let intervals = methodMovingIntervals(kind: kind, mode: mode)
        let elapsed = max(0, date.timeIntervalSince(origin))
        let d = methodLoopDuration
        let loopIndex = floor(elapsed / d)
        let inLoop = elapsed - loopIndex * d

        var nextInLoop: Double?
        var loopOffset = loopIndex * d

        for (segStart, segEnd) in intervals {
            if inLoop < segStart - sceneScheduleEps {
                nextInLoop = min(segStart + sceneFrameStep, segEnd)
                break
            } else if inLoop < segEnd - sceneScheduleEps {
                nextInLoop = min(inLoop + sceneFrameStep, segEnd)
                break
            }
        }
        if nextInLoop == nil {
            loopOffset = (loopIndex + 1) * d
            nextInLoop = min(intervals[0].0 + sceneFrameStep, intervals[0].1)
        }

        var candidate = origin.addingTimeInterval(loopOffset + nextInLoop!)
        if let limit, candidate >= limit.addingTimeInterval(-sceneScheduleEps) {
            candidate = limit
        }
        let minNext = date.addingTimeInterval(1e-3)
        return candidate > minNext ? candidate : minNext
    }
}

// MARK: - Method card & scene views

private let hitBadgeImage = kalmHitBadgeImage(size: 30)

struct MethodCardView: View, Equatable {
    let kind: MethodKind
    let role: Method
    let otherRole: Method
    let masterOn: Bool
    let broken: Bool // needs repair, as opposed to switched off by the user
    let tracker: CardAnimTracker
    let paused: Bool
    let forceStill: Bool
    let controlsEnabled: Bool
    let onSelect: (Method) -> Void

    static func == (lhs: MethodCardView, rhs: MethodCardView) -> Bool {
        lhs.kind == rhs.kind &&
        lhs.role == rhs.role &&
        lhs.otherRole == rhs.otherRole &&
        lhs.masterOn == rhs.masterOn &&
        lhs.broken == rhs.broken &&
        lhs.tracker == rhs.tracker &&
        lhs.paused == rhs.paused &&
        lhs.forceStill == rhs.forceStill &&
        lhs.controlsEnabled == rhs.controlsEnabled
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { kind == .country ? L10n.methodCountry : L10n.methodAdfit }
    private var otherTitle: String { kind == .country ? L10n.methodAdfit : L10n.methodCountry }

    private var tagText: String {
        if !masterOn { return broken ? L10n.tagBroken : L10n.tagPaused }
        switch role {
        case .main:
            return L10n.tagAlwaysActive
        case .backup:
            let solo = (otherRole == .off || otherRole == .unknown)
            return solo ? L10n.tagAlwaysActive : L10n.tagBackupFor(otherTitle)
        case .off, .unknown:
            return L10n.stateOff
        }
    }

    private var caption: (String, String) {
        if role == .off {
            return (L10n.offCapTitle, L10n.offCapSub)
        }
        return kind == .country
            ? (L10n.countryCapTitle, L10n.countryCapSub)
            : (L10n.adfitCapTitle, L10n.adfitCapSub)
    }

    var body: some View {
        let theme = Theme(scheme)
        let isStill = reduceMotion || forceStill
        let fallbackMode = EffectiveMode.resolve(masterOn: masterOn, ownRole: role, otherRole: otherRole)
        let isPaused = paused || isStill || (fallbackMode == .off && tracker.pendingMode == nil && tracker.activeMode == .off)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(theme.text)
                Spacer(minLength: 4)
                tagView(theme: theme)
            }
            .padding(.bottom, 10)

            MethodSceneHost(
                kind: kind,
                isOffRole: role == .off,
                fallbackMode: fallbackMode,
                tracker: tracker,
                paused: isPaused,
                isStill: isStill,
                theme: theme
            )
            .accessibilityHidden(true)

            let cap = caption
            VStack(alignment: .leading, spacing: 2) {
                Text(cap.0)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(cap.1)
                    .font(.system(size: 12))
                    .foregroundColor(theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 38, alignment: .topLeading)
            .padding(.top, 10)
            .padding(.bottom, 12)

            MethodRolePicker(
                methodTitle: title,
                selected: role,
                enabled: controlsEnabled,
                onSelect: onSelect
            )
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardSurface(theme: theme))
    }

    @ViewBuilder
    private func tagView(theme: Theme) -> some View {
        let label = Text(tagText)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)

        switch role {
        case .main:
            label
                .foregroundColor(Theme.ink)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.yellow))
        case .backup:
            label
                .foregroundColor(theme.text)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.backupBorder, lineWidth: 1))
        case .off, .unknown:
            label
                .foregroundColor(theme.text)
                .background(RoundedRectangle(cornerRadius: 6).fill(theme.line))
        }
    }

    private func cardSurface(theme: Theme) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        let fill: Color, border: Color
        switch role {
        case .main: (fill, border) = (theme.wash, Theme.mainBorder)
        case .backup: (fill, border) = (theme.card, Theme.backupBorder)
        case .off, .unknown: (fill, border) = (theme.card.opacity(0), theme.line)
        }
        return shape.fill(fill)
            .overlay(shape.strokeBorder(border, style: StrokeStyle(lineWidth: 2, dash: role == .backup ? [6, 4] : [])))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: role)
    }
}

/// Isolates timeline ticks so only the mini scene updates during moving segments.
private struct MethodSceneHost: View {
    let kind: MethodKind
    let isOffRole: Bool
    let fallbackMode: EffectiveMode
    let tracker: CardAnimTracker
    let paused: Bool
    let isStill: Bool
    let theme: Theme

    var body: some View {
        let schedule = MethodSceneSchedule(
            kind: kind,
            tracker: tracker,
            fallbackMode: fallbackMode,
            paused: paused
        )
        TimelineView(schedule) { ctx in
            let (mode, elapsed) = tracker.resolveFrame(at: ctx.date, fallback: fallbackMode, still: isStill)
            let frame = methodSceneFrame(kind: kind, elapsed: elapsed, mode: mode)
            MethodSceneCanvas(kind: kind, isOffRole: isOffRole, frame: frame, theme: theme)
                .equatable()
        }
    }
}

/// The mini window starts 14 pt down and runs past the scene's bottom edge.
private enum SceneSize {
    static let height: CGFloat = 176
    static let row: CGFloat = 30
    static let banner: CGFloat = 44
    static let bannerTop = height - 14 - banner
}

private struct MethodSceneCanvas: View, Equatable {
    let kind: MethodKind
    let isOffRole: Bool
    let frame: SceneFrame
    let theme: Theme

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10)
                .fill(theme.well)

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(theme.chat)
                    .shadow(color: .black.opacity(0.12), radius: 2.5, x: 0, y: 1)

                VStack(spacing: 0) {
                    // Window header (.wt)
                    HStack {
                        Text(L10n.sceneChats)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.text)
                        Spacer()
                        if kind == .country {
                            ZStack {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(Theme.ink)
                                Text("KR")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(Theme.yellow)
                                    .offset(y: frame.krOffsetY)
                                Text("US")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(Theme.yellow)
                                    .opacity(frame.usOpacity)
                                    .offset(y: frame.usOffsetY)
                            }
                            .frame(width: 30, height: 17)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)

                    // 5 chat rows (.r)
                    SceneChatRows(theme: theme)
                        .equatable()
                    Spacer(minLength: 0)
                }
                .frame(height: min(SceneSize.height, SceneSize.bannerTop + max(0, frame.bannerOffsetY)), alignment: .top)
                .clipped()

                // Bottom ad banner slot (.ban), flush with the visible bottom
                ZStack {
                    theme.chat

                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(theme.sub, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .overlay(
                            Text(L10n.sceneEmptyBanner)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(theme.sub)
                        )
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .opacity(frame.emptyOpacity)

                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.ad)
                        .overlay(
                            Text(L10n.sceneAd)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(theme.isDark ? Theme.ink : .white)
                        )
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .scaleEffect(frame.adScale)
                        .opacity(frame.adOpacity)

                    Image(nsImage: hitBadgeImage)
                        .resizable()
                        .frame(width: 30, height: 30)
                        .scaleEffect(frame.hitScale)
                        .opacity(frame.hitOpacity)
                }
                .frame(width: 216, height: SceneSize.banner)
                .offset(y: SceneSize.bannerTop + frame.bannerOffsetY)
            }
            .frame(width: 216, height: SceneSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .saturation(isOffRole ? 0.75 : 1.0)
            .opacity(frame.winOpacity)
            .offset(y: 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: SceneSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct SceneChatRows: View, Equatable {
    let theme: Theme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { idx in
                SceneChatRow(odd: idx.isMultiple(of: 2), theme: theme)
            }
        }
    }
}

private struct SceneChatRow: View {
    let odd: Bool
    let theme: Theme

    var body: some View {
        // Available skeleton width: 216 - 20 (padding) - 21 (avatar) - 8 (gap) = 167
        let topW: CGFloat = odd ? 57 : 77
        let botW: CGFloat = odd ? 104 : 134
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 8)
                .fill(theme.sky)
                .frame(width: 21, height: 21)
            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.bone.opacity(0.9))
                    .frame(width: topW, height: 5)
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.bone.opacity(0.9))
                    .frame(width: botW, height: 5)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: SceneSize.row)
    }
}

// MARK: - 3-way Main / Backup / Off control

struct MethodRolePicker: View {
    let methodTitle: String
    let selected: Method
    let enabled: Bool
    let onSelect: (Method) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let options: [Method] = [.main, .backup, .off]

    private var selectedIndex: Int? {
        Self.options.firstIndex(of: selected)
    }

    var body: some View {
        let theme = Theme(scheme)
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9)
                .fill(theme.well)
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(theme.line, lineWidth: 1)
                )

            GeometryReader { geo in
                let innerW = max(0, geo.size.width - 6)
                let thumbW = innerW / 3
                if let idx = selectedIndex {
                    thumbView(theme: theme)
                        .frame(width: thumbW, height: max(0, geo.size.height - 6))
                        .offset(x: 3 + CGFloat(idx) * thumbW, y: 3)
                        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1.0, duration: 0.25),
                                   value: selected)
                }
            }

            HStack(spacing: 0) {
                ForEach(Self.options, id: \.self) { opt in
                    RoleSegmentButton(
                        methodTitle: methodTitle,
                        option: opt,
                        isSelected: selected == opt,
                        enabled: enabled,
                        theme: theme
                    ) {
                        if selected != opt { onSelect(opt) }
                    }
                }
            }
            .padding(3)
        }
        .frame(height: 34)
        .opacity(enabled ? 1 : 0.5)
    }

    @ViewBuilder
    private func thumbView(theme: Theme) -> some View {
        switch selected {
        case .main:
            RoundedRectangle(cornerRadius: 7)
                .fill(Theme.yellow)
        case .backup:
            RoundedRectangle(cornerRadius: 7)
                .fill(theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Theme.backupBorder, lineWidth: 1.5)
                )
        case .off, .unknown:
            RoundedRectangle(cornerRadius: 7)
                .fill(Theme.switchOff)
        }
    }
}

private struct RoleSegmentButton: View {
    let methodTitle: String
    let option: Method
    let isSelected: Bool
    let enabled: Bool
    let theme: Theme
    let action: () -> Void

    @FocusState private var focused: Bool

    private var optionTitle: String {
        switch option {
        case .main: return L10n.methodMain
        case .backup: return L10n.methodBackup
        case .off, .unknown: return L10n.methodOff
        }
    }

    private var foreground: Color {
        if isSelected && (option == .main || option == .off) {
            return Theme.ink
        }
        return theme.text
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                RoleCircleIcon(role: option, color: foreground)
                    .frame(width: 11, height: 11)
                Text(optionTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(foreground)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Theme.focusRing, lineWidth: focused ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .focused($focused)
        .disabled(!enabled)
        .accessibilityLabel("\(methodTitle), \(optionTitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RoleCircleIcon: View {
    let role: Method
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let scale = s / 12.0
            switch role {
            case .main:
                Circle()
                    .fill(color)
                    .padding(0.5 * scale)
            case .backup:
                ZStack {
                    Circle()
                        .strokeBorder(color, lineWidth: 1.5 * scale)
                        .padding(0.55 * scale)
                    RightHalfDisc()
                        .fill(color)
                        .padding(1.3 * scale)
                }
            case .off, .unknown:
                Circle()
                    .strokeBorder(color, lineWidth: 1.5 * scale)
                    .padding(0.55 * scale)
            }
        }
    }
}

private struct RightHalfDisc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.closeSubpath()
        return p
    }
}
