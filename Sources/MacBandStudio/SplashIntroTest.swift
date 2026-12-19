#if os(macOS)
import SwiftUI
import AppKit

/// `--splashtest`: the timeline behaves, and every moment of the opening animation draws something different.
/// `--splashshots <dir>`: writes pictures of it.
@MainActor
enum SplashIntroTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) { print(ok ? "  ok    \(what)" : "  FAIL  \(what)"); if !ok { failures += 1 } }

    static func frame(_ t: Double, duration: Double, level: Double = 0.6, peaks: [Float] = SplashArt.syntheticPeaks, size: CGSize = CGSize(width: 1200, height: 760)) -> CGImage? {
        let r = ImageRenderer(content: SplashArt(t: t, duration: duration, level: level, peaks: peaks).frame(width: size.width, height: size.height))
        r.scale = 1
        return r.cgImage
    }

    static func run() -> Int32 {
        _ = NSApplication.shared
        print("== Opening animation test ==")
        let T = SplashTimeline.self
        check(T.opacity(0) < 0.01 && T.opacity(0.3) > 0.99 && T.opacity(0.6) > 0.99 && T.opacity(1) < 0.01, "it fades in, holds, and has dissolved completely at the end")
        let fade = stride(from: 0.6, through: 1.0, by: 0.02).map { T.opacity($0) }
        check(zip(fade, fade.dropFirst()).allSatisfy { $1 <= $0 + 1e-9 }, "the dissolve only ever goes one way (slowly, over the last 40%)")
        check(T.opacity(0.8) > 0.3 && T.opacity(0.8) < 0.7, "…and is half way when 80% of the time has gone")
        let zoom = stride(from: 0.3, through: 1.0, by: 0.05).map { T.zoom($0) }
        check(zip(zoom, zoom.dropFirst()).allSatisfy { $1 > $0 }, "the icon keeps zooming in once it has popped in")
        check(T.zoom(0.02) < 0.7 && T.zoom(1) > 1.6, String(format: "…from small (%.2f) to close (%.2f)", T.zoom(0.02), T.zoom(1)))
        check(T.zoom(0.2) > T.zoom(0.35) * 0.85 && T.easeOutBack(0.5) > 1, "it pops in with a little overshoot")
        check(T.titleOpacity(0.1) == 0 && T.titleOpacity(0.5) == 1, "the name appears after the icon")

        let d = 6.0
        var hashes: [Int] = [], blank = false
        for t in [0.4, 1.0, 1.8, 2.8, 3.8, 4.8, 5.6] {
            guard let cg = frame(t, duration: d) else { blank = true; continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            hashes.append(rep.representation(using: .png, properties: [:])?.hashValue ?? 0)
            var colours = Set<UInt32>()
            for y in stride(from: 0, to: rep.pixelsHigh, by: 17) { for x in stride(from: 0, to: rep.pixelsWide, by: 17) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) { colours.insert(UInt32(c.redComponent * 15) << 8 | UInt32(c.greenComponent * 15) << 4 | UInt32(c.blueComponent * 15)) }
            } }
            if colours.count < 12 { blank = true; print("    (frame at \(t) s has only \(colours.count) colours)") }
        }
        check(!blank && Set(hashes).count == hashes.count, "seven moments of the animation are all drawn, and all different")
        let quiet = frame(3, duration: d, level: 0.05).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])?.hashValue }
        let loud = frame(3, duration: d, level: 1).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])?.hashValue }
        check(quiet != nil && quiet != loud, "it looks different when the sound is loud (it follows the startup sound)")
        check(NSFont(name: StartupIntro.fontName, size: 12) != nil, "the name is set in Futura (\(StartupIntro.fontName) is on this Mac)")
        check(StartupIntro.duration >= 4.5 && StartupIntro.duration <= 7, "it lasts between 4.5 and 7 seconds (\(StartupIntro.duration))")
        print(failures == 0 ? "ALL OPENING ANIMATION CHECKS PASSED" : "\(failures) OPENING ANIMATION CHECK(S) FAILED")
        return failures == 0 ? 0 : 1
    }

    static func shots(_ dir: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let d = StartupIntro.duration, peaks = StartupIntro.peaks()          // as it really is, with the startup sound in your MacBand folder
        for (k, f) in [0.04, 0.12, 0.22, 0.34, 0.5, 0.64, 0.8, 0.92].enumerated() {
            if let cg = frame(f * d, duration: d, peaks: peaks), let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "splash-%02d.png", k + 1)))
            }
        }
        print("wrote opening animation pictures to \(dir)")
    }
}
#endif
