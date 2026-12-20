import Foundation
import AVFoundation
import AppKit
import CoreAudioKit
import CVST3Host

/// `--rosettatest`: makes an Intel-only copy of a universal VST3 synth and runs it through the Rosetta host: scanning, the
/// wrapper component, out-of-process loading, audio, state and the editor. Run from the package folder (it builds the Intel host).
@MainActor
enum RosettaTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) {
        print((ok ? "PASS " : "FAIL ") + what)
        if !ok { failures += 1 }
    }

    @discardableResult
    static func sh(_ exe: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Runs async work while keeping the main run loop turning (plugin windows and AU instantiation need it).
    static func wait<T>(_ seconds: Double = 60, _ op: @escaping @Sendable () async -> T) -> T? {
        let box = Box<T>()
        Task.detached { let v = await op(); box.set(v) }
        SelfTest.pump(seconds) { box.value != nil }
        return box.value
    }
    final class Box<T>: @unchecked Sendable {
        private let lock = NSLock(); private var v: T?
        func set(_ x: T) { lock.lock(); v = x; lock.unlock() }
        var value: T? { lock.lock(); defer { lock.unlock() }; return v }
    }

    static func run() -> Int32 {
        _ = NSApplication.shared
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("macband-rosetta-test", isDirectory: true)
        try? fm.removeItem(at: tmp); try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)

        // the Intel host
        if ProcessInfo.processInfo.environment["MACBAND_ROSETTA_DIR"] == nil {
            let host = tmp.appendingPathComponent("host", isDirectory: true)
            let ok = sh("/bin/bash", ["Scripts/build-rosetta-wrapper.sh", host.path]) == 0
            check(ok, "the Intel host builds (Scripts/build-rosetta-wrapper.sh)")
            if !ok { print("\(failures) FAILED"); return 1 }
            setenv("MACBAND_ROSETTA_DIR", host.path, 1)
        }
        check(RosettaHost.rosettaInstalled, "Rosetta is installed")
        check(RosettaHost.available, "the Intel host is available")
        if !RosettaHost.available { print("\(failures) FAILED"); return 1 }

        // an Intel-only plug-in: a universal synth with its Apple-silicon code cut out
        let source = PluginFolders.vst3.appendingPathComponent("TriOsc.vst3")
        guard fm.fileExists(atPath: source.path) else { print("SKIP no TriOsc.vst3 installed to make an Intel-only copy from"); return 0 }
        let copy = tmp.appendingPathComponent("TriOsc.vst3")
        _ = sh("/usr/bin/ditto", [source.path, copy.path])
        let exeName = (Bundle(url: copy)?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String) ?? "TriOsc"
        let exe = copy.appendingPathComponent("Contents/MacOS/\(exeName)").path
        _ = sh("/usr/bin/lipo", ["-thin", "x86_64", exe, "-output", exe + ".x86"])
        try? fm.removeItem(atPath: exe); try? fm.moveItem(atPath: exe + ".x86", toPath: exe)
        _ = sh("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", copy.path])
        check(RosettaHost.isIntelOnly(copy), "the test plug-in has Intel code only")
        check(!RosettaHost.isIntelOnly(source), "…and the original is not Intel-only")

        // scan
        let found = wait(40) { await RosettaHost.scan(bundle: copy) } ?? []
        check(found.count == 1 && found[0].spec.name == "TriOsc" && found[0].spec.isInstrument && found[0].viaRosetta, "the Intel scanner lists it (\(found.map { $0.spec.name }))")
        guard let spec = found.first?.spec else { print("\(failures) FAILED"); return 1 }

        // wrapper component
        let wrapper = RosettaHost.wrapperURL
        let hadWrapper = fm.fileExists(atPath: wrapper.path)       // the real wrapper (other Intel plug-ins) is left alone
        defer { if ProcessInfo.processInfo.environment["MACBAND_KEEP"] == nil { try? fm.removeItem(at: tmp) } }
        let desc = wait(90) { try? await RosettaHost.ensureWrapper(for: spec) }.flatMap { $0 }
        check(desc != nil && fm.fileExists(atPath: wrapper.path), "a wrapper component is written and macOS registers it")
        check(!AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription(componentType: 0, componentSubType: 0, componentManufacturer: RosettaHost.manufacturer, componentFlags: 0, componentFlagsMask: 0)).isEmpty, "…under the MBrs manufacturer")
        let again = wait(20) { try? await RosettaHost.ensureWrapper(for: spec) }.flatMap { $0 }
        check(again?.componentSubType == desc?.componentSubType, "asking again reuses the same wrapper")

        // through the engine, like any other instrument
        var openEditors: [Any] = []       // editors stay open, as in the app: two Intel plug-ins' editors at once
        // an old Audio Unit that crashes when macOS loads it (Toxic Biohazard, 2012): loaded in the Intel host with the colour-space fix
        if let toxic = AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription()).first(where: { $0.name == "Toxic Biohazard" }) {
            let d = toxic.audioComponentDescription
            let tspec = PluginSpec(format: .au, name: toxic.name, vendor: toxic.manufacturerName, isInstrument: d.componentType == kAudioUnitType_MusicDevice,
                                   auType: d.componentType, auSubtype: d.componentSubType, auManufacturer: d.componentManufacturer)
            UserDefaults.standard.removeObject(forKey: "rosettaRescuedAudioUnits")
            let tengine = AudioEngine()
            var tq = Project(); tq.tempo = 120
            var tt = Track(name: "Toxic", colorIndex: 1)
            tt.instrument = InstrumentSpec(plugin: tspec)
            var tc = Clip(name: "c", start: 0, length: 4)
            tc.notes = [Note(pitch: 57, start: 0, length: 1.5)]
            tt.clips = [tc]; tq.tracks = [tt]
            tengine.syncTracks(tq.tracks)
            SelfTest.pump(90) { tengine.strips[tt.id]?.instrument != nil && tengine.strips[tt.id]?.loading == false }
            let tunit = tengine.strips[tt.id]?.instrument
            check(tunit != nil, "Toxic Biohazard loads (it crashed before) — \(tengine.loadFailure(tspec.id) ?? "no error")")
            check(RosettaHost.isRescued(tspec), "…and is remembered, so the next load goes straight to the fixed host")
            if tunit != nil {
                // dragging the playhead during playback re-sets host callbacks on a plugin in another process: used to crash the app
                tengine.reloadSequence(tq, metronome: false)
                tengine.play()
                for i in 0..<400 {
                    tengine.position = Double((i * 7) % 16) * 0.25
                    RunLoop.current.run(until: Date().addingTimeInterval(0.012))
                }
                tengine.stop()
                check(true, "…and survives moving the playhead 400 times while playing")
            }
            if let tunit {
                let tout = tmp.appendingPathComponent("toxic.wav")
                try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                try? tengine.bounce(tq, to: tout) { _ in }
                let ta = SelfTest.analyze(tout)
                let tpeak = ta.samples.map { abs($0) }.max() ?? 0
                check(tpeak > 0.005, String(format: "…and it plays a note (peak %.3f)", tpeak))
                var tvc: NSViewController??
                tunit.auAudioUnit.requestViewController { tvc = .some($0) }
                SelfTest.pump(20) { tvc != nil }
                if case .some(.some(let v)) = tvc {
                    SelfTest.pump(10) { v.view.frame.width > 50 }
                    check(v.view.frame.width > 50, "…and shows an editor (\(type(of: v)), \(Int(v.view.frame.width))×\(Int(v.view.frame.height)))")
                    openEditors.append(v)
                } else { check(false, "…and shows an editor") }
            }
            tengine.syncTracks([])
        }
        let engine = AudioEngine()
        engine.onError = { print("ENGINE ERROR:", $0) }
        var q = Project(); q.tempo = 120
        var t = Track(name: "Rosetta", colorIndex: 0)
        t.instrument = InstrumentSpec(plugin: spec)
        var c = Clip(name: "c", start: 0, length: 4)
        c.notes = [Note(pitch: 69, start: 0, length: 1.5)]       // A4, 440 Hz
        t.clips = [c]; q.tracks = [t]
        engine.syncTracks(q.tracks)
        SelfTest.pump(40) { engine.strips[t.id]?.instrument != nil && engine.strips[t.id]?.loading == false }
        let unit = engine.strips[t.id]?.instrument
        check(unit != nil, "the engine loaded the Intel VST3 as the track's instrument")
        if let unit {
            check(!unit.auAudioUnit.isLoadedInProcess, "it runs out of process (in macOS's Intel helper)")
            let out = tmp.appendingPathComponent("rosetta.wav")
            try? engine.bounce(q, to: out) { _ in }
            let a = SelfTest.analyze(out)
            let peak = a.samples.map { abs($0) }.max() ?? 0
            check(peak > 0.02, String(format: "playing a note makes sound (peak %.3f)", peak))
            func power(at hz: Double) -> Double {
                let sr = a.sr, from = Int(0.2 * sr), n = min(Int(0.5 * sr), a.samples.count - from)
                guard n > 100 else { return 0 }
                var re = 0.0, im = 0.0
                for i in 0..<n { let w = 0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n)); let ph = 2 * Double.pi * hz * Double(i) / sr; re += Double(a.samples[from + i]) * w * cos(ph); im += Double(a.samples[from + i]) * w * sin(ph) }
                return (re * re + im * im) / Double(n * n)
            }
            check(power(at: 440) > power(at: 330) * 20 && power(at: 440) > power(at: 587) * 20, "…at the right pitch (440 Hz)")

            // the playhead's tempo message: parsed correctly, and sending it to the live plug-in leaves it playing
            var bpm = 0.0, beat = 0.0, playing: ObjCBool = false
            let msg = [UInt8](MBVST3MakeTransportMessage(133.25, 7.5, true))
            check(MBVST3ParseTransportMessage(msg, UInt32(msg.count), &bpm, &beat, &playing) && bpm == 133.25 && beat == 7.5 && playing.boolValue && msg.first == 0xF0 && msg.last == 0xF7 && msg.dropFirst().allSatisfy { $0 < 0x80 || $0 == 0xF7 }, "the tempo message round-trips and is valid SysEx")
            check(!MBVST3ParseTransportMessage([0xF0, 0x43, 0x10, 0xF7], 4, nil, nil, nil), "…and other SysEx is not mistaken for it")
            RosettaHost.sendTransport(unit, bpm: 133.25, beat: 7.5, playing: true)

            // state
            let state = PluginHost.captureState(unit)
            check((state?.count ?? 0) > 0, "its state can be saved (\(state?.count ?? 0) bytes)")
            if let state { PluginHost.restoreState(unit, state) }
            check(PluginHost.captureState(unit) != nil, "…and restored")

            // editor
            var gotView: NSViewController?? = nil
            unit.auAudioUnit.requestViewController { vc in gotView = .some(vc) }
            SelfTest.pump(20) { gotView != nil }
            if case .some(.some(let vc)) = gotView {
                openEditors.append(vc)
                check(vc.view.frame.width > 50 && vc.view.frame.height > 50, "its editor comes back (\(type(of: vc)), \(Int(vc.view.frame.width))×\(Int(vc.view.frame.height)))")
            } else { check(false, "its editor comes back") }
        }
        engine.syncTracks([])
        // the plug-ins really installed here: every Intel-only VST3 is found by the library scan and can be loaded
        let installedIntel: [URL] = {
            var out: [URL] = []
            for root in [PluginFolders.vst3, PluginFolders.systemRoot.appendingPathComponent("VST3")] {
                guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                while let u = e.nextObject() as? URL {
                    guard u.pathExtension == "vst3" else { continue }
                    e.skipDescendants()
                    if RosettaHost.isIntelOnly(u), !PluginHost.isQuarantined(u.path) { out.append(u) }
                }
            }
            return out
        }()
        if installedIntel.isEmpty { print("note: no Intel-only VST3 is installed here") }
        else {
            let lib = PluginLibrary.shared
            lib.rescan()
            SelfTest.pump(180) { !lib.scanning }
            for u in installedIntel {
                let listed = lib.plugins.filter { $0.path == u.path && $0.viaRosetta }
                check(!listed.isEmpty, "\(u.lastPathComponent) (Intel-only) is listed, not skipped (\(listed.map { $0.spec.name }.joined(separator: ", ")))")
                check(!lib.skipped.contains { $0.hasPrefix(u.lastPathComponent) }, "…and not in the Not usable list")
                if let first = listed.first {
                    let result = wait(90) { () async -> Result<AVAudioUnit, Error> in
                        do { return .success(try await VST3Support.instantiate(first.spec)) } catch { return .failure(error) }
                    }
                    var loaded: AVAudioUnit?
                    var why = "no answer in 90 s"
                    switch result { case .success(let u)?: loaded = u; case .failure(let e)?: why = e.localizedDescription; case nil: break }
                    check(loaded != nil && !(loaded?.auAudioUnit.isLoadedInProcess ?? true), "…and loads through Rosetta (\(first.spec.name))\(loaded == nil ? " — \(why)" : "")")
                    if let loaded {
                        var vc: NSViewController??
                        loaded.auAudioUnit.requestViewController { vc = .some($0) }
                        SelfTest.pump(20) { vc != nil }
                        if case .some(.some(let v)) = vc {
                            openEditors.append(v)
                            SelfTest.pump(15) { v.view.frame.width > 50 || v.preferredContentSize.width > 50 }       // a remote editor reports its size a moment after it appears
                            let w = max(v.view.frame.width, v.preferredContentSize.width), h = max(v.view.frame.height, v.preferredContentSize.height)
                            check(w > 50, "…and shows its editor (\(type(of: v)), view \(Int(v.view.frame.width))×\(Int(v.view.frame.height)), preferred \(Int(v.preferredContentSize.width))×\(Int(v.preferredContentSize.height)))")
                            _ = h
                        }
                        else { check(false, "…and shows its editor") }
                    }
                }
            }
        }

        _ = openEditors
        // a plug-in that has been deleted is dropped from the wrapper; one that is still there stays
        var gone = spec; gone.name = "Gone"; gone.vst3Path = "/nonexistent/Gone.vst3"; gone.vst3ClassID = "0123"
        _ = wait(30) { try? await RosettaHost.addToWrapper([gone]) }
        check(RosettaHost.listedPlugins().contains("Gone") && RosettaHost.listedPlugins().contains("TriOsc"), "the wrapper lists each plug-in (\(RosettaHost.listedPlugins()))")
        let dropped = wait(30) { await RosettaHost.pruneWrappers() } ?? -1
        check(dropped == 1 && !RosettaHost.listedPlugins().contains("Gone"), "a plug-in that has been deleted is dropped from the wrapper")
        check(RosettaHost.listedPlugins().contains("TriOsc"), "…and one whose file is still there is kept")
        try? fm.removeItem(at: copy)
        _ = wait(30) { await RosettaHost.pruneWrappers() }
        check(!RosettaHost.listedPlugins().contains("TriOsc"), "…and the test plug-in's entry goes once its file does")
        _ = hadWrapper
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}
