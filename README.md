# MacBand Studio

A bigger sibling of MacBand: the same simple, uncluttered DAW (VST3 + AU hosting, MIDI and band-project import/export,
tempo lane, volume automation, slide notes, Vocal Tune) with a sheet music editor, a huge sound library, drum tools
and a Vista-style interface.

**iPhone and iPad:** the same app runs on iOS, sharing this code: see [iOS/README.md](iOS/README.md).

Build: `./build.sh` → `MacBand Studio.app`. It has its own settings folder (`~/Library/Application Support/MacBand Studio`)
and bundle id (`com.macband.studio`), so it never touches MacBand's data. Projects (`.macband`) open in both.

## The look

Every clickable thing is a sharp square with a thin white frame and a vertical gradient (light at the top, saturated
at the bottom), set in Tahoma. Toggles that are off are the same face in a dimmer colour; pressed buttons darken.
That covers buttons, tabs, menus, track and mixer rows, colour swatches, checkboxes, steppers, list rows, and the
sliders and faders (square glossy thumb on a filled bar).

The colour follows the system accent colour. **View ▸ Button Color** can fix it to red, blue, green, orange, purple or
graphite instead.

## Sounds (⌘B or the instrument button in the Inspector)

The Sound Library lists everything that can make sound, with search, categories and an audition button (click a sound
to hear it, double-click to use it):

| Source | What |
|---|---|
| General MIDI | the 128 built-in sounds and **9 drum kits** (Standard, Room, Power, Electronic, TR-808, Jazz, Brush, Orchestra, SFX) |
| GarageBand | the sampled instruments in `/Library/Application Support/GarageBand/Instrument Library` (pianos, strings, basses, organs, kits) |
| Logic Pro | the ~500 sampler instruments in `/Library/Application Support/Logic/Sampler Instruments`: pianos, basses, keys, guitars, orchestral, world, and about 140 electronic drum kits (808, 909, CR-78, TR-606, trap, house, lo-fi…) plus percussion |
| SoundFonts | every preset inside the `.sf2` files in `~/Library/Audio/Sounds/Banks` (and **Add SoundFont…** for any other file) |
| Plugins | your AU and VST3 instruments |

Notes on the Apple libraries:

* They load through Apple's own sampler, so they sound like they do in GarageBand and Logic. The samples are read from
  where Apple installed them; nothing is copied.
* Some instruments reference sample files that aren't installed on this Mac. The first time the library opens it tries
  each one in the background (about a minute, remembered afterwards) and hides the ones that can't load; "Show unavailable"
  lists them.
* Logic's *synth* instruments (Alchemy, Retro Synth, ES2…) and Drum Kit Designer are plugins that only run inside
  Apple's apps, so they can't be loaded here. The sampled instruments are what's available.

## Drums

* Drum tracks show the General MIDI drum names (Kick, Snare, Closed Hi-Hat…) as colour-coded pads beside the piano roll.
* **Step Sequencer** tab: a grid per drum. Click or drag to paint hits, ⌥-click for an accent, click a drum name to hear
  it, 1/4 – 1/32 steps, add any other drum as a row, one-click patterns (four on the floor, rock, hip hop, hats).
* Drum notation uses the standard percussion staff (kick on the bottom space, snare on the third, × hi-hats, ◇ open hat).

## Sheet music (Score tab)

Shows the selected pattern as notation and edits the same notes as the piano roll.

* Grand staff for wide-ranging parts, treble or bass clef otherwise, percussion staff for drums; key signature from the
  project key (or pick one), any time signature including 6/8, ties across barlines, dotted notes, rests, beams,
  accidentals that follow the key and reset each bar.
* **Note tool**: click the staff to place a note of the chosen length (palette `1 … 1/32`, `•` for dotted).
  **Select tool**: click or rubber-band notes, drag up/down to change pitch (by staff step, in the key), left/right to move
  in time. **Erase tool** (or right-click) removes notes.
* Keys: ↑/↓ semitone (⇧ octave), ←/→ nudge in time, `1`–`6` note length, `.` dotted, ⌫ delete, ⌘A select all.
* ♯ / ♭ buttons raise or lower the selection; a moving playhead follows playback.
* **Export Score**: PDF (printable, paginated) or MusicXML (opens in MuseScore, Finale, Sibelius, Dorico).

## Piano roll tools

**Placing notes:** the roll starts on the Select tool. Hold **⌘** and a see-through note follows the pointer (snapped to the grid); click to place it, drag to stretch it. Let go of ⌘ and you are back to selecting. The Draw / Select / Erase buttons (and P, V, E) still work. Draw stays on until you pick another tool.

**Moving notes with the keys:** ↑ / ↓ (with or without ⇧) move the selected notes one row, every note by the same amount. **⌘↑ / ⌘↓** move them a whole octave. ← / → move by the grid, ⇧← / ⇧→ by a bar.

**Colours:** the buttons, sliders and toggles in the Inspector and in each mixer strip take the colour of their instrument. Everything else keeps the system accent colour.

The **Tools** menu works on the selected notes (or the whole pattern): quantize (100% / 50% / with lengths), swing,
humanize, legato, reverse, transpose, fit to the scale, add major/minor/seventh chords or octaves, arpeggiate, louder/softer.

**Slides:** a slide note glides the note that is sounding to its own pitch. Select two or more notes (a melody, one note after another) and press **Slide** (or **S**): the first becomes one long note and the rest become slide notes under it, so the pitch glides from note to note. Press it again to take the slide apart. In the piano roll a slide is drawn as a ribbon running from the pitch it leaves to the pitch it reaches, with a round handle at each end. Drag the ribbon sideways (or its right handle) to make the glide longer (slower) or shorter (faster); the notes at either end keep their pitch. Drag the left handle to change when it begins. A quick glide shows the note it arrives on held after the ribbon, up to where the next glide or the long note ends. The slide next to it follows, so the chain stays connected (one glide gets slower as the next gets faster). With nothing selected, Slide just decides whether newly drawn notes are slide notes.

**Slides at the same spot:** when slides overlap in time (two voices sliding together, say a low note and a high note each with a slide up an octave) each slide glides its own note, the lowest slide the lowest note and so on up; the track has only one pitch bend, so the glides are averaged into it (equal glides, like the octave, come out exact). Slides stacked on a single note go one after the other.

**Slide transition (Inspector, with a pattern open):** select a note in the piano roll, pick **Before note** or **After note**, set the **Speed** (how long the glide lasts, from a whole beat down to a 32nd) and press **Apply to Selected Note**. *Before note*: of the notes within 4 beats before it, the ones closest in pitch slide into it (a short glide over the tail of each, arriving as it ends); if two are equally near, say one above and one below, both slide to it. *After note*: the selected note slides on to the closest note, by pitch, within 4 beats after it (if two tie, the earlier one). Notes of the same pitch are skipped, and a note that already has a slide is left alone. The slide is tied to the note it glides, so it still glides that note when others (a chord, a bass line) sound at the same time; note that all notes of a track share one pitch bend, so the others sounding during the glide are bent too.

## Visualizer

The **Visualizer** tab (or **View ▸ Visualizer Window**, ⌥⌘V, which can go full screen) has two kinds of picture:

* **All Notes**: every track's notes in one big piano roll, each track in its own colour, scrolling past a playhead and
  lighting up as they sound (or the whole song at once with Follow off).
* **Circle** and **Rings** follow the notes that are playing, each track in its own colour. Circle is a pitch wheel (the
  twelve note names around it, higher octaves further out): every sounding note is a glowing circle with a ripple when it
  starts, and a chord is joined by a shape. Rings has one ring per track, and notes light up on their track's ring by pitch.
  A project with no notes (audio only) shows the live spectrum in these two instead.
* **Wave** is a waveform viewer: the output scrolls smoothly to the left, new sound entering on the right, above the live
  spectrum curve. The **Speed** slider sets how many seconds of sound fit across the picture (0.02 s to 3 s, 0.1 s to start): the
  faster it moves, the closer the zoom, so at the default you see the shape of each wave cycle and further out only the outline.
* **Spectrum shapes** driven by the real audio output: Bars, Mirror, Mountains and Dots, in Accent, Rainbow, Fire
  or Ice colours.

### 3D Stage

**View ▸ 3D Stage Window** (⌥⌘J, or the **3D Stage** button in the Visualizer tab) opens a 3D band in a window of its own, in
the spirit of midis2jam2: every track with notes gets an instrument on a stage, chosen from its sound, and it plays along.

* **Piano, organ, mallets**: the keys go down (and glow in the track's colour) as notes sound, with the coming notes falling
  towards them.
* **Guitar, bass, violin family**: fingers appear on the frets for each sounding note (a chord goes on separate strings), the
  string buzzes, and violins and cellos are bowed (the bow sweeps across the strings while it plays).
* **Trumpet, trombone, sax**: valves go down by pitch, the bell glows and dots drift out of it. **Flute**: keys close by pitch.
* **Synths and everything else**: a row of light pillars that rise with the notes.
* **Drums**: the kick, snare, toms, hi-hat, crash, ride and a percussion pad are hit by the right MIDI notes, with sticks.
* **Spotlight**: when one or two instruments are playing (a solo or a duet), the house lights go down and a spotlight picks
  them out. Drums behind them don't count, and drums playing alone get the light too (a drum solo). The light comes on only after
  the same instruments have played for a full measure, and goes off as soon as someone else joins (or everyone stops). Muted
  tracks are silent on stage, and **Solo** on a track makes it the soloist. An instrument counts as playing for a moment after
  each note, so the light doesn't flicker between notes.

Drag to orbit, scroll to zoom, double-click to reset the camera; the window can go full screen. Plug-in and GarageBand sounds
are told apart by their name (a track called "Trumpet" is a trumpet). `--jamtest` checks the instruments and the spotlight rule,
and `--jamshots <dir>` renders pictures of the stage.

## Video clips

**File ▸ Import ▸ Video File…** (⌥⌘I), or drop a `.mov`, `.mp4` or `.m4v` onto the window, puts a video on an audio track at the playhead.
The video's own sound is the clip's audio (a video without sound gets a silent clip), so it can be moved, trimmed and muted like any audio
clip, and the arrangement shows a strip of its frames with the waveform over it. The picture shows in the **Video window**
(**View ▸ Video Window**, ⌥⌘M, which opens by itself on import): it plays with the song, jumps when you move the playhead,
and shows nothing where no video clip is. It is a small floating panel that stays above MacBand's windows and doesn't take the focus
when you click it, so you can keep working in the main window with the picture in view (drag it anywhere, resize it by its edges;
**View ▸ Keep Video on Top** turns the floating off). It remembers where you left it. The video files are kept with the project (next to it in the “… Audio” folder).
A video this Mac can't decode (AV1 from YouTube, on a Mac without an AV1 decoder, for example) is converted to H.264 when you import it, if ffmpeg is installed (`brew install ffmpeg`); without ffmpeg you get a message saying so, instead of a black picture.
**Trim a video by dragging its ends** in the arrangement: drag the right end to cut off the end, the left end to skip the beginning (the other end stays where it is; neither can go past the video's own length). The picture, the sound and the frame strip follow. The same works for audio clips; ⌥ or ⌘ drags without snapping.
Not yet: exporting the picture together with the bounce.

## Count-in before recording

Pressing **Record** with the song stopped first counts one bar down on screen (**4/4, 3/4, 2/4, 1/4**, one per beat at the song's tempo,
with a click that is heard even when the metronome is off), then recording starts on the next downbeat. Press Record, Space or Esc
during the count to call it off. If the song is already playing, recording starts right away. `--countdowntest` checks the sequence and timing.

## Tags

A **tag lane** under the ruler lets you mark places in the song. **Click** the lane to mark a spot, or **drag** along it to mark an area; a new
tag asks **Add this tag?** with a name to type: **Add Tag** keeps it, **Cancel** (or Esc) takes it away again. Click a tag to move the playhead there, drag it to move it, drag the edges of an area to stretch it, double-click to
rename. Right-click a tag for Rename, Next Colour, Loop This Area and Delete (right-click the empty lane for Add Tag Here / Tag the Loop Area).
**T** tags the playhead; the **Tags** menu has Add Tag at Playhead, Tag the Loop Area, Previous/Next Tag (⌥⌘[ and ⌥⌘]) and Clear All Tags.
Each tag also draws a thin line through the tracks (and a faint wash over its area). Tags are saved with the project and written into exported
MIDI files as markers. `--tagtest` checks all of this.

## Detecting the tempo of what you play

Play without worrying about the click: **Record ▸ Detect the Tempo of What I Play** (on) works out the tempo of a take when you stop recording. It
looks at where the notes fall, not at how fast the fastest ones are, so eighth notes, triplets and sixteenths don't throw it off: a note on the beat
counts most, one on an eighth, triplet or sixteenth place counts less (but counts), one on none of them counts against that tempo, and a tempo
whose bars repeat scores higher. A bar of quarters with a triplet run in it reads as the quarter-note tempo, not as a tempo made of the triplets.
If the song has nothing else in it, the song is set to that tempo and the notes are moved onto its beat grid (one undo step), so Quantize,
Swing and the grid then line up with how you played. If other tracks or tempo changes exist, the song is left alone and the tempo is just reported.
Evenly spaced notes fit a tempo and its double equally well, so the message also offers the other reading ("or 76").
**Tools ▸ Timing ▸ Detect Tempo of These Notes** (or **Record ▸ Detect Tempo of the Selected Notes**) does the same for notes already in a pattern.
It needs at least 6 notes spread over 2 seconds; MIDI recording only (not audio). `--tempotest` checks it.

## Tune (cents)

Every instrument track has a **Tune** slider in the Inspector (−100 to +100 cents, a cent being a hundredth of a semitone), and the **Master** has
one for the whole mix (−32 cents is the same as A = 432 Hz). Double-click the number to put it back to 0. Instruments tuned with the sampler
(General MIDI, SoundFont and GarageBand sounds, drums) are tuned inside the sampler; plug-ins such as Vital are held at a small pitch bend
(sent with every note, so it works whatever the playback position, and the plug-in's bend range is widened if a slide needs more), which keeps
slides working on top of the tuning; the master tune runs the whole mix through a pitch shifter that is bypassed while it is 0. Tuning is saved
with the project and is in bounces. `--centstest` measures the pitch that comes out (including Vital).
## Loop count

Drag in the strip above the ruler to set a loop and press **Loop** (L) to play it. By default it loops for ever. **Right-click the loop strip** to
choose how many times it plays before the song goes on past it: **Loop for Ever**, **2, 4 or 8 Times, Then Play On**, or **Loop a Set Number of
Times…** to type your own number (0 or empty = for ever). A loop with a set number shows **×N** on the strip. The count is saved with the
project; the first time through counts as one, so 3 plays the loop three times and then continues with the rest of the song (MIDI, audio clips
and tempo changes all follow).

## Vibrato

Select notes in the piano roll and open **Vibrato** in the Inspector (with a pattern open): **Turn On** gives them a gentle pitch wobble, shown as a
wavy line along the note. **Depth** is how far the pitch swings either side (5 to 200 cents; 100 is a semitone), **Rate** how fast (2 to 10 Hz, the
speed stays the same whatever the tempo) and **Delay** how long the note stays steady before the wobble eases in. The sliders change every selected
note that has vibrato. It is made of pitch bend, so it works with any sound that follows pitch bend (the built-in sounds, most plug-ins) and is
included in exported MIDI files; on a note that slides the wobble rides on the slide. Like slides, it bends everything sounding on that track at
that moment, so it suits a melody line best.

## Levels: Trim, Auto Balance, Bass

Every track has a **Trim** (dB) on top of its fader. **Auto Balance** (Mixer tab, or ⇧⌘L) measures how loud each track
really is and sets the trims so tracks sit at the same level and the mix reaches a healthy loudness; it also runs after a MIDI
import. The measurement counts very low and very high frequencies more heavily, so bass-heavy or hissy tracks aren't lifted
too far. The master strip has a **Bass** control (a low shelf) for taste. Track panels glow with their live loudness.

## Projects folder, chooser, introduction and GarageBand import
- The first time it starts, MacBand makes a **MacBand** folder beside your GarageBand folder (`~/Music/MacBand`), puts a small *Welcome to MacBand* song in it, and plays an animated introduction (replay it any time from **Help ▸ Show Introduction**).
- **File ▸ Open…** (⌘O) shows a chooser with the projects in that folder, recent ones, and others Spotlight finds. **Open File…** (⌥⌘O) is the normal file dialog.
- **GarageBand import:** on that first start every `.band` project in `~/Music/GarageBand` is converted into the MacBand folder, and a message tells you what happened. Each audio stem becomes an audio track, and the tempo, time signature and key come across. GarageBand keeps its notes and instruments in a private file nothing else can read, so those can't be imported. Your GarageBand projects are never changed. Later, use **File ▸ Import ▸ Band Project…** or drop a `.band` onto the window.

## Master track (effects on the whole mix)

Click **Master** under the track list (or **FX** on the Master strip in the Mixer) to open the Master panel in the Inspector. **Add Effect to
Master** puts an Audio Unit or VST3 effect on everything you hear, so one reverb, compressor or EQ covers the whole song instead of one
instrument. Effects run in the order shown (top to bottom), then through the limiter that protects your speakers; each can be bypassed
(power button), opened (sliders button) or removed (×). They are saved with the project, undo/redo works, and exports include them.
The Master panel also has the master volume and bass. The level meter and the Visualizer now listen after the master effects.

## Auto Save

Changes are saved to the project's file about ten seconds after you make them, when you switch to another app, and when you
quit. Before overwriting a file it keeps a backup of what was there (at most one every ten minutes, the last ten kept, in
`Backups/<project>` inside the support folder). An untitled project is kept as a recovery copy and offered back at the next
launch. Turn it off with **File ▸ Auto Save** or the project dropdown, which also shows when it last saved.

## Track height

Make the tracks taller or shorter with the slider above the track list or ⌘-scroll over the timeline (⌥-scroll and pinch
still zoom the time axis). It is remembered between launches.

## Fixed along the way (also in MacBand)

Export Audio (WAV) rendered every built-in sound as the same plain tone, because Apple's sampler forgets its instrument
when the engine switches to offline rendering. Both apps now reload the sounds before bouncing.

## Developer flags (run `MacBandStudio --flag`)

`--selftest` · `--uitest` · `--soundtest` (library, loading, rendering, audition) · `--soundtest-live` (decay envelopes) ·
`--steptest` · `--scoretest` (notation engine) · `--scoreuitest` (mouse and keyboard editing) · `--toolstest` · `--centstest` · `--tempotest` · `--tagtest` · `--countdowntest` · `--videotest` · `--videomake out.mov` (a test movie) · `--balancetest` · `--visualtest` · `--visualshots <dir>` · `--jamtest` · `--jamshots <dir>` · `--autosavetest` · `--projecttest` · `--bandtest` (GarageBand import) · `--mastertest` (Master track effects) · `--introshots <dir>` · `--soundtest-after` · `--stresstest <plugin>` ·
`--scoreshots <dir>` (renders test scores to PNG) · `--scoreexport <dir>` (PDF + MusicXML) ·
`--demo-song [--demo-panel editor|steps|score|mixer|sounds] [--demo-track N] [--demo-video movie.mov [--demo-video-beat N]] [--demo-cents N] [--demo-master] [--demo-shot out.png]` ·
`--eventlog` (mouse events to `~/Library/Logs/MacBand-events.log`).
