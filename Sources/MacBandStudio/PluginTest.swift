import Foundation
#if canImport(AppKit)
import AppKit
import AVFoundation

/// `--plugintest`: plugins that can't be used are listed with the reason instead of silently missing.
@MainActor
enum PluginTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) {
        print((ok ? "PASS " : "FAIL ") + what)
        if !ok { failures += 1 }
    }

    static func run() -> Int32 {
        let arm = NSBundleExecutableArchitectureARM64, intel = NSBundleExecutableArchitectureX86_64
        let i386 = NSBundleExecutableArchitectureI386, ppc = NSBundleExecutableArchitecturePPC
        check(PluginLibrary.unusableReason(archs: [arm], hasAudioComponents: true) == nil, "an Apple-silicon plugin is fine")
        check(PluginLibrary.unusableReason(archs: [arm, intel], hasAudioComponents: true) == nil, "…and so is a universal one")
        check(PluginLibrary.unusableReason(archs: [intel], hasAudioComponents: true) == nil, "an Intel-only Audio Unit is fine (macOS runs it through Rosetta)")
        check(PluginLibrary.unusableReason(archs: [intel, i386], hasAudioComponents: false)?.contains("old-format") == true, "…unless macOS never registered it (a 2012 FL Studio plug-in)")
        check(PluginLibrary.unusableReason(archs: [i386, ppc], hasAudioComponents: false)?.contains("32-bit / PowerPC") == true, "a 2008 i386 + PowerPC plugin: said so")
        check(PluginLibrary.unusableReason(archs: [arm], hasAudioComponents: false)?.contains("old-format") == true, "an Audio Unit without a registration entry: said so")

        // a real look at the plugin folders: whatever macOS didn't register is explained
        let known = Set(AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription()).compactMap { $0.componentURL?.path })
        let strays = PluginLibrary.unregisteredAUs(registered: known)
        print("components macOS doesn't register (with the reasons):", strays)
        let tal = PluginFolders.components.appendingPathComponent("TAL-Bitcrusher.component")
        if FileManager.default.fileExists(atPath: tal.path), !PluginHost.isQuarantined(tal.path) {
            check(strays.contains { $0.hasPrefix("TAL-Bitcrusher.component") && $0.contains("32-bit") }, "TAL-Bitcrusher (2008, 32-bit) is reported as such")
        }

        // tempo: an Audio Unit can ask the host for the song's tempo and position
        do {
            let dd = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: PluginHost.fourCC("dely"), componentManufacturer: PluginHost.fourCC("appl"), componentFlags: 0, componentFlagsMask: 0)
            let delay = PluginSpec(format: .au, name: "AUDelay", vendor: "Apple", isInstrument: false, auType: dd.componentType, auSubtype: dd.componentSubType, auManufacturer: dd.componentManufacturer)
            var loaded: AVAudioUnit?, done = false
            Task { @MainActor in loaded = try? await PluginHost.instantiate(delay); done = true }
            SelfTest.pump(40) { done }
            if let u = loaded {
                HostTransport.shared.set(bpm: 133.25, beat: 7.5, playing: true)
                var hc = HostCallbackInfo(); var size = UInt32(MemoryLayout<HostCallbackInfo>.size)
                let st = AudioUnitGetProperty(u.audioUnit, kAudioUnitProperty_HostCallbacks, kAudioUnitScope_Global, 0, &hc, &size)
                var beat = 0.0, tempo = 0.0
                let ok = st == noErr && hc.beatAndTempoProc?(hc.hostUserData, &beat, &tempo) == noErr
                check(ok && abs(tempo - 133.25) < 0.001 && abs(beat - 7.5) < 0.001, "an Audio Unit can read the song's tempo and position from the host (\(tempo) bpm, beat \(beat))")
                HostTransport.shared.set(bpm: 90, beat: 0, playing: false)
                _ = hc.beatAndTempoProc?(hc.hostUserData, &beat, &tempo)
                check(abs(tempo - 90) < 0.001, "…and sees a change of tempo (\(tempo) bpm)")
            } else { check(false, "could not load Apple's AUDelay") }
        }

        // a plug-in that crashes while loading (Toxic Biohazard, 2012): the failure is remembered, so its editor says why instead of "still loading"
        if let toxic = AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription()).first(where: { $0.name == "Toxic Biohazard" }) {
            _ = NSApplication.shared
            let d = toxic.audioComponentDescription
            let spec = PluginSpec(format: .au, name: toxic.name, vendor: toxic.manufacturerName, isInstrument: true,
                                  auType: d.componentType, auSubtype: d.componentSubType, auManufacturer: d.componentManufacturer)
            let s = Session()
            var t = Track(name: "Toxic", colorIndex: 0)
            t.instrument = InstrumentSpec(plugin: spec)
            var p = Project(); p.tracks = [t]
            s.project = p
            s.engine.syncTracks(p.tracks)
            SelfTest.pump(40) { s.engine.strips[t.id]?.loading == false }
            let why = s.engine.loadFailure(spec.id)
            check(why?.contains("crashed while loading") == true, "a plug-in that crashes while loading: the reason is remembered (\(why ?? "nothing"))")
            s.openEditor(trackID: t.id, spec: spec)
            check(s.errorMessage?.contains("still loading") == false && s.errorMessage?.contains("crashed") == true, "…and opening its editor says so, not \"still loading\" (\(s.errorMessage ?? "nothing"))")
            s.engine.syncTracks([])
        }
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}

extension PluginTest {
    /// `--loadplugin NAME`: loads the first plugin whose name contains NAME the way the app does and reports how long it took, or why not.
    static func load(named name: String) -> Int32 {
        _ = NSApplication.shared
        let lib = PluginLibrary.shared
        lib.rescan()
        SelfTest.pump(120) { !lib.scanning }
        guard let p = lib.plugins.first(where: { $0.spec.name.localizedCaseInsensitiveContains(name) }) else { print("no plugin named \(name)"); return 2 }
        print("loading \(p.spec.name) (\(p.spec.format.rawValue))…")
        let t0 = Date()
        var result: String?
        Task { @MainActor in
            do { let u = try await PluginHost.instantiate(p.spec); result = "loaded, in process: \(u.auAudioUnit.isLoadedInProcess)" }
            catch { result = "failed: \(error.localizedDescription)" }
        }
        SelfTest.pump(60) { result != nil }
        print(String(format: "%.1fs — ", Date().timeIntervalSince(t0)) + (result ?? "STILL LOADING after 60 s"))
        return result?.hasPrefix("loaded") == true ? 0 : 1
    }
}
#endif
