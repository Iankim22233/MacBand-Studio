import Foundation
import CoreGraphics

/// A view that can say where in the song a point on it is, for the hold-B sound preview.
@MainActor
protocol PreviewTarget: AnyObject {
    /// The beat of the song under `point` (in the view's own coordinates), and the track to play on its own (the piano roll plays just the pattern
    /// it is showing; the arrangement plays the whole project, `nil`). Nil where there is nothing to preview (the piano keys, no pattern open).
    func previewSpot(at point: CGPoint) -> (beat: Double, track: UUID?)?
    /// The notes to hold instead of playing the song, when the point is on a note: the track they belong to, and the note under the point or the
    /// whole selection it is part of. Nil everywhere else.
    func previewNotes(at point: CGPoint) -> (track: UUID, notes: [Note])?
}

extension PreviewTarget {
    func previewNotes(at point: CGPoint) -> (track: UUID, notes: [Note])? { nil }
}

/// Sound preview, like holding Alt and the right mouse button in FL Studio: while B is held the music plays from the spot under the mouse, and
/// when it is let go it stops and the playhead goes back to where it was. Over a note it instead sounds that note (or the selected notes it is
/// part of) for as long as B is held, like holding the key down.
extension Session {
    /// Starts playing from `beat` (only `track` is heard when given). Does nothing while recording or already previewing.
    func startPreview(from beat: Double, track: UUID?) {
        guard !previewing, recorder == nil, !transport.isRecording else { return }
        previewing = true
        previewReturnBeat = transport.beat
        previewSolo = track
        if engine.isPlaying { stop() }
        applyMix()
        play(from: max(0, beat))
    }

    /// Sounds `notes` on `track` and keeps them sounding until `endPreview`, like holding the keys down. The song is left alone.
    func startNotePreview(track: UUID, notes: [Note]) {
        guard !previewing, recorder == nil, !transport.isRecording, !notes.isEmpty else { return }
        previewing = true
        var seen = Set<Int>()
        for n in notes where seen.insert(n.pitch).inserted {
            engine.noteOn(trackID: track, pitch: n.pitch, velocity: n.velocity)
            previewHeld.append((track, n.pitch))
        }
    }

    /// Stops the preview and puts the playhead back.
    func endPreview() {
        guard previewing else { return }
        previewing = false
        if !previewHeld.isEmpty {
            for h in previewHeld { engine.noteOff(trackID: h.track, pitch: h.pitch) }
            previewHeld = []
            return
        }
        stop()
        previewSolo = nil
        seek(to: previewReturnBeat)
        applyMix()
    }

    /// The project as the mixer should hear it: while previewing a pattern, only its track.
    var mixProject: Project {
        guard let solo = previewSolo else { return project }
        var p = project
        for i in p.tracks.indices { p.tracks[i].solo = p.tracks[i].id == solo; if p.tracks[i].id == solo { p.tracks[i].mute = false } }
        return p
    }
}

#if os(macOS)
import AppKit

extension Session {
    /// B went down with the mouse at `windowPoint` in `window`: find the piano roll or arrangement under it and start previewing from there.
    /// Returns false when the mouse isn't over something that can be previewed.
    @discardableResult
    func previewKeyDown(window: NSWindow, windowPoint: NSPoint) -> Bool {
        guard !previewing, let content = window.contentView else { return false }
        var v: NSView? = content.hitTest(content.convert(windowPoint, from: nil))
        while let view = v {
            if let target = view as? PreviewTarget {
                let local = view.convert(windowPoint, from: nil)
                if let held = target.previewNotes(at: local) {
                    startNotePreview(track: held.track, notes: held.notes)
                    return previewing
                }
                guard let spot = target.previewSpot(at: local) else { return false }
                startPreview(from: spot.beat, track: spot.track)
                return previewing
            }
            v = view.superview
        }
        return false
    }
}
#endif
