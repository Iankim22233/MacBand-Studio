#if os(macOS)
import Foundation
import AVFoundation
import AppKit

/// `--startupsoundtest`: the startup sound is found in the MacBand folder, plays, and can be replaced and removed.
@MainActor
enum StartupSoundTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) { print(ok ? "  ok    \(what)" : "  FAIL  \(what)"); if !ok { failures += 1 } }

    static func tone(at url: URL, seconds: Double, format: String) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100.0, AVNumberOfChannelsKey: 1,
                                       AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: format == "aiff"]
        let f = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let n = AVAudioFrameCount(44100 * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n)!
        buf.frameLength = n
        for i in 0..<Int(n) { buf.floatChannelData![0][i] = 0.4 * sinf(Float(i) * 2 * .pi * 440 / 44100) }
        try f.write(from: buf)
    }

    static func run() -> Int32 {
        _ = NSApplication.shared
        print("== Startup sound test ==")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("startup-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        ProjectsFolder.override = tmp.appendingPathComponent("MacBand", isDirectory: true)
        try? FileManager.default.createDirectory(at: ProjectsFolder.override!, withIntermediateDirectories: true)
        defer { ProjectsFolder.override = nil; try? FileManager.default.removeItem(at: tmp) }
        let saved = UserDefaults.standard.object(forKey: StartupSound.enabledKey)
        defer { if let v = saved { UserDefaults.standard.set(v, forKey: StartupSound.enabledKey) } else { UserDefaults.standard.removeObject(forKey: StartupSound.enabledKey) } }

        check(StartupSound.url == nil && !StartupSound.play(), "with no file there is no startup sound, and playing it does nothing")
        let wav = tmp.appendingPathComponent("my sound.wav")
        try! tone(at: wav, seconds: 0.4, format: "wav")
        do { try StartupSound.install(from: wav) } catch { check(false, "installing a WAV: \(error)") }
        check(StartupSound.url?.lastPathComponent == "Startup Sound.wav", "choosing a WAV copies it into the MacBand folder as “Startup Sound.wav”")
        // a file simply put there by hand is found too
        check(StartupSound.play() && StartupSound.isPlaying, "it plays")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        check(StartupSound.isPlaying, "…and keeps playing (the sound is 0.4 s)")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        check(!StartupSound.isPlaying, "…and stops by itself")
        let pk = StartupSound.peaks(buckets: 40, seconds: 7)
        check(pk?.count == 40 && abs((pk?.max() ?? 0) - 1) < 1e-4 && (pk?.allSatisfy { $0 >= 0 && $0 <= 1 } ?? false), "the opening animation gets the sound's shape: 40 values, the loudest at 1")
        check((pk?.suffix(30).allSatisfy { $0 == 0 } ?? false) && (pk?.prefix(4).contains { $0 > 0.5 } ?? false), "a sound shorter than that fills only the start of it (0.4 s of 7 s: the rest is quiet)")
        let aiff = tmp.appendingPathComponent("other.aiff")
        try! tone(at: aiff, seconds: 0.2, format: "aiff")
        try? StartupSound.install(from: aiff)
        check(StartupSound.url?.lastPathComponent == "Startup Sound.aiff" && !FileManager.default.fileExists(atPath: ProjectsFolder.override!.appendingPathComponent("Startup Sound.wav").path), "choosing another file replaces the old one")
        let notAudio = tmp.appendingPathComponent("notes.wav")
        try! "not a sound".write(to: notAudio, atomically: true, encoding: .utf8)
        var rejected = false
        do { try StartupSound.install(from: notAudio) } catch { rejected = true }
        check(rejected && StartupSound.url?.lastPathComponent == "Startup Sound.aiff", "a file that isn't sound is refused and the old sound stays")
        var wrongType = false
        do { try StartupSound.install(from: tmp.appendingPathComponent("x.txt")) } catch { wrongType = true }
        check(wrongType, "a file of another kind is refused")
        StartupSound.enabled = false
        check(!StartupSound.enabled, "it can be turned off")
        StartupSound.enabled = true
        check(StartupSound.enabled, "…and on (it is on until you say otherwise)")
        StartupSound.remove()
        check(StartupSound.url == nil && !StartupSound.isPlaying, "removing it leaves no startup sound")
        check(StartupSound.peaks(buckets: 40, seconds: 7) == nil, "…and then there is no shape to draw")
        print(failures == 0 ? "ALL STARTUP SOUND CHECKS PASSED" : "\(failures) STARTUP SOUND CHECK(S) FAILED")
        return failures == 0 ? 0 : 1
    }
}
#endif
