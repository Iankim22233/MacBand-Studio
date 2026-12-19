#if os(macOS)
import Foundation
import AVFoundation
import AppKit
import UniformTypeIdentifiers

/// A sound played once when MacBand opens: whatever file is called "Startup Sound" in the MacBand folder (a .wav, or .aif, .mp3, .m4a, .caf).
/// Put the file there yourself, or pick it with MacBand Studio ▸ Startup Sound ▸ Choose Sound File…, which copies it in.
@MainActor
enum StartupSound {
    static let baseName = "Startup Sound"
    static let extensions = ["wav", "aif", "aiff", "mp3", "m4a", "caf"]
    static let enabledKey = "playStartupSound"

    /// Plays at launch (on unless turned off).
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// The sound file, if there is one.
    static var url: URL? {
        let folder = ProjectsFolder.ensure().url
        for e in extensions {
            let u = folder.appendingPathComponent("\(baseName).\(e)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    private static var player: AVAudioPlayer?
    private static var played = false

    /// Plays it now (also the Play item of the menu). Returns false when there is no sound or it can't be played.
    @discardableResult
    static func play() -> Bool {
        guard let u = url, let p = try? AVAudioPlayer(contentsOf: u) else { return false }
        player?.stop()
        player = p
        p.volume = 1
        p.isMeteringEnabled = true
        p.prepareToPlay()
        return p.play()
    }

    static var isPlaying: Bool { player?.isPlaying == true }

    /// The shape of the sound over its first `seconds`: `buckets` values, 0…1 (the loudest bit reaches 1), for the opening animation to draw.
    /// Each value is a slice of time, so a sound shorter than `seconds` fills only the start and the rest is 0 (the picture stays in step with
    /// the sound). Nil when there is no sound or it can't be read.
    static func peaks(buckets: Int, seconds: Double) -> [Float]? {
        guard let u = url, let f = try? AVAudioFile(forReading: u), f.length > 0 else { return nil }
        let rate = f.processingFormat.sampleRate
        let total = max(1, Int(seconds * rate))
        let frames = AVAudioFrameCount(min(Double(f.length), Double(total)))
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: frames), (try? f.read(into: buf, frameCount: frames)) != nil,
              let data = buf.floatChannelData else { return nil }
        let n = Int(buf.frameLength), ch = Int(buf.format.channelCount)
        var out = [Float](repeating: 0, count: buckets)
        for b in 0..<buckets {
            let lo = b * total / buckets, hi = (b + 1) * total / buckets
            guard lo < n else { break }
            var m: Float = 0
            for i in lo..<min(max(hi, lo + 1), n) { for c in 0..<ch { m = max(m, abs(data[c][i])) } }
            out[b] = m
        }
        let top = out.max() ?? 0
        guard top > 0.0005 else { return nil }
        return out.map { pow($0 / top, 0.8) }
    }

    /// How long the sound lasts, if there is one.
    static var duration: Double? { url.flatMap { try? AVAudioPlayer(contentsOf: $0).duration } }

    /// How loud it is right now, 0…1 (for the opening animation to move with). A gentle pulse when nothing is playing.
    static func levelNow(time: Double) -> Double {
        guard let p = player, p.isPlaying else { return 0.35 + 0.15 * sin(time * 3) }
        p.updateMeters()
        let db = Double(p.averagePower(forChannel: 0))
        return pow(min(1, max(0, (db + 45) / 45)), 1.4)
    }
    private static var smoothed = 0.3
    static var level: Double {
        smoothed += (levelNow(time: Date().timeIntervalSinceReferenceDate) - smoothed) * 0.35
        return smoothed
    }

    /// At launch: once, if it is turned on. Not when the app was started with a developer flag (tests, demos).
    static func playAtLaunch() {
        guard !played else { return }
        played = true
        if CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) { return }
        if enabled { play() }
    }

    /// Copies a chosen file in as the startup sound (replacing the old one).
    static func install(from src: URL) throws {
        let ext = src.pathExtension.lowercased()
        guard extensions.contains(ext) else { throw CocoaError(.fileReadUnsupportedScheme) }
        guard (try? AVAudioPlayer(contentsOf: src)) != nil else { throw CocoaError(.fileReadCorruptFile) }      // it has to be something that plays
        remove()
        let dest = ProjectsFolder.ensure().url.appendingPathComponent("\(baseName).\(ext)")
        try FileManager.default.copyItem(at: src, to: dest)
    }

    static func remove() {
        let folder = ProjectsFolder.ensure().url
        for e in extensions { try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(baseName).\(e)")) }
        player?.stop(); player = nil
    }

    /// MacBand Studio ▸ Startup Sound ▸ Choose Sound File…
    static func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Startup Sound"
        panel.message = "A short sound (WAV, AIFF, MP3 or M4A) that plays when MacBand opens."
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let u = panel.url else { return }
        do { try install(from: u); enabled = true; play() }
        catch {
            let a = NSAlert(); a.messageText = "That file can't be used as the startup sound"
            a.informativeText = "Pick a WAV, AIFF, MP3, M4A or CAF file that plays in other apps."
            a.runModal()
        }
    }
}
#endif
