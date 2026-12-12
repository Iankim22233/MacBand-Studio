import Foundation

/// Vibrato on the notes selected in the piano roll (see `Vibrato`).
extension Session {
    /// The notes of the open pattern that are selected and can carry vibrato (slide notes only glide).
    var vibratoNotes: [Note] {
        guard let loc = selectedClipLocation else { return [] }
        return project.tracks[loc.track].clips[loc.clip].notes.filter { selectedNoteIDs.contains($0.id) && !$0.isSlide }
    }

    /// Puts vibrato on the selected notes, or takes it off (nil). One undo step.
    func setVibrato(_ v: Vibrato?) {
        guard let loc = selectedClipLocation, !vibratoNotes.isEmpty else { return }
        let ids = Set(vibratoNotes.map { $0.id })
        edit { p in
            for i in p.tracks[loc.track].clips[loc.clip].notes.indices where ids.contains(p.tracks[loc.track].clips[loc.clip].notes[i].id) {
                p.tracks[loc.track].clips[loc.clip].notes[i].vibrato = v
            }
        }
    }

    /// Changes the vibrato of the selected notes that have one (a slider moving; the undo step is made when it starts).
    func adjustVibrato(_ change: (inout Vibrato) -> Void) {
        guard let loc = selectedClipLocation else { return }
        let ids = Set(vibratoNotes.filter { $0.vibrato != nil }.map { $0.id })
        guard !ids.isEmpty else { return }
        modify { p in
            for i in p.tracks[loc.track].clips[loc.clip].notes.indices where ids.contains(p.tracks[loc.track].clips[loc.clip].notes[i].id) {
                if var v = p.tracks[loc.track].clips[loc.clip].notes[i].vibrato { change(&v); p.tracks[loc.track].clips[loc.clip].notes[i].vibrato = v }
            }
        }
    }
}
