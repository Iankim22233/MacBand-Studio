#if os(macOS)
import SwiftUI
import AppKit
import AVFoundation

/// The opening animation: the MacBand icon in front of a glowing gradient orb, ringed by an equalizer and pulses that follow the startup sound,
/// zooming in and slowly dissolving into the main window. Click or press Esc / Space / Return to skip it.
@MainActor
enum StartupIntro {
    static let enabledKey = "showStartupIntro"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
    private static var consumed = false

    /// How long it lasts: as long as the startup sound (between 4.5 and 7 seconds), or 4.5 without one.
    static var duration: Double {
        if StartupSound.enabled, let d = StartupSound.duration { return min(7, max(4.5, d)) }
        return 4.5
    }

    /// Once per launch, when it is switched on and the app wasn't started with a developer flag (tests, demos).
    static func shouldShowAtLaunch() -> Bool {
        guard !consumed else { return false }
        consumed = true
        if CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) { return false }
        return enabled
    }
}

/// How the animation moves in time (`p` is how far through it we are, 0…1). Kept apart from the drawing so it can be checked.
enum SplashTimeline {
    static func smooth(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
    static func easeOutBack(_ x: Double) -> Double { let c = min(1, max(0, x)); let c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * pow(c - 1, 3) + c1 * pow(c - 1, 2) }

    /// The whole picture's opacity: in quickly, held, then a slow dissolve into the app over the last 40%.
    static func opacity(_ p: Double) -> Double { smooth(p / 0.06) * (1 - smooth((p - 0.6) / 0.4)) }
    /// The zoom of the icon: pops in with a little overshoot, keeps drifting closer, then rushes towards you as it dissolves.
    static func zoom(_ p: Double) -> Double {
        let pop = 0.55 + 0.45 * easeOutBack(p / 0.3)
        let drift = 1 + 0.28 * (1 - pow(1 - min(1, max(0, p)), 2))
        let rush = 1 + 0.55 * pow(smooth((p - 0.62) / 0.38), 2)
        return pop * drift * rush
    }
    static func iconOpacity(_ p: Double) -> Double { smooth(p / 0.1) }
    static func titleOpacity(_ p: Double) -> Double { smooth((p - 0.28) / 0.14) }
    static func orbGrowth(_ p: Double) -> Double { 0.25 + 0.75 * smooth(p / 0.25) }
}

struct SplashArt: View {
    let t: Double
    let duration: Double
    var level: Double = 0.4                      // how loud the startup sound is right now, 0…1 (the pulses follow it)

    nonisolated(unsafe) static let icon: NSImage = {
        if let u = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let i = NSImage(contentsOf: u) { return i }
        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.icns")
        if let i = NSImage(contentsOf: dev) { return i }
        return NSApplication.shared.applicationIconImage
    }()

    static let palette: [Color] = [
        Color(red: 1.00, green: 0.31, blue: 0.36), Color(red: 1.00, green: 0.25, blue: 0.66),
        Color(red: 0.62, green: 0.30, blue: 1.00), Color(red: 0.25, green: 0.48, blue: 1.00),
        Color(red: 0.20, green: 0.80, blue: 0.95), Color(red: 1.00, green: 0.31, blue: 0.36),
    ]

    var body: some View { Canvas { ctx, size in Self.draw(ctx, size, t, duration, level) } }

    private static func rnd(_ i: Int, _ k: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: i &* 7919 &+ k &* 104729 &+ 12345)
        x ^= x << 13; x ^= x >> 7; x ^= x << 17
        return Double(x % 10_000) / 10_000
    }

    static func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ duration: Double, _ level: Double) {
        var ctx = ctx
        let p = min(1, max(0, t / max(0.1, duration)))
        let D = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2 - D * 0.03)
        let zoom = SplashTimeline.zoom(p)
        let pulse = 1 + 0.035 * sin(t * 2.4) + 0.12 * level
        let lv = 0.25 + 0.75 * level

        // night sky, lit from the middle
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.015, green: 0.015, blue: 0.035)))
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Color(red: 0.16, green: 0.07, blue: 0.22).opacity(0.55), .clear]), center: c, startRadius: 0, endRadius: D * 0.85))

        // the orb behind the icon: a slowly turning gradient with a soft glow, growing in
        let orbR = D * 0.235 * SplashTimeline.orbGrowth(p) * pulse * (1 + 0.38 * (zoom - 1))
        let spin = Angle.radians(t * 0.45)
        let disc = Path(ellipseIn: CGRect(x: c.x - orbR, y: c.y - orbR, width: orbR * 2, height: orbR * 2))
        let glowR = orbR * 1.18
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: D * 0.06))
            l.opacity = 0.55 + 0.35 * lv
            l.fill(Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                   with: .conicGradient(Gradient(colors: palette), center: c, angle: spin))
        }
        ctx.fill(disc, with: .conicGradient(Gradient(colors: palette), center: c, angle: spin))
        ctx.fill(disc, with: .radialGradient(Gradient(colors: [.clear, Color.black.opacity(0.55)]), center: c, startRadius: orbR * 0.45, endRadius: orbR))     // depth
        ctx.fill(disc, with: .radialGradient(Gradient(colors: [Color.white.opacity(0.38), .clear]),
                                             center: CGPoint(x: c.x - orbR * 0.35, y: c.y - orbR * 0.4), startRadius: 0, endRadius: orbR * 0.8))                // highlight
        ctx.stroke(disc, with: .color(.white.opacity(0.28)), lineWidth: max(1, D * 0.003))

        // pulses leaving the orb
        for k in 0..<4 {
            let ph = (t * 0.5 + Double(k) / 4).truncatingRemainder(dividingBy: 1)
            let r = orbR * (1.04 + 1.05 * ph)
            let a = pow(1 - ph, 2) * (0.25 + 0.5 * lv)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .color(.white.opacity(a)), lineWidth: max(1, D * 0.004 * (1 - ph)))
        }

        // an equalizer ring
        let bars = 84
        let ringIn = SplashTimeline.smooth(p / 0.25)
        for i in 0..<bars {
            let ang = Double(i) / Double(bars) * 2 * .pi - .pi / 2
            let wave = abs(sin(Double(i) * 0.55 + t * 3.1) * sin(Double(i) * 0.19 - t * 1.7)) * 0.75 + 0.25 * abs(sin(Double(i) * 1.3 + t * 5))
            let len = D * 0.075 * (0.18 + wave) * (0.35 + 1.5 * lv) * ringIn
            let r0 = orbR * 1.08, r1 = r0 + len
            var line = Path()
            line.move(to: CGPoint(x: c.x + cos(ang) * r0, y: c.y + sin(ang) * r0))
            line.addLine(to: CGPoint(x: c.x + cos(ang) * r1, y: c.y + sin(ang) * r1))
            let col = palette[i * (palette.count - 1) / bars]
            ctx.stroke(line, with: .color(col.opacity(0.9)), style: StrokeStyle(lineWidth: max(1.5, D * 0.0075), lineCap: .round))
        }

        // sparks drifting round on their own orbits
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 1.2))
            for i in 0..<64 {
                let orbit = orbR * (1.15 + 1.5 * rnd(i, 1))
                let ang = rnd(i, 2) * 2 * .pi + t * (0.12 + 0.35 * rnd(i, 3)) * (rnd(i, 4) < 0.5 ? 1 : -1)
                let tw = 0.35 + 0.65 * abs(sin(t * (1 + 2 * rnd(i, 5)) + rnd(i, 6) * 6))
                let s = D * (0.004 + 0.009 * rnd(i, 7)) * (0.7 + 0.6 * level)
                let pt = CGPoint(x: c.x + cos(ang) * orbit * 1.1, y: c.y + sin(ang) * orbit * 0.82)
                l.fill(Path(ellipseIn: CGRect(x: pt.x - s, y: pt.y - s, width: s * 2, height: s * 2)),
                       with: .color(palette[i % (palette.count - 1)].opacity(tw * 0.9)))
            }
        }
        for i in 0..<7 {                                                // a few notes floating up
            let ph = (t * (0.08 + 0.05 * rnd(i, 11)) + rnd(i, 12)).truncatingRemainder(dividingBy: 1)
            let x = c.x + (rnd(i, 13) - 0.5) * D * 0.95 + sin(ph * 6 + Double(i)) * D * 0.02
            let y = c.y + D * 0.5 - ph * D * 1.0
            let a = sin(ph * .pi) * 0.55
            let note = ctx.resolve(Text(i % 2 == 0 ? "♪" : "♫").font(.system(size: D * (0.035 + 0.03 * rnd(i, 14)), weight: .bold)).foregroundColor(.white.opacity(a)))
            ctx.draw(note, at: CGPoint(x: x, y: y))
        }

        // the icon, zooming in
        let iconSide = D * 0.27 * zoom
        let sway = Angle.degrees(sin(t * 1.3) * 2.2 * (1 - p * 0.6))
        var ic = ctx
        ic.translateBy(x: c.x, y: c.y); ic.rotate(by: sway); ic.translateBy(x: -c.x, y: -c.y)
        ic.opacity = SplashTimeline.iconOpacity(p)
        ic.drawLayer { l in
            l.addFilter(.shadow(color: Color(red: 1, green: 0.3, blue: 0.45).opacity(0.75), radius: D * 0.045, x: 0, y: 0))
            l.draw(l.resolve(Image(nsImage: icon)), in: CGRect(x: c.x - iconSide / 2, y: c.y - iconSide / 2, width: iconSide, height: iconSide))
        }

        // the name
        let name = ctx.resolve(Text("MacBand Studio").font(.system(size: D * 0.05, weight: .semibold, design: .rounded)).kerning(D * 0.012)
            .foregroundColor(.white.opacity(0.92 * SplashTimeline.titleOpacity(p))))
        ctx.draw(name, at: CGPoint(x: c.x, y: size.height - D * 0.07))
    }

}

/// Covers the main window while the animation plays, then fades away into it.
struct SplashOverlay: View {
    let duration: Double
    let onDone: () -> Void
    @State private var t0 = Date()
    @State private var skipAt: Date?
    @FocusState private var focused: Bool
    private let skipLength = 0.35

    var body: some View {
        SwiftUI.TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(t0)
            let skip = skipAt.map { 1 - min(1, tl.date.timeIntervalSince($0) / skipLength) } ?? 1
            SplashArt(t: t, duration: duration, level: StartupSound.level)
                .opacity(SplashTimeline.opacity(t / duration) * skip)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { skipAt = skipAt ?? Date() }
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress { key in
            if [.escape, .space, .return].contains(key.key) { skipAt = skipAt ?? Date(); return .handled }
            return .ignored
        }
        .onAppear { t0 = Date(); focused = true }
        .task(id: skipAt) {
            let wait = skipAt == nil ? max(0, duration - Date().timeIntervalSince(t0)) : skipLength
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            if !Task.isCancelled { onDone() }
        }
        .accessibilityLabel("MacBand Studio is starting. Press Escape to skip.")
    }
}
#endif
