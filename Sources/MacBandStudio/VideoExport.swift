#if os(macOS)
import Foundation
import AVFoundation
import AppKit
import UniformTypeIdentifiers

/// Exporting the song as a movie: the video clips where they sit on the timeline (black where there is none), with the whole
/// mix (instruments, audio clips, the videos' own sound, effects) as the soundtrack.
enum VideoExport {
    /// A stretch of the movie showing one clip (or nothing), in seconds of song time.
    struct Segment: Equatable { var start: Double; var end: Double; var clip: AudioClip?; var sourceStart: Double = 0 }

    /// What is on screen from the start of the song to `end`, following the same rule as the Video window: where clips overlap,
    /// the one on the lowest track shows.
    static func segments(_ p: Project, end: Double) -> [Segment] {
        var cuts: [Double] = [0, end]
        for c in p.tracks.flatMap({ $0.audioClips }) where c.video != nil {
            let s = p.seconds(atBeat: c.start)
            cuts += [s, s + c.length]
        }
        cuts = cuts.filter { $0 >= 0 && $0 <= end }.sorted()
        var out: [Segment] = []
        for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.001 {
            let cue = VideoPlan.cue(p, beat: beat(p, seconds: (a + b) / 2))
            let clip = cue?.clip
            let source = clip.map { $0.offset + (a - p.seconds(atBeat: $0.start)) } ?? 0
            if var last = out.last, last.clip?.id == clip?.id, clip == nil || abs(last.sourceStart + (last.end - last.start) - source) < 0.001 {
                last.end = b; out[out.count - 1] = last
            } else {
                out.append(Segment(start: a, end: b, clip: clip, sourceStart: max(0, source)))
            }
        }
        return out
    }

    /// The beat at a moment of the song (the inverse of `Project.seconds(atBeat:)`, which only goes forwards).
    static func beat(_ p: Project, seconds: Double) -> Double {
        var lo = 0.0, hi = 16.0
        while p.seconds(atBeat: hi) < seconds && hi < 1e7 { hi *= 2 }
        for _ in 0..<50 { let mid = (lo + hi) / 2; if p.seconds(atBeat: mid) < seconds { lo = mid } else { hi = mid } }
        return (lo + hi) / 2
    }

    /// The last moment of a sound file that is louder than about -60 dB, so the movie doesn't end on a long silent tail.
    static func lastAudible(_ url: URL) throws -> Double {
        let f = try AVAudioFile(forReading: url)
        let sr = f.processingFormat.sampleRate
        guard let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 16384) else { return Double(f.length) / sr }
        var last: AVAudioFramePosition = 0
        while f.framePosition < f.length {
            let at = f.framePosition
            try f.read(into: buf)
            guard buf.frameLength > 0, let data = buf.floatChannelData else { break }
            for c in 0..<Int(f.processingFormat.channelCount) {
                if let i = (0..<Int(buf.frameLength)).last(where: { abs(data[c][$0]) > 0.001 }) { last = max(last, at + AVAudioFramePosition(i)) }
            }
        }
        return Double(last) / sr
    }

    struct Failure: LocalizedError { var errorDescription: String?; init(_ m: String) { errorDescription = m } }

    /// A tiny black movie `seconds` long, for a stretch with no video at the end. Real frames throughout: one picture stretched
    /// over the whole time is skipped past by some players.
    private static func blackMovie(seconds: Double, fps: Double) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        w.add(input)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &made)
        guard let buf = made, w.startWriting() else { throw Failure("Couldn't set up the movie.") }
        w.startSession(atSourceTime: .zero)
        CVPixelBufferLockBaseAddress(buf, [])
        memset(CVPixelBufferGetBaseAddress(buf), 0, CVPixelBufferGetDataSize(buf))
        CVPixelBufferUnlockBaseAddress(buf, [])
        for i in 0..<max(1, Int((seconds * fps).rounded(.up))) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            guard adaptor.append(buf, withPresentationTime: CMTime(seconds: Double(i) / fps, preferredTimescale: 90_000)) else { break }
        }
        input.markAsFinished()
        w.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 90_000))
        await w.finishWriting()
        guard w.status == .completed else { throw Failure(w.error?.localizedDescription ?? "Couldn't set up the movie.") }
        return url
    }

    /// Writes the movie: `audio` is the rendered mix, in which song time 0 is `audioStart` seconds in.
    @MainActor
    static func write(_ p: Project, audio: URL, audioStart: Double, to out: URL, progress: @escaping (Double) -> Void) async throws {
        let videoClips = p.tracks.flatMap { $0.audioClips }.filter { $0.video != nil }
        guard !videoClips.isEmpty else { throw Failure("There is no video in this project. Add one with File ▸ Import ▸ Video File… first.") }
        let videoEnd = videoClips.map { p.seconds(atBeat: $0.start) + $0.length }.max() ?? 0
        let audioAsset = AVURLAsset(url: audio)
        let audioLength = try await audioAsset.load(.duration).seconds - audioStart
        let total = max(videoEnd, min(audioLength, try lastAudible(audio) - audioStart + 0.25))
        let time = { (s: Double) in CMTime(seconds: s, preferredTimescale: 90_000) }

        let comp = AVMutableComposition()
        guard let picture = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let sound = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let mix = try await audioAsset.loadTracks(withMediaType: .audio).first else { throw Failure("Couldn't set up the movie.") }
        try sound.insertTimeRange(CMTimeRange(start: time(audioStart), duration: time(min(total, audioLength))), of: mix, at: .zero)

        var renderSize = CGSize.zero
        var fps: Float = 0
        var instructions: [AVVideoCompositionInstruction] = []
        var sources: [String: (asset: AVURLAsset, track: AVAssetTrack, range: CMTimeRange, size: CGSize, transform: CGAffineTransform)] = [:]
        for file in Set(videoClips.compactMap { $0.video }) {
            let asset = AVURLAsset(url: AudioStore.url(file))
            guard let t = try await asset.loadTracks(withMediaType: .video).first else { continue }
            let (range, natural, transform, rate) = try await t.load(.timeRange, .naturalSize, .preferredTransform, .nominalFrameRate)
            sources[file] = (asset, t, range, natural, transform)
            fps = max(fps, rate)
        }
        // the movie takes the size of the first video on the timeline (turned the way it plays)
        for c in videoClips.sorted(by: { $0.start < $1.start }) {
            guard let file = c.video, let s = sources[file] else { continue }
            let r = CGRect(origin: .zero, size: s.size).applying(s.transform)
            renderSize = CGSize(width: (abs(r.width) / 2).rounded() * 2, height: (abs(r.height) / 2).rounded() * 2)
            break
        }
        guard renderSize.width > 0, renderSize.height > 0 else { throw Failure("The project's videos are missing from MacBand's folder.") }

        for seg in segments(p, end: total) {
            let range = CMTimeRange(start: time(seg.start), end: time(seg.end))
            let inst = AVMutableVideoCompositionInstruction()
            inst.timeRange = range
            inst.backgroundColor = NSColor.black.cgColor
            inst.layerInstructions = []
            var filled = false
            if let file = seg.clip?.video, let s = sources[file] {
                // only as much as the file has; what is left of the clip is black
                let from = CMTimeAdd(s.range.start, time(seg.sourceStart))
                let have = CMTimeSubtract(s.range.end, from)
                let dur = CMTimeMinimum(range.duration, have)
                if dur.seconds > 0.001 {
                    try picture.insertTimeRange(CMTimeRange(start: from, duration: dur), of: s.track, at: range.start)
                    if dur < range.duration { picture.insertEmptyTimeRange(CMTimeRange(start: CMTimeAdd(range.start, dur), end: range.end)) }
                    filled = true
                    // turn it upright, then fit it inside the movie's frame, keeping its shape
                    let r = CGRect(origin: .zero, size: s.size).applying(s.transform)
                    let scale = min(renderSize.width / abs(r.width), renderSize.height / abs(r.height))
                    let fit = s.transform
                        .concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY))
                        .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                        .concatenating(CGAffineTransform(translationX: (renderSize.width - abs(r.width) * scale) / 2, y: (renderSize.height - abs(r.height) * scale) / 2))
                    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: picture)
                    layer.setTransform(fit, at: range.start)
                    inst.layerInstructions = [layer]
                }
            }
            if !filled { picture.insertEmptyTimeRange(range) }
            instructions.append(inst)
        }

        // An empty stretch at the end is dropped, and players would hold the last picture while the music goes on: put real
        // (black) pictures there, so the movie's picture is as long as its sound.
        let filled = picture.segments.last(where: { !$0.isEmpty })?.timeMapping.target.end ?? .zero        // (the track's own length counts empty stretches)
        let tail = CMTimeSubtract(time(total), filled)
        var blackFile: URL?
        defer { if let b = blackFile { try? FileManager.default.removeItem(at: b) } }
        let frameRate = Double(fps > 0 ? min(fps, 60) : 30)
        if tail.seconds > 0.001 {
            let url = try await blackMovie(seconds: tail.seconds, fps: frameRate)
            blackFile = url
            let black = AVURLAsset(url: url)
            guard let t = try await black.loadTracks(withMediaType: .video).first else { throw Failure("Couldn't set up the movie.") }
            let have = try await t.load(.timeRange)
            if picture.timeRange.end > filled { picture.removeTimeRange(CMTimeRange(start: filled, end: picture.timeRange.end)) }
            try picture.insertTimeRange(CMTimeRange(start: have.start, duration: CMTimeMinimum(have.duration, tail)), of: t, at: filled)
        }

        let video = AVMutableVideoComposition()
        video.renderSize = renderSize
        video.frameDuration = CMTime(value: 1000, timescale: CMTimeScale((frameRate * 1000).rounded()))
        video.instructions = instructions

        try? FileManager.default.removeItem(at: out)
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { throw Failure("This Mac can't encode the movie.") }
        ex.videoComposition = video
        ex.outputURL = out
        ex.outputFileType = out.pathExtension.lowercased() == "mov" ? .mov : .mp4
        ex.timeRange = CMTimeRange(start: .zero, duration: time(total))
        ex.shouldOptimizeForNetworkUse = true
        let watch = Task { @MainActor in
            while !Task.isCancelled { progress(Double(ex.progress)); try? await Task.sleep(nanoseconds: 200_000_000) }
        }
        defer { watch.cancel() }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in ex.exportAsynchronously { c.resume() } }
        guard ex.status == .completed else { throw Failure(ex.error?.localizedDescription ?? "The movie couldn't be written.") }
    }
}

extension Session {
    func exportVideo() {
        guard project.tracks.contains(where: { $0.audioClips.contains { $0.video != nil } }) else {
            errorMessage = "There is no video in this project. Add one with File ▸ Import ▸ Video File… first."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        panel.nameFieldStringValue = project.name + ".mp4"
        panel.title = "Export Video"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        stop()
        busyMessage = "Rendering audio…"
        // Offline rendering drives the live engine, so run it on the main thread after the overlay appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            Task { @MainActor in
                do {
                    try await self.renderVideo(to: url)
                    self.busyMessage = nil
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    self.busyMessage = nil
                    self.errorMessage = "Export failed: \(error.localizedDescription)"
                }
            }
        }
    }

    /// Renders the mix, then writes the movie around it.
    func renderVideo(to url: URL) async throws {
        let proj = project
        let mix = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: mix) }
        do { try engine.bounce(proj, to: mix) { _ in } }
        sequenceDirty = true; flushSequence()
        busyMessage = "Writing video…"
        // the render starts a hair before the song does (see `AudioEngine.bounce`)
        try await VideoExport.write(proj, audio: mix, audioStart: proj.seconds(atBeat: 0.06), to: url) { f in
            self.busyMessage = "Writing video… \(Int(f * 100))%"
        }
    }
}
#endif
