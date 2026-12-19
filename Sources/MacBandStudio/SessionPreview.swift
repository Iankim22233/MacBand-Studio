import Foundation
import CoreGraphics

/// A view that can say where in the song a point on it is, for the hold-B sound preview.
@MainActor
protocol PreviewTarget: AnyObject {
    /// The beat of the song under `point` (in the view's own coordinates), and the track to play on its own (the piano roll plays just the pattern
    /// it is showing; the arrangement plays the whole project, `nil`). Nil where there is nothing to preview (the piano keys, no pattern open).
    func previewSpot(at point: CGPoint) -> (beat: Double, track: UUID?)?
}

/// Sound preview, like holding Alt and the right mouse button in FL Studio: while B is held the music plays from the spot under the mouse, and
/// when it is let go it stops and the playhead goes back to where it was.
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

    /// Stops the preview and puts the playhead back.
    func endPreview() {
        guard previewing else { return }
        previewing = false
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
                guard let spot = target.previewSpot(at: view.convert(windowPoint, from: nil)) else { return false }
                startPreview(from: spot.beat, track: spot.track)
                return previewing
            }
            v = view.superview
        }
        return false
    }
}
#endif
