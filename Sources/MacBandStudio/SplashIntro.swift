#if os(macOS)
import SwiftUI
import AppKit
import AVFoundation

/// The opening animation: a waveform of the startup sound slices across the middle of the screen behind the MacBand icon, which zooms in
/// while the picture slowly dissolves into the main window. Click or press Esc / Space / Return to skip it.
@MainActor
enum StartupIntro {
    static let enabledKey = "showStartupIntro"
    /// The name under the icon is set in Futura (it comes with macOS).
    static let fontName = "Futura-Medium"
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

    /// The waveform the animation draws: the startup sound's own shape when there is one, else a made-up one.
    static func peaks() -> [Float] { StartupSound.enabled ? (StartupSound.peaks(buckets: 240, seconds: duration) ?? SplashArt.syntheticPeaks) : SplashArt.syntheticPeaks }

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
    /// How much of the width the line has cut across, from the middle out (0…1): quick at the start.
    static func sliceReveal(_ p: Double) -> Double { smooth(p / 0.14) }
    /// How tall the waveform stands (0 is a bare line): it opens up once the line has crossed.
    static func barGrowth(_ p: Double) -> Double { smooth((p - 0.05) / 0.2) }
}

struct SplashArt: View {
    let t: Double
    let duration: Double
    var level: Double = 0.4                      // how loud the startup sound is right now, 0…1 (the waveform pulses with it)
    var peaks: [Float] = SplashArt.syntheticPeaks      // the sound's waveform across the animation, 0…1 (a made-up one when there is no sound)

    nonisolated(unsafe) static let icon: NSImage = {
        if let u = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let i = NSImage(contentsOf: u) { return i }
        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.icns")
        if let i = NSImage(contentsOf: dev) { return i }
        return NSApplication.shared.applicationIconImage
    }()

    static let palette: [Color] = [
        Color(red: 1.00, green: 0.31, blue: 0.36), Color(red: 1.00, green: 0.25, blue: 0.66),
        Color(red: 0.62, green: 0.30, blue: 1.00), Color(red: 0.25, green: 0.48, blue: 1.00),
        Color(red: 0.20, green: 0.80, blue: 0.95),
    ]
    static func colour(at x: Double) -> Color {                      // along the palette, 0…1
        let f = min(0.9999, max(0, x)) * Double(palette.count - 1)
        let i = Int(f), m = f - Double(i)
        let a = NSColor(palette[i]).usingColorSpace(.sRGB)!, b = NSColor(palette[i + 1]).usingColorSpace(.sRGB)!
        return Color(red: a.redComponent + (b.redComponent - a.redComponent) * m, green: a.greenComponent + (b.greenComponent - a.greenComponent) * m,
                     blue: a.blueComponent + (b.blueComponent - a.blueComponent) * m)
    }

    /// Something that looks like speech or music, for when there is no sound to take the shape from.
    static let syntheticPeaks: [Float] = (0..<240).map { i in
        let x = Double(i) / 240
        let env = 0.25 + 0.75 * abs(sin(x * 9.0 + 0.6)) * (0.55 + 0.45 * sin(x * 23))
        return Float(min(1, max(0.05, env * (0.6 + 0.4 * abs(sin(Double(i) * 1.7))))))
    }

    var body: some View { Canvas { ctx, size in Self.draw(ctx, size, t, duration, level, peaks) } }

    static func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ duration: Double, _ level: Double, _ peaks: [Float]) {
        var ctx = ctx
        let p = min(1, max(0, t / max(0.1, duration)))
        let W = size.width, H = size.height, D = min(W, H)
        let c = CGPoint(x: W / 2, y: H / 2 - D * 0.02)
        let zoom = SplashTimeline.zoom(p)
        let lv = 0.25 + 0.75 * level

        // night, with a band of colour lying across the middle
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.015, green: 0.015, blue: 0.035)))
        let band = SplashTimeline.sliceReveal(p)
        let grow = SplashTimeline.barGrowth(p)
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: D * 0.07))
            l.opacity = 0.30 + 0.25 * lv
            let h = D * 0.22 * grow
            l.fill(Path(CGRect(x: W * (0.5 - band / 2), y: c.y - h / 2, width: W * band, height: h)),
                   with: .linearGradient(Gradient(colors: palette), startPoint: CGPoint(x: 0, y: c.y), endPoint: CGPoint(x: W, y: c.y)))
        }

        // the waveform slicing through the middle: a line that cuts across from the centre outwards, then opens into the sound
        let n = 200
        let slot = W / Double(n)
        let barW = max(2, slot * 0.58)
        let maxH = D * 0.30
        let fall = 1 - 0.55 * SplashTimeline.smooth((p - 0.62) / 0.38)                   // settles back as it dissolves
        let playX = W * min(1, p / 0.92)
        let half = band * W / 2
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            l.opacity = 0.7
            for i in 0..<n { Self.bar(&l, i, n, slot, barW, c, maxH, grow * fall, playX, half, t, lv, peaks, W, glow: true) }
        }
        for i in 0..<n { Self.bar(&ctx, i, n, slot, barW, c, maxH, grow * fall, playX, half, t, lv, peaks, W, glow: false) }
        // the line they stand on, and a bright edge where the sound has got to
        var line = Path(); line.move(to: CGPoint(x: W * (0.5 - band / 2), y: c.y)); line.addLine(to: CGPoint(x: W * (0.5 + band / 2), y: c.y))
        ctx.stroke(line, with: .linearGradient(Gradient(colors: palette.map { $0.opacity(0.9) }), startPoint: CGPoint(x: 0, y: c.y), endPoint: CGPoint(x: W, y: c.y)), lineWidth: max(1.5, D * 0.003))
        if p < 0.95, abs(playX - W / 2) <= half {                                    // (once the line has cut across as far as the sound has got)
            let streak = maxH * (0.55 + 0.6 * lv) * max(0.25, grow)
            var edge = Path(); edge.move(to: CGPoint(x: playX, y: c.y - streak)); edge.addLine(to: CGPoint(x: playX, y: c.y + streak))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: 5))
                l.stroke(edge, with: .color(.white.opacity(0.9)), lineWidth: max(2, D * 0.006))
            }
            ctx.stroke(edge, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white, .white.opacity(0)]), startPoint: CGPoint(x: playX, y: c.y - streak), endPoint: CGPoint(x: playX, y: c.y + streak)), lineWidth: max(1.5, D * 0.003))
        }

        // the icon, zooming in
        let iconSide = D * 0.30 * zoom
        let sway = Angle.degrees(sin(t * 1.3) * 2.2 * (1 - p * 0.6))
        var ic = ctx
        ic.translateBy(x: c.x, y: c.y); ic.rotate(by: sway); ic.translateBy(x: -c.x, y: -c.y)
        ic.opacity = SplashTimeline.iconOpacity(p)
        ic.drawLayer { l in
            l.addFilter(.shadow(color: Color(red: 1, green: 0.3, blue: 0.45).opacity(0.7), radius: D * 0.04, x: 0, y: 0))
            l.draw(l.resolve(Image(nsImage: icon)), in: CGRect(x: c.x - iconSide / 2, y: c.y - iconSide / 2, width: iconSide, height: iconSide))
        }

        // the name
        let titleFont: Font = NSFont(name: StartupIntro.fontName, size: 12) != nil ? .custom(StartupIntro.fontName, size: D * 0.055) : .system(size: D * 0.05, weight: .semibold)
        let name = ctx.resolve(Text("MacBand Studio").font(titleFont).kerning(D * 0.012)
            .foregroundColor(.white.opacity(0.92 * SplashTimeline.titleOpacity(p))))
        ctx.draw(name, at: CGPoint(x: c.x, y: min(H - D * 0.07, c.y + D * 0.30 * max(1, zoom * 0.85) + D * 0.05)))
    }

    /// One bar of the waveform: mirrored about the middle, lit up to where the sound has got to, dim beyond.
    private static func bar(_ ctx: inout GraphicsContext, _ i: Int, _ n: Int, _ slot: Double, _ barW: Double, _ c: CGPoint, _ maxH: Double, _ grow: Double,
                            _ playX: Double, _ half: Double, _ t: Double, _ lv: Double, _ peaks: [Float], _ W: Double, glow: Bool) {
        let x = (Double(i) + 0.5) * slot
        guard abs(x - W / 2) <= half else { return }                                 // the line hasn't cut this far yet
        let peak = Double(peaks[min(peaks.count - 1, i * peaks.count / n)])
        let played = x <= playX
        let near = exp(-pow((x - playX) / (W * 0.06), 2))                            // the bars at the edge of the sound jump
        let shimmer = 0.88 + 0.12 * sin(t * 9 + Double(i) * 0.9)
        let h = max(1.5, maxH * (0.05 + 0.95 * peak) * (0.55 + 0.45 * lv) * (1 + 0.45 * near * lv) * shimmer * grow)
        let r = Path(roundedRect: CGRect(x: x - barW / 2, y: c.y - h / 2, width: barW, height: h), cornerRadius: barW / 2)
        ctx.fill(r, with: .color(colour(at: x / W).opacity(glow ? (played ? 0.9 : 0.25) : (played ? 1 : 0.30))))
    }
}

/// Covers the main window while the animation plays, then fades away into it.
struct SplashOverlay: View {
    let duration: Double
    var peaks: [Float] = SplashArt.syntheticPeaks
    let onDone: () -> Void
    @State private var t0 = Date()
    @State private var skipAt: Date?
    @FocusState private var focused: Bool
    private let skipLength = 0.35

    var body: some View {
        SwiftUI.TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(t0)
            let skip = skipAt.map { 1 - min(1, tl.date.timeIntervalSince($0) / skipLength) } ?? 1
            SplashArt(t: t, duration: duration, level: StartupSound.level, peaks: peaks)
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
