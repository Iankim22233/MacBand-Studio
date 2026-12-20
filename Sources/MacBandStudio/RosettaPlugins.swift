import Foundation
import AVFoundation
import AudioToolbox
#if canImport(CVST3Host)
import CVST3Host
#endif

/// Plugins with no Apple-silicon code (Intel-only) run through Rosetta 2.
///
/// An Intel AU is registered by macOS itself, which already hosts it in an x86_64 helper process. An Intel VST3 can't be
/// loaded by this arm64 app, so MacBand writes a small wrapper `.component` for it: an Intel build of the VST3 host
/// (built by `Scripts/build-rosetta-wrapper.sh`, shipped in the app's Resources/Rosetta folder) whose Info.plist names the
/// plugin. macOS runs that wrapper in the same out-of-process helper under Rosetta and carries audio, MIDI, state and the
/// editor window across, so the plugin behaves like any other instrument or effect.
enum RosettaHost {
    static let manufacturer = PluginHost.fourCC("MBrs")
    static let bundlePrefix = "MacBand Rosetta "
    /// Bumped when the wrapper's Info.plist layout changes, so old wrappers are rewritten.
    static let layoutVersion = 1

    // MARK: Availability

    /// Where the Intel host binaries live: the app's Resources/Rosetta folder, or `MACBAND_ROSETTA_DIR` (tests, developer builds).
    static var hostDirectory: URL? {
        if let d = ProcessInfo.processInfo.environment["MACBAND_ROSETTA_DIR"] { return URL(fileURLWithPath: d, isDirectory: true) }
        return Bundle.main.resourceURL?.appendingPathComponent("Rosetta", isDirectory: true)
    }
    static var wrapperBinary: URL? { hostDirectory?.appendingPathComponent("MBVST3Wrapper") }
    static var scanner: URL? { hostDirectory?.appendingPathComponent("MBVST3Scan") }

    static var rosettaInstalled: Bool { FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime") }

    #if arch(arm64)
    static let isAppleSilicon = true
    #else
    static let isAppleSilicon = false
    #endif

    /// True when an Intel VST3 can be hosted: Apple silicon, Rosetta installed, and this build carries the Intel host.
    static var available: Bool {
        guard isAppleSilicon, rosettaInstalled else { return false }
        let fm = FileManager.default
        return [wrapperBinary, scanner].allSatisfy { $0.map { fm.isExecutableFile(atPath: $0.path) } ?? false }
    }

    /// Why Intel plugins can't run here, for the Not usable list.
    static var unavailableReason: String {
        if !isAppleSilicon { return "" }
        if !rosettaInstalled { return "needs Rosetta — install it with “softwareupdate --install-rosetta” in Terminal, then Rescan" }
        return "this build of MacBand has no Rosetta host — rebuild it with build.sh"
    }

    /// Whether a plugin bundle has Intel code and no Apple-silicon code.
    static func isIntelOnly(_ bundle: URL) -> Bool {
        // Bundle(url:) raises on anything but a file URL (an Audio Unit extension can report one)
        guard bundle.isFileURL, bundle.path.count > 1 else { return false }
        let archs = Bundle(url: bundle)?.executableArchitectures?.map { $0.intValue } ?? []
        return archs.contains(NSBundleExecutableArchitectureX86_64) && !archs.contains(NSBundleExecutableArchitectureARM64)
    }

    // MARK: Scanning

    /// Lists the classes in an Intel VST3 by running the Intel scanner under Rosetta.
    nonisolated static func scan(bundle: URL) async -> [LibraryPlugin] {
        guard let scanner else { return [] }
        return await PluginLibrary.probe(bundle: bundle, exe: scanner.path, arguments: [bundle.path], viaRosetta: true)
    }

    // MARK: The wrapper component

    /// The Components folder macOS watches for Audio Units (subfolders aren't searched).
    static var componentsFolder: URL { PluginFolders.components }
    /// One bundle serves every Intel plugin, with an entry per plugin. (Separate bundles would each carry their own copy of
    /// the host's classes, and macOS can only load one copy of an editor class per helper process.)
    static let bundleName = "MacBand Rosetta.component"
    static let bundleIdentifier = "com.macband.rosetta"
    static var wrapperURL: URL { componentsFolder.appendingPathComponent(bundleName, isDirectory: true) }

    /// What identifies a plugin, for its entry's four-character code.
    static func key(for spec: PluginSpec) -> String {
        spec.format == .vst3 ? spec.vst3ClassID + "|" + spec.vst3Path : "au:\(spec.auType):\(spec.auSubtype):\(spec.auManufacturer)"
    }

    /// A stable four-character code for a plugin, so the same plugin always maps to the same entry.
    static func subtype(for spec: PluginSpec) -> UInt32 {
        var h: UInt32 = 2166136261
        for b in key(for: spec).utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8)
        var out: UInt32 = 0
        for _ in 0..<4 { out = (out << 8) | UInt32(alphabet[Int(h % 62)]); h /= 62 }
        return out
    }

    static func description(for spec: PluginSpec) -> AudioComponentDescription {
        let type: UInt32 = spec.format == .au ? spec.auType : (spec.isInstrument ? kAudioUnitType_MusicDevice : kAudioUnitType_Effect)
        return AudioComponentDescription(componentType: type, componentSubType: subtype(for: spec), componentManufacturer: manufacturer,
                                         componentFlags: 0, componentFlagsMask: 0)
    }

    static func fourCCString(_ v: UInt32) -> String {
        String(decoding: [UInt8((v >> 24) & 255), UInt8((v >> 16) & 255), UInt8((v >> 8) & 255), UInt8(v & 255)], as: UTF8.self)
    }

    /// Signature of the wrapper binary, so a new MacBand build refreshes the wrapper it wrote earlier.
    private static func binaryStamp() -> String {
        guard let url = wrapperBinary, let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return "none" }
        return "\((a[.size] as? NSNumber)?.intValue ?? 0)-\(Int((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0))"
    }

    /// What the wrapper needs to know about one plugin (kept in its Info.plist under MBVST3Plugins, by subtype).
    struct Entry: Equatable {
        var subtype: String, path: String, classID: String, name: String, instrument: Bool
        /// "vst3": the wrapper hosts the VST3 itself. "au": it stands in for an old Audio Unit that crashes when loaded the normal way.
        var kind = "vst3"
        var auType: UInt32 = 0, auSubtype: UInt32 = 0, auManufacturer: UInt32 = 0
        var record: [String: Any] {
            var r: [String: Any] = ["path": path, "classID": classID, "name": name, "instrument": instrument, "kind": kind]
            if kind == "au" { r["auType"] = auType; r["auSubtype"] = auSubtype; r["auManufacturer"] = auManufacturer }
            return r
        }
        var component: [String: Any] {
            let type = kind == "au" ? RosettaHost.fourCCString(auType) : (instrument ? "aumu" : "aufx")
            return ["type": type, "subtype": subtype, "manufacturer": "MBrs",
                    "name": "MacBand Rosetta: \(name)", "description": kind == "au" ? "\(name) (Intel Audio Unit, with a fix for old plugins)" : "\(name) (VST3, Intel) running through Rosetta",
                    "version": 65536, "factoryFunction": "MBVST3AUFactory", "sandboxSafe": true,
                    "tags": [instrument ? "Synth" : "Effects"]]
        }
        init(_ spec: PluginSpec) {
            subtype = RosettaHost.fourCCString(RosettaHost.subtype(for: spec)); name = spec.name; instrument = spec.isInstrument
            if spec.format == .au {
                kind = "au"; classID = ""; path = PluginHost.bundlePath(for: spec) ?? ""
                auType = spec.auType; auSubtype = spec.auSubtype; auManufacturer = spec.auManufacturer
            } else { path = spec.vst3Path; classID = spec.vst3ClassID }
        }
        init?(subtype: String, record: [String: Any]) {
            guard let p = record["path"] as? String, let c = record["classID"] as? String, let n = record["name"] as? String else { return nil }
            self.subtype = subtype; path = p; classID = c; name = n; instrument = (record["instrument"] as? Bool) ?? true
            kind = (record["kind"] as? String) ?? "vst3"
            auType = (record["auType"] as? NSNumber)?.uint32Value ?? 0
            auSubtype = (record["auSubtype"] as? NSNumber)?.uint32Value ?? 0
            auManufacturer = (record["auManufacturer"] as? NSNumber)?.uint32Value ?? 0
        }
    }

    /// The plugins the wrapper on disk currently lists, or nil when there's no usable wrapper.
    fileprivate static func currentEntries() -> (entries: [String: Entry], current: Bool)? {
        let infoURL = wrapperURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let have = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else { return nil }
        var out: [String: Entry] = [:]
        for (sub, rec) in (have["MBVST3Plugins"] as? [String: [String: Any]]) ?? [:] { if let e = Entry(subtype: sub, record: rec) { out[sub] = e } }
        let current = (have["MBWrapperLayout"] as? Int) == layoutVersion && (have["MBWrapperStamp"] as? String) == binaryStamp()
            && FileManager.default.fileExists(atPath: wrapperURL.appendingPathComponent("Contents/MacOS/MBVST3Wrapper").path)
        return (out, current)
    }

    /// Writes the wrapper with exactly these plugins. Only called through `WrapperWriter`, which serializes writers.
    fileprivate static func writeWrapper(_ entries: [String: Entry], binary: URL) throws {
        let fm = FileManager.default
        let url = wrapperURL
        let sorted = entries.values.sorted { $0.subtype < $1.subtype }
        let info: [String: Any] = [
            "CFBundleExecutable": "MBVST3Wrapper", "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": "MacBand Rosetta", "CFBundlePackageType": "BNDL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
            "CFBundleInfoDictionaryVersion": "6.0", "LSMinimumSystemVersion": "14.0",
            "MBWrapperLayout": layoutVersion, "MBWrapperStamp": binaryStamp(),
            "MBVST3Plugins": Dictionary(uniqueKeysWithValues: sorted.map { ($0.subtype, $0.record) }),
            "AudioComponents": sorted.map { $0.component },
        ]
        try fm.createDirectory(at: url.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        let exe = url.appendingPathComponent("Contents/MacOS/MBVST3Wrapper")
        if currentEntries()?.current != true {
            // copy beside it first and swap, so a failed copy never leaves the wrapper without its binary
            // (a copy already loaded in a helper keeps running from the old file)
            let fresh = url.appendingPathComponent("Contents/MacOS/MBVST3Wrapper.new")
            try? fm.removeItem(at: fresh)
            try fm.copyItem(at: binary, to: fresh)
            try? fm.removeItem(at: exe)
            try fm.moveItem(at: fresh, to: exe)
        }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: url.appendingPathComponent("Contents/Info.plist"), options: .atomic)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["--force", "--sign", "-", url.path]
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw EngineError.message("Couldn't prepare the Rosetta host.") }
        // macOS only re-reads a component it already knows when the bundle folder itself changes; editing the files inside
        // isn't noticed. Touching it makes the new entries register within a few seconds.
        try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private static func registered(_ d: AudioComponentDescription) -> Bool {
        !AVAudioUnitComponentManager.shared().components(matching: d).isEmpty
    }

    /// Makes sure the wrapper lists the plugin (writing it if not) and that macOS has registered it.
    static func ensureWrapper(for spec: PluginSpec) async throws -> AudioComponentDescription {
        guard rosettaInstalled else { throw EngineError.message("\(spec.name) is an Intel plugin, which needs Rosetta. Install it with “softwareupdate --install-rosetta” in Terminal.") }
        guard let binary = wrapperBinary, FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw EngineError.message("\(spec.name) is an Intel plugin, but this build of MacBand has no Rosetta host. Rebuild it with build.sh.")
        }
        let desc = description(for: spec)
        try await WrapperWriter.shared.add([spec], binary: binary)
        // macOS notices a new entry after about ten seconds (restarting its registrar doesn't speed that up). Wrappers
        // are written during the plugin scan, so by the time a plugin is used this is normally already done.
        var waited = 0.0
        while !registered(desc) {
            if waited >= 60 { throw EngineError.message("macOS didn't register the Rosetta host for \(spec.name). Quit and reopen MacBand, or restart the Mac.") }
            try await Task.sleep(nanoseconds: 250_000_000); waited += 0.25
        }
        return desc
    }

    /// Adds plugins to the wrapper file without waiting for macOS to register them.
    static func addToWrapper(_ specs: [PluginSpec]) async throws {
        guard let binary = wrapperBinary else { return }
        try await WrapperWriter.shared.add(specs, binary: binary)
    }

    /// Names of the plugins the wrapper on disk lists.
    static func listedPlugins() -> [String] { (currentEntries()?.entries.values.map { $0.name } ?? []).sorted() }

    /// Adds every Intel-only plugin found by a scan to the wrapper, in the background, so they're registered before use.
    static func prepareWrappers(for plugins: [LibraryPlugin]) {
        // Intel VST3s, and old Audio Units that crashed when loaded before (their fix is prepared up front, so a Rosetta host
        // that is already running when one is first used doesn't have to be restarted)
        let specs = plugins.filter { ($0.viaRosetta && $0.spec.format == .vst3) || ($0.spec.format == .au && isRescued($0.spec)) }.map { $0.spec }
        guard !specs.isEmpty, available, let binary = wrapperBinary else { return }
        Task.detached(priority: .utility) { try? await WrapperWriter.shared.add(specs, binary: binary) }
    }

    /// Loads an Intel VST3 through its wrapper, out of process.
    static func instantiate(_ spec: PluginSpec) async throws -> AVAudioUnit {
        let desc = try await ensureWrapper(for: spec)
        do { return try await AVAudioUnit.instantiate(with: desc, options: .loadOutOfProcess) }
        catch { throw EngineError.message("\(spec.name) (Intel, via Rosetta) failed to load: \(error.localizedDescription)") }
    }

    // MARK: Old Audio Units that crash when loaded

    private static let rescuedKey = "rosettaRescuedAudioUnits"
    /// Audio Units that crashed when loaded the normal way and now go straight to the host with the fix.
    static func isRescued(_ spec: PluginSpec) -> Bool { (UserDefaults.standard.stringArray(forKey: rescuedKey) ?? []).contains(key(for: spec)) }
    static func markRescued(_ spec: PluginSpec) {
        var all = UserDefaults.standard.stringArray(forKey: rescuedKey) ?? []
        if !all.contains(key(for: spec)) { all.append(key(for: spec)); UserDefaults.standard.set(all, forKey: rescuedKey) }
    }
    /// An Audio Unit macOS ran and that crashed on loading can be retried in the Intel host (when it has Intel code only).
    static func canRescue(_ spec: PluginSpec) -> Bool {
        guard spec.format == .au, available else { return false }
        // a 2012-style component macOS lists without a bundle location can't be checked, but it is Intel code by age
        guard let path = PluginHost.bundlePath(for: spec), !path.isEmpty else { return true }
        return isIntelOnly(URL(fileURLWithPath: path))
    }

    /// Whether an engine unit is one of the Rosetta wrappers.
    static func isWrapper(_ unit: AVAudioUnit) -> Bool { unit.auAudioUnit.componentDescription.componentManufacturer == manufacturer }

    /// Passes the playhead's tempo and position to a hosted plugin (arpeggiators, tempo-synced delays…) as a private SysEx
    /// message, which the wrapper turns into the plugin's process context.
    static func sendTransport(_ unit: AVAudioUnit, bpm: Double, beat: Double, playing: Bool) {
        #if canImport(CVST3Host)
        guard let send = unit.auAudioUnit.scheduleMIDIEventBlock else { return }
        let bytes = [UInt8](MBVST3MakeTransportMessage(bpm, beat, playing))
        bytes.withUnsafeBufferPointer { send(AUEventSampleTimeImmediate, 0, bytes.count, $0.baseAddress!) }
        #endif
    }

    /// Drops wrapper entries whose plugin has been deleted (and the wrapper itself when none are left). Returns how many were dropped.
    @discardableResult
    static func pruneWrappers() async -> Int { await WrapperWriter.shared.prune() }
}

private actor WrapperWriter {
    static let shared = WrapperWriter()

    func add(_ specs: [PluginSpec], binary: URL) throws {
        let have = RosettaHost.currentEntries()
        var entries = have?.entries ?? [:]
        var changed = have == nil || have?.current != true
        for spec in specs {
            let e = RosettaHost.Entry(spec)
            if entries[e.subtype] != e { entries[e.subtype] = e; changed = true }
        }
        if changed { try RosettaHost.writeWrapper(entries, binary: binary) }
    }

    func prune() -> Int {
        let fm = FileManager.default
        // wrappers from before the single shared bundle
        if let items = try? fm.contentsOfDirectory(at: RosettaHost.componentsFolder, includingPropertiesForKeys: nil) {
            for u in items where u.lastPathComponent.hasPrefix(RosettaHost.bundlePrefix) && u.pathExtension == "component" && u.lastPathComponent != RosettaHost.bundleName {
                try? fm.removeItem(at: u)
            }
        }
        guard let have = RosettaHost.currentEntries() else { return 0 }
        let keep = have.entries.filter { $0.value.path.isEmpty || fm.fileExists(atPath: $0.value.path) }       // (no path: an old Audio Unit macOS lists without a location)
        let dropped = have.entries.count - keep.count
        guard dropped > 0 else { return 0 }
        if keep.isEmpty { try? fm.removeItem(at: RosettaHost.wrapperURL) }
        else if let binary = RosettaHost.wrapperBinary { try? RosettaHost.writeWrapper(keep, binary: binary) }
        return dropped
    }
}
