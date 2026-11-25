import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import Combine

final class ArrangementState: ObservableObject {
    @Published var scrollX: CGFloat = 0      // beats
    @Published var scrollY: CGFloat = 0      // points
    @Published var ppb: CGFloat = 26         // points per beat
    /// The tempo lane is out of the way until the Tempo drop-down button above the track list opens it; remembered between launches.
    @Published var showTempo: Bool = UserDefaults.standard.bool(forKey: "showTempoLane") { didSet { UserDefaults.standard.set(showTempo, forKey: "showTempoLane") } }

    static let loopH: CGFloat = 14
    static let rulerH: CGFloat = 38
    static let tagH: CGFloat = 22
    static let tempoH: CGFloat = 52
    static var tempoTop: CGFloat { rulerH + tagH }
    static let minRowH: CGFloat = 44, maxRowH: CGFloat = 220, defaultRowH: CGFloat = 70
    /// Height of every track, adjustable with the slider above the track list or ⌘-scroll; remembered between launches.
    @Published var rowH: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "trackHeight")
        return v > 0 ? min(ArrangementState.maxRowH, max(ArrangementState.minRowH, CGFloat(v))) : ArrangementState.defaultRowH
    }() { didSet { UserDefaults.standard.set(Double(rowH), forKey: "trackHeight") } }
    var headerH: CGFloat { Self.rulerH + Self.tagH + (showTempo ? Self.tempoH : 0) }
}

struct ArrangementView: View {
    @EnvironmentObject var session: Session
    @StateObject private var state = ArrangementState()
    @Environment(\.compactLayout) private var compact

    var body: some View {
        HStack(spacing: 0) {
            TrackHeaderColumn(state: state).frame(width: compact ? 156 : 214)
            Divider().overlay(Theme.line)
            TimelineRepresentable(session: session, state: state)
        }
        .background(Theme.well)
    }
}

// MARK: - Track headers

struct TrackHeaderColumn: View {
    @EnvironmentObject var session: Session
    @ObservedObject var state: ArrangementState
    @Environment(\.compactLayout) private var compact

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if !compact {
                    SectionLabel(text: "Tracks").lineLimit(1).fixedSize()
                    Spacer(minLength: 2)
                    Image(systemName: "arrow.up.and.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.faint)
                        .frame(width: 14, height: 20).contentShape(Rectangle())
                        .onTapGesture(count: 2) { state.rowH = ArrangementState.defaultRowH }
                        .help("Double-click to reset the track height")
                }
                VistaSlider(value: Binding(get: { Double(state.rowH) }, set: { state.rowH = CGFloat($0) }), in: Double(ArrangementState.minRowH)...Double(ArrangementState.maxRowH))
                    .frame(width: compact ? 40 : 46)
                    .help("Track height (also ⌘-scroll over the tracks)")
                Button { state.showTempo.toggle() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "waveform.path.ecg").font(.system(size: 11, weight: .semibold))
                        Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).rotationEffect(.degrees(state.showTempo ? 180 : 0))
                    }
                    .foregroundStyle(.white).padding(.horizontal, 6).frame(height: 24)
                    .background(VistaFace(state: state.showTempo))
                }
                .buttonStyle(.plain)
                .help(state.showTempo ? "Hide the tempo lane" : "Show the tempo lane (tempo changes and glides)")
                AddTrackMenu()
            }
            .padding(.horizontal, compact ? 6 : 10)
            .frame(height: state.headerH)
            .background(Theme.panel)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }

            // The rows scroll under the header above them. A SwiftUI clip only hides them: a row scrolled up under the
            // buttons would still take their clicks. This container clips mouse hits as well.
            ClippedScrollHost(scrollY: state.scrollY, contentHeight: CGFloat(session.project.tracks.count) * state.rowH + 200) {
                VStack(spacing: 0) {
                    ForEach(session.project.tracks) { t in
                        TrackHeaderRow(track: t, selected: t.id == session.selectedTrackID && !session.masterSelected, levels: session.levels, height: state.rowH)
                    }
                    Color.clear.frame(height: 200)
                }
                .environmentObject(session)
                .buttonStyle(VistaButtonStyle())
                .preferredColorScheme(.dark)
            }
            MasterHeaderRow()
        }
        .background(Theme.panel)
    }
}

#if os(macOS)
/// The Master track, pinned under the track list: select it to put effects on the whole mix.
struct MasterHeaderRow: View {
    @EnvironmentObject var session: Session
    @ObservedObject private var theme = ButtonTheme.shared
    var body: some View {
        let selected = session.masterSelected
        let count = session.project.masterInserts.count
        HStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(selected ? 0.9 : 0.45)).frame(width: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text("Master").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(count == 0 ? "All tracks · no effects" : "All tracks · \(count) effect\(count == 1 ? "" : "s")").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            .padding(.leading, 10)
            Spacer(minLength: 4)
            Image(systemName: "slider.horizontal.3").font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).padding(.trailing, 12)
        }
        .frame(height: 48)
        .background(VistaFace(state: selected, base: NSColor(white: 0.5, alpha: 1), border: selected ? 1 : 0.75).opacity(selected ? 0.95 : 0.6))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { session.selectMaster(); session.showInspector = true }
        .help("The Master track: effects here work on the whole mix")
    }
}

/// Shows SwiftUI content taller than its frame, scrolled by `scrollY`. Everything outside the frame is neither drawn nor clickable.
struct ClippedScrollHost<Content: View>: NSViewRepresentable {
    let scrollY: CGFloat
    let contentHeight: CGFloat
    @ViewBuilder var content: () -> Content

    final class Container: NSView {
        var host: NSHostingView<Content>?
        override var isFlipped: Bool { true }
        override func layout() {
            super.layout()
            host?.frame.size.width = bounds.width
        }
    }

    func makeNSView(context: Context) -> Container {
        let c = Container()
        c.wantsLayer = true
        c.clipsToBounds = true
        c.layer?.masksToBounds = true
        let h = NSHostingView(rootView: content())
        h.autoresizingMask = []
        c.addSubview(h)
        c.host = h
        return c
    }

    func updateNSView(_ c: Container, context: Context) {
        c.host?.rootView = content()
        c.host?.frame = CGRect(x: 0, y: -scrollY, width: c.bounds.width, height: contentHeight)
    }
}
#else
/// Shows SwiftUI content taller than its frame, scrolled by `scrollY`. Everything outside the frame is neither drawn nor touchable.
struct ClippedScrollHost<Content: View>: UIViewRepresentable {
    let scrollY: CGFloat
    let contentHeight: CGFloat
    @ViewBuilder var content: () -> Content

    final class Container: UIView {
        var host: UIView?
        override func layoutSubviews() {
            super.layoutSubviews()
            host?.frame.size.width = bounds.width
        }
    }

    func makeUIView(context: Context) -> Container {
        let c = Container()
        c.clipsToBounds = true
        c.backgroundColor = .clear
        let h = UIHostingConfiguration { content() }.margins(.all, 0).makeContentView()
        h.backgroundColor = .clear
        c.addSubview(h)
        c.host = h
        return c
    }

    func updateUIView(_ c: Container, context: Context) {
        if let h = c.host as? UIContentView { h.configuration = UIHostingConfiguration { content() }.margins(.all, 0) }
        c.host?.frame = CGRect(x: 0, y: -scrollY, width: c.bounds.width, height: contentHeight)
    }
}
#endif

struct AddTrackMenu: View {
    @EnvironmentObject var session: Session
    var body: some View {
        Menu {
            Button("Instrument Track from Sound Library…") { session.soundTarget = .newTrack }
            Button("Audio Track (record or import vocals)") { session.addAudioTrack() }
            Button("Import Audio…") { session.importAudio() }
            Divider()
            InstrumentMenuItems(allowDrums: true) { session.addTrack(instrument: $0) }
        } label: {
            Image(systemName: "plus").font(Theme.vista(12)).foregroundStyle(.white)
                .frame(width: 24, height: 24).vistaBackground()
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Add track")
    }
}

/// The strip on the left of a track header: the track's colour, filling from the bottom with the track's live volume.
struct LevelBar: View {
    let color: Color
    let level: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.55))
                Rectangle().fill(LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                    .frame(height: g.size.height * CGFloat(min(1, max(0, level))))
            }
        }
        .frame(width: 8)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.black.opacity(0.5)).frame(width: 1) }
    }
}

struct TrackHeaderRow: View {
    @EnvironmentObject var session: Session
    let track: Track
    let selected: Bool
    /// The panel brightens with the instrument's live volume and returns to its normal brightness when it's quiet.
    @ObservedObject var levels: TrackLevels
    let height: CGFloat
    @State private var renaming = false
    @State private var nameText = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            LevelBar(color: Palette.color(track.colorIndex), level: levels.level[track.id] ?? 0)
            VStack(alignment: .leading, spacing: 3) {
                if renaming {
                    TextField("", text: $nameText).textFieldStyle(.plain).font(.system(size: 13, weight: .semibold))
                        .focused($focused)
                        .onSubmit { commit() }
                        .onEscape { renaming = false }
                } else {
                    Text(track.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        .shadow(color: .black.opacity(0.1 + 0.55 * (levels.glow[track.id] ?? 0)), radius: 1.5, x: 0, y: 1)
                        .onTapGesture(count: 2) { nameText = track.name; renaming = true; focused = true }
                }
                Text(track.kind == .audio ? "\(track.audioClips.contains { $0.hasVideo } ? "Video" : "Audio") · \(track.audioClips.count) clip\(track.audioClips.count == 1 ? "" : "s")" : track.instrument.displayName).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    .shadow(color: .black.opacity(0.1 + 0.55 * (levels.glow[track.id] ?? 0)), radius: 1.5, x: 0, y: 1)
            }
            .padding(.leading, 10)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Button { session.edit { p in if let i = p.tracks.firstIndex(where: { $0.id == track.id }) { p.tracks[i].mute.toggle() } } } label: {
                    SmallTag(text: "M", active: track.mute, color: Palette.color(track.colorIndex))
                }.buttonStyle(.plain).help("Mute")
                Button { session.edit { p in if let i = p.tracks.firstIndex(where: { $0.id == track.id }) { p.tracks[i].solo.toggle() } } } label: {
                    SmallTag(text: "S", active: track.solo, color: Palette.color(track.colorIndex))
                }.buttonStyle(.plain).help("Solo")
            }
            .padding(.trailing, 10)
        }
        .frame(height: height)
        .background(VistaFace(state: selected, base: Palette.nsColor(track.colorIndex), glow: levels.glow[track.id] ?? 0, border: selected ? 1 : 0.75).opacity(min(1, (selected ? 0.9 : 0.5) + 0.5 * (levels.glow[track.id] ?? 0))))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { session.selectedTrackID = track.id; if session.selectedTrack?.clips.contains(where: { $0.id == session.selectedClipID }) != true { session.selectedClipID = nil } }
        .contextMenu {
            Button("Rename") { nameText = track.name; renaming = true; focused = true }
            Button("Duplicate") { session.duplicateTrack(track.id) }
            Divider()
            Button("Delete", role: .destructive) { session.deleteTrack(track.id) }
        }
    }

    private func commit() {
        let n = nameText.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { session.edit { p in if let i = p.tracks.firstIndex(where: { $0.id == track.id }) { p.tracks[i].name = n } } }
        renaming = false
    }
}

// MARK: - Timeline (AppKit)

#if os(macOS)
struct TimelineRepresentable: NSViewRepresentable {
    let session: Session
    let state: ArrangementState
    func makeNSView(context: Context) -> TimelineView { TimelineView(session: session, state: state) }
    func updateNSView(_ v: TimelineView, context: Context) {}
}
#else
struct TimelineRepresentable: UIViewRepresentable {
    let session: Session
    let state: ArrangementState
    func makeUIView(context: Context) -> TimelineView { TimelineView(session: session, state: state) }
    func updateUIView(_ v: TimelineView, context: Context) {}
}
#endif

final class TimelineView: PlatformView {
    let session: Session
    let state: ArrangementState
    private var bag = Set<AnyCancellable>()
    private let playhead = CALayer()
    #if os(macOS)
    private var track: NSTrackingArea?
    #else
    var touchController: TouchInputController?
    #endif

    private enum Drag {
        case none
        case seek
        case loopNew(anchor: Double)
        case loopEdge(start: Bool)
        case loopMove(grab: Double, len: Double)
        case tempoPoint(id: UUID?, grabDX: Double)
        case tagNew(id: UUID, anchor: Double)
        case tagMove(id: UUID, grab: Double)
        case tagEdge(id: UUID, start: Bool)
        case clipMove(id: UUID, grabBeat: Double, origStart: Double, startRow: Int)
        case clipResize(id: UUID, origLen: Double)
        case audioMove(id: UUID, grabBeat: Double, origStart: Double)
        case audioTrim(id: UUID, startEdge: Bool, origStart: Double, origOffset: Double, origLength: Double)      // drag an end of an audio or video clip
        case marquee
        case pan
    }
    private var drag: Drag = .none
    private var pushedUndo = false
    private var mouseDownPoint: NSPoint = .zero
    private var frozenTempoRange: (Double, Double)?

    init(session: Session, state: ArrangementState) {
        self.session = session; self.state = state
        super.init(frame: .zero)
        clipsToBounds = true
        hostLayer.backgroundColor = Theme.ns.well.cgColor
        playhead.backgroundColor = NSColor.white.cgColor
        playhead.actions = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull()]
        hostLayer.addSublayer(playhead)
        #if os(iOS)
        backgroundColor = Theme.ns.well
        contentMode = .redraw                               // draw again when the size changes (a turn of the phone), never stretch
        installTouchInput()
        #endif
        session.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.needsDisplay = true; self?.updatePlayhead() } }.store(in: &bag)
        state.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.needsDisplay = true; self?.updatePlayhead() } }.store(in: &bag)
        session.transport.$beat.sink { [weak self] b in self?.followPlayhead(b) }.store(in: &bag)
    }
    required init?(coder: NSCoder) { fatalError() }

    #if os(macOS)
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = track { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t); track = t
    }
    #endif

    // MARK: Geometry

    private var ppb: CGFloat { state.ppb }
    private var headerH: CGFloat { state.headerH }
    private var rowH: CGFloat { state.rowH }
    private func x(_ beat: Double) -> CGFloat { (CGFloat(beat) - state.scrollX) * ppb }
    private func beat(_ x: CGFloat) -> Double { Double(x / ppb + state.scrollX) }
    private func rowTop(_ i: Int) -> CGFloat { headerH + CGFloat(i) * rowH - state.scrollY }
    private func row(at y: CGFloat) -> Int { Int(floor((y - headerH + state.scrollY) / rowH)) }
    private func snap(_ b: Double, _ grid: Double = 1) -> Double { grid > 0 ? (b / grid).rounded() * grid : b }
    private var project: Project { session.project }

    private func updatePlayhead() {
        let b = session.transport.beat
        let px = x(b)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        playhead.frame = CGRect(x: px - 0.75, y: 0, width: 1.5, height: bounds.height)
        playhead.isHidden = px < -2 || px > bounds.width + 2
        CATransaction.commit()
    }

    private func followPlayhead(_ b: Double) {
        if session.transport.isPlaying {
            let px = x(b)
            if px > bounds.width - 30 || px < 0 {
                state.scrollX = max(0, CGFloat(b) - 1)
                return
            }
        }
        updatePlayhead()
    }

    #if os(macOS)
    override func layout() { super.layout(); updatePlayhead() }
    #else
    override func layoutSubviews() { super.layoutSubviews(); updatePlayhead() }
    #endif

    // MARK: Drawing

    private static let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: Theme.ns.dim]
    private static let clipAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .semibold)]

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let p = project
        let bpb = p.beatsPerBar
        let w = bounds.width, h = bounds.height

        // Rows
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: headerH, width: w, height: h - headerH))
        for (i, t) in p.tracks.enumerated() {
            let top = rowTop(i)
            if top > h || top + rowH < headerH { continue }
            let sel = t.id == session.selectedTrackID
            ctx.setFillColor((sel ? NSColor(white: 1, alpha: 0.045) : (i % 2 == 0 ? NSColor(white: 1, alpha: 0.012) : NSColor.clear)).cgColor)
            ctx.fill(CGRect(x: 0, y: top, width: w, height: rowH))
            ctx.setFillColor(Theme.ns.line.cgColor)
            ctx.fill(CGRect(x: 0, y: top + rowH - 1, width: w, height: 1))
        }
        drawGrid(ctx, from: headerH, to: h, bpb: bpb)

        // Loop region
        if p.loopEnd > p.loopStart {
            let lx0 = x(p.loopStart), lx1 = x(p.loopEnd)
            ctx.setFillColor(Theme.accentNS.withAlphaComponent(p.loopEnabled ? 0.07 : 0.025).cgColor)
            ctx.fill(CGRect(x: lx0, y: headerH, width: lx1 - lx0, height: h - headerH))
        }

        drawTagBackdrop(ctx)

        // Clips
        for (i, t) in p.tracks.enumerated() {
            let top = rowTop(i)
            if top > h || top + rowH < headerH { continue }
            for c in t.clips { drawClip(ctx, c, track: t, top: top) }
            for c in t.audioClips { drawAudioClip(ctx, c, track: t, top: top) }
        }
        ctx.restoreGState()

        drawRuler(ctx, bpb: bpb)
        drawTagLane(ctx)
        if state.showTempo { drawTempoLane(ctx) }
    }

    private func gridSteps(_ bpb: Double) -> (bar: Double, beat: Bool) {
        var barStep = 1.0
        while Double(ppb) * bpb * barStep < 26 { barStep *= 2 }
        return (barStep, ppb >= 14)
    }

    private func drawGrid(_ ctx: CGContext, from y0: CGFloat, to y1: CGFloat, bpb: Double) {
        let (barStep, showBeats) = gridSteps(bpb)
        let first = Int(floor(Double(state.scrollX) / bpb)) - 1
        let last = Int(ceil(Double(state.scrollX + bounds.width / ppb) / bpb)) + 1
        for bar in first...max(first, last) where bar >= 0 {
            if showBeats {
                for b in 1..<Int(bpb.rounded(.up)) {
                    let bx = x(Double(bar) * bpb + Double(b))
                    ctx.setFillColor(NSColor(white: 1, alpha: 0.025).cgColor)
                    ctx.fill(CGRect(x: bx, y: y0, width: 1, height: y1 - y0))
                }
            }
            if Double(bar).truncatingRemainder(dividingBy: barStep) == 0 {
                let bx = x(Double(bar) * bpb)
                ctx.setFillColor(NSColor(white: 1, alpha: 0.07).cgColor)
                ctx.fill(CGRect(x: bx, y: y0, width: 1, height: y1 - y0))
            }
        }
    }

    private func drawClip(_ ctx: CGContext, _ c: Clip, track t: Track, top: CGFloat) {
        let r = CGRect(x: x(c.start), y: top + 5, width: max(4, CGFloat(c.length) * ppb), height: rowH - 10)
        if r.maxX < 0 || r.minX > bounds.width { return }
        let col = Palette.nsColor(t.colorIndex)
        let selected = c.id == session.selectedClipID
        let muted = t.mute
        let path = CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 0, cornerHeight: 0, transform: nil)
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.setFillColor(col.withAlphaComponent(muted ? 0.10 : (selected ? 0.34 : 0.22)).cgColor)
        ctx.fill(r)
        ctx.setFillColor(col.withAlphaComponent(muted ? 0.25 : 0.85).cgColor)
        ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 16))
        // mini notes
        if !c.notes.isEmpty {
            let lo = c.notes.map { $0.pitch }.min()!, hi = c.notes.map { $0.pitch }.max()!
            let span = max(11, hi - lo + 1)
            let area = CGRect(x: r.minX, y: r.minY + 20, width: r.width, height: r.height - 24)
            let nh = max(1.5, area.height / CGFloat(span))
            ctx.setFillColor(col.withAlphaComponent(muted ? 0.3 : 0.95).cgColor)
            for n in c.notes where !n.isSlide {
                let nx = r.minX + CGFloat(n.start) * ppb
                if nx > r.maxX || nx + CGFloat(n.length) * ppb < r.minX { continue }
                let ny = area.minY + CGFloat(hi - n.pitch) / CGFloat(span) * (area.height - nh)
                ctx.fill(CGRect(x: nx, y: ny, width: max(1.5, CGFloat(n.length) * ppb - 0.5), height: nh))
            }
        }
        // name
        if r.width > 24 {
            var a = Self.clipAttrs
            a[.foregroundColor] = NSColor(white: 0, alpha: muted ? 0.5 : 0.78)
            (c.name as NSString).draw(at: CGPoint(x: r.minX + 6, y: r.minY + 2), withAttributes: a)
        }
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor((selected ? Theme.accentNS : col.withAlphaComponent(muted ? 0.3 : 0.7)).cgColor)
        ctx.setLineWidth(selected ? 1.5 : 1)
        ctx.strokePath()
    }

    private func drawRuler(_ ctx: CGContext, bpb: Double) {
        let w = bounds.width
        let p = project
        ctx.setFillColor(Theme.ns.panel.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: ArrangementState.rulerH))

        // loop strip
        if p.loopEnd > p.loopStart {
            let r = CGRect(x: x(p.loopStart), y: 2, width: x(p.loopEnd) - x(p.loopStart), height: ArrangementState.loopH - 4)
            ctx.setFillColor(Theme.accentNS.withAlphaComponent(p.loopEnabled ? 0.9 : 0.28).cgColor)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 0, cornerHeight: 0, transform: nil)); ctx.fillPath()
            if p.loopCount > 0, r.width > 30 {                       // plays a set number of times: say how many
                let label = "×\(p.loopCount)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(p.loopEnabled ? 1 : 0.7)]
                let sz = label.size(withAttributes: attrs)
                label.draw(at: CGPoint(x: min(r.maxX, bounds.width) - sz.width - 4, y: r.minY + (r.height - sz.height) / 2), withAttributes: attrs)
            }
        }

        // bars
        let (barStep, showBeats) = gridSteps(bpb)
        let first = Int(floor(Double(state.scrollX) / bpb)) - 1
        let last = Int(ceil(Double(state.scrollX + w / ppb) / bpb)) + 1
        for bar in first...max(first, last) where bar >= 0 {
            if showBeats {
                for b in 1..<Int(bpb.rounded(.up)) {
                    ctx.setFillColor(NSColor(white: 1, alpha: 0.12).cgColor)
                    ctx.fill(CGRect(x: x(Double(bar) * bpb + Double(b)), y: ArrangementState.rulerH - 5, width: 1, height: 5))
                }
            }
            if Double(bar).truncatingRemainder(dividingBy: barStep) == 0 {
                let bx = x(Double(bar) * bpb)
                ctx.setFillColor(NSColor(white: 1, alpha: 0.28).cgColor)
                ctx.fill(CGRect(x: bx, y: ArrangementState.loopH + 4, width: 1, height: ArrangementState.rulerH - ArrangementState.loopH - 4))
                ("\(bar + 1)" as NSString).draw(at: CGPoint(x: bx + 5, y: ArrangementState.loopH + 3), withAttributes: Self.labelAttrs)
            }
        }
        ctx.setFillColor(Theme.ns.line.cgColor)
        ctx.fill(CGRect(x: 0, y: ArrangementState.rulerH - 1, width: w, height: 1))
    }

    // MARK: Tag lane

    private static let tagAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: NSColor(white: 0, alpha: 0.82)]
    private static let tagEdgeGrab: CGFloat = 5

    private func tagChip(_ t: Tag) -> CGRect {
        let top = ArrangementState.rulerH + 2, hh = ArrangementState.tagH - 4
        if t.isArea { return CGRect(x: x(t.start), y: top, width: max(8, x(t.end) - x(t.start)), height: hh) }
        let wText = (t.name as NSString).size(withAttributes: Self.tagAttrs).width
        return CGRect(x: x(t.start), y: top, width: min(wText + 14, 220), height: hh)
    }

    private func drawTagLane(_ ctx: CGContext) {
        let w = bounds.width, top = ArrangementState.rulerH, hh = ArrangementState.tagH
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: top, width: w, height: hh))
        ctx.setFillColor(NSColor(red: 0.105, green: 0.11, blue: 0.125, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: top, width: w, height: hh))
        let tags = project.tags
        for (i, t) in tags.enumerated() {
            let r = tagChip(t)
            if r.maxX < 0 || r.minX > w { continue }
            let col = Palette.nsColor(t.colorIndex)
            let selected = t.id == session.selectedTagID
            // a name never runs under the next tag
            var textW = r.width - 12
            if !t.isArea, i + 1 < tags.count { textW = min(textW, x(tags[i + 1].start) - r.minX - 14) }
            ctx.setFillColor(col.withAlphaComponent(t.isArea ? 0.85 : 0.95).cgColor)
            ctx.fill(r)
            ctx.setFillColor(NSColor(white: 0, alpha: 0.35).cgColor)
            ctx.fill(CGRect(x: r.minX, y: r.minY, width: 3, height: r.height))               // the mark itself: where the tag starts
            if selected { ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(1.5); ctx.stroke(r.insetBy(dx: 0.75, dy: 0.75)) }
            if textW > 8 {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: r.minX + 6, y: r.minY, width: textW, height: r.height))
                (t.name as NSString).draw(at: CGPoint(x: r.minX + 7, y: r.minY + 2), withAttributes: Self.tagAttrs)
                ctx.restoreGState()
            }
        }
        if tags.isEmpty {
            ("Tags — click to mark a spot, drag to mark an area" as NSString).draw(at: CGPoint(x: max(80, x(0) + 80), y: top + 4),
                withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: Theme.ns.faint])
        }
        ctx.restoreGState()
        ctx.setFillColor(Theme.ns.line.cgColor)
        ctx.fill(CGRect(x: 0, y: top + hh - 1, width: w, height: 1))
    }

    /// A thin line through the tracks where each tag starts, and a faint wash over the area an area-tag covers.
    private func drawTagBackdrop(_ ctx: CGContext) {
        let h = bounds.height
        for t in project.tags {
            let x0 = x(t.start), x1 = x(t.end)
            if x1 < 0 || x0 > bounds.width { continue }
            let col = Palette.nsColor(t.colorIndex)
            if t.isArea { ctx.setFillColor(col.withAlphaComponent(0.07).cgColor); ctx.fill(CGRect(x: x0, y: headerH, width: x1 - x0, height: h - headerH)) }
            ctx.setFillColor(col.withAlphaComponent(t.id == session.selectedTagID ? 0.9 : 0.5).cgColor)
            ctx.fill(CGRect(x: x0, y: headerH, width: 1, height: h - headerH))
            if t.isArea { ctx.setFillColor(col.withAlphaComponent(0.3).cgColor); ctx.fill(CGRect(x: x1 - 1, y: headerH, width: 1, height: h - headerH)) }
        }
    }

    private enum TagPart { case body, startEdge, endEdge }
    private func tagHit(_ pt: NSPoint) -> (tag: Tag, part: TagPart)? {
        guard pt.y >= ArrangementState.rulerH, pt.y < ArrangementState.tempoTop else { return nil }
        for t in project.tags.reversed() {
            let r = tagChip(t)
            guard pt.x >= r.minX - 2, pt.x <= r.maxX + 2 else { continue }
            if t.isArea, r.width > 16 {
                if abs(pt.x - r.maxX) <= Self.tagEdgeGrab { return (t, .endEdge) }
                if abs(pt.x - r.minX) <= Self.tagEdgeGrab { return (t, .startEdge) }
            }
            return (t, .body)
        }
        return nil
    }

    // MARK: Tempo lane

    private func tempoRange() -> (Double, Double) {
        if let f = frozenTempoRange { return f }
        let all = [project.tempo] + project.tempoPoints.map { $0.bpm }
        var lo = (all.min() ?? 120) - 30, hi = (all.max() ?? 120) + 30
        if hi - lo < 90 { let mid = (hi + lo) / 2; lo = mid - 45; hi = mid + 45 }
        return (max(10, lo), hi)
    }
    private func tempoY(_ bpm: Double, _ r: (Double, Double)) -> CGFloat {
        let top = ArrangementState.tempoTop + 8, bottom = headerH - 8
        return bottom - CGFloat((bpm - r.0) / (r.1 - r.0)) * (bottom - top)
    }
    private func tempoValue(atY y: CGFloat, _ r: (Double, Double)) -> Double {
        let top = ArrangementState.tempoTop + 8, bottom = headerH - 8
        return r.0 + Double((bottom - y) / (bottom - top)) * (r.1 - r.0)
    }

    private func drawTempoLane(_ ctx: CGContext) {
        let w = bounds.width
        let top = ArrangementState.tempoTop
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: top, width: w, height: ArrangementState.tempoH))
        ctx.setFillColor(NSColor(red: 0.115, green: 0.12, blue: 0.135, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: top, width: w, height: ArrangementState.tempoH))
        drawGrid(ctx, from: top, to: top + ArrangementState.tempoH, bpb: project.beatsPerBar)

        let r = tempoRange()
        let p = project
        let pts = p.tempoPoints.sorted { $0.beat < $1.beat }
        let path = CGMutablePath()
        var curBeat = 0.0, curBPM = p.tempo
        path.move(to: CGPoint(x: x(0) - 2, y: tempoY(curBPM, r)))
        path.addLine(to: CGPoint(x: x(0), y: tempoY(curBPM, r)))
        for pt in pts {
            if pt.ramp {
                path.addLine(to: CGPoint(x: x(pt.beat), y: tempoY(pt.bpm, r)))
            } else {
                path.addLine(to: CGPoint(x: x(pt.beat), y: tempoY(curBPM, r)))
                path.addLine(to: CGPoint(x: x(pt.beat), y: tempoY(pt.bpm, r)))
            }
            curBeat = pt.beat; curBPM = pt.bpm
        }
        _ = curBeat
        path.addLine(to: CGPoint(x: w + 4, y: tempoY(curBPM, r)))
        let fill = CGMutablePath(); fill.addPath(path)
        fill.addLine(to: CGPoint(x: w + 4, y: top + ArrangementState.tempoH)); fill.addLine(to: CGPoint(x: x(0) - 2, y: top + ArrangementState.tempoH)); fill.closeSubpath()
        ctx.addPath(fill); ctx.setFillColor(Theme.accentNS.withAlphaComponent(0.10).cgColor); ctx.fillPath()
        ctx.addPath(path); ctx.setStrokeColor(Theme.accentNS.withAlphaComponent(0.9).cgColor); ctx.setLineWidth(1.5); ctx.setLineJoin(.round); ctx.strokePath()

        let all: [(Double, Double)] = [(0, p.tempo)] + pts.map { ($0.beat, $0.bpm) }
        for (b, bpm) in all {
            let c = CGPoint(x: x(b), y: tempoY(bpm, r))
            ctx.setFillColor(Theme.ns.window.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
            ctx.setStrokeColor(Theme.accentNS.cgColor); ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
            let label = String(format: bpm == bpm.rounded() ? "%.0f" : "%.1f", bpm) as NSString
            label.draw(at: CGPoint(x: c.x + 7, y: min(c.y - 6, top + ArrangementState.tempoH - 14)), withAttributes: Self.labelAttrs)
        }
        if pts.isEmpty {
            ("Tempo — click to add a tempo change" as NSString).draw(at: CGPoint(x: max(80, x(0) + 80), y: top + 4),
                withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: Theme.ns.faint])
        }
        ctx.restoreGState()
        ctx.setFillColor(Theme.ns.line.cgColor)
        ctx.fill(CGRect(x: 0, y: headerH - 1, width: w, height: 1))
    }

    private func tempoHit(_ pt: NSPoint) -> UUID?? {
        let r = tempoRange()
        if hypot(pt.x - x(0), pt.y - tempoY(project.tempo, r)) < tempoGrab { return .some(nil) }   // base tempo
        for t in project.tempoPoints where hypot(pt.x - x(t.beat), pt.y - tempoY(t.bpm, r)) < tempoGrab { return .some(t.id) }
        return nil
    }

    // MARK: Hit testing

    private func audioWidthBeats(_ c: AudioClip) -> Double {
        let p = project
        return p.beat(atSeconds: p.seconds(atBeat: c.start) + c.length) - c.start
    }

    private func drawAudioClip(_ ctx: CGContext, _ c: AudioClip, track t: Track, top: CGFloat) {
        let r = CGRect(x: x(c.start), y: top + 5, width: max(4, CGFloat(audioWidthBeats(c)) * ppb), height: rowH - 10)
        if r.maxX < 0 || r.minX > bounds.width { return }
        let col = Palette.nsColor(t.colorIndex)
        let selected = c.id == session.selectedAudioClipID
        let muted = t.mute
        let path = CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 0, cornerHeight: 0, transform: nil)
        ctx.saveGState(); ctx.addPath(path); ctx.clip()
        ctx.setFillColor(col.withAlphaComponent(muted ? 0.10 : (selected ? 0.30 : 0.18)).cgColor); ctx.fill(r)
        ctx.setFillColor(col.withAlphaComponent(muted ? 0.25 : 0.85).cgColor); ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 16))
        #if os(macOS)
        if let vf = c.video {                           // video clip: a strip of its frames under the title
            VideoThumbs.shared.onReady = { [weak self] in self?.needsDisplay = true }
            let area = CGRect(x: r.minX, y: r.minY + 16, width: r.width, height: r.height - 16)
            if let frames = VideoThumbs.shared.frames(vf), !frames.isEmpty, area.height > 6 {
                let tileW = max(8, area.height * 16 / 9)
                var tx = area.minX
                let startSec = project.seconds(atBeat: c.start)
                while tx < min(area.maxX, bounds.width) {
                    let mid = min(area.maxX, tx + tileW / 2)
                    let sec = project.seconds(atBeat: beat(mid)) - startSec + c.offset
                    let i = min(frames.count - 1, max(0, Int(sec / max(0.001, c.duration) * Double(frames.count))))
                    if let img = frames[i], tx + tileW > 0 {
                        ctx.saveGState()
                        ctx.clip(to: CGRect(x: tx, y: area.minY, width: min(tileW, area.maxX - tx), height: area.height))
                        ctx.translateBy(x: 0, y: area.minY + area.maxY); ctx.scaleBy(x: 1, y: -1)         // this view is flipped, images are not
                        ctx.setAlpha(muted ? 0.35 : 0.9)
                        ctx.draw(img, in: CGRect(x: tx, y: area.minY, width: tileW, height: area.height))
                        ctx.restoreGState()
                    }
                    tx += tileW
                }
            }
        }
        #endif
        // waveform
        let mid = r.minY + 16 + (r.height - 16) / 2, amp = (r.height - 20) / 2
        ctx.setFillColor(col.withAlphaComponent(muted ? 0.3 : (c.hasVideo ? 0.7 : 0.95)).cgColor)
        let p = project
        let startSec = p.seconds(atBeat: c.start)
        c.peaks.withUnsafeBytes { raw in
            let b = raw.bindMemory(to: UInt8.self)
            var px = max(r.minX, 0)
            while px < min(r.maxX, bounds.width) {
                let sec = p.seconds(atBeat: beat(px)) - startSec + c.offset
                let i = Int(sec * 100)
                if i >= 0 && i < b.count { let a = max(0.5, CGFloat(b[i]) / 255 * amp); ctx.fill(CGRect(x: px, y: mid - a, width: 1, height: a * 2)) }
                px += 1
            }
        }
        // transcribed notes on top
        if let tune = c.tune, tune.analyzed, !tune.notes.isEmpty {
            let lo = tune.notes.map { $0.pitch }.min()!, hi = tune.notes.map { $0.pitch }.max()!
            let span = max(7, hi - lo + 1)
            let area = CGRect(x: r.minX, y: r.minY + 18, width: r.width, height: r.height - 22)
            ctx.setFillColor(Theme.accentNS.withAlphaComponent(tune.enabled ? 1 : 0.55).cgColor)
            for n in tune.notes {
                let bx0 = x(p.beat(atSeconds: startSec + n.start - c.offset)), bx1 = x(p.beat(atSeconds: startSec + n.end - c.offset))
                let ny = area.minY + CGFloat(hi - n.pitch) / CGFloat(span) * (area.height - 3)
                ctx.fill(CGRect(x: bx0, y: ny, width: max(1.5, bx1 - bx0 - 0.5), height: 3))
            }
        }
        if r.width > 24 {                                   // the ends can be dragged to trim the clip
            ctx.setFillColor(NSColor.white.withAlphaComponent(selected ? 0.9 : 0.5).cgColor)
            ctx.fill(CGRect(x: r.minX, y: r.minY + 18, width: 3, height: max(4, r.height - 22)))
            ctx.fill(CGRect(x: r.maxX - 3, y: r.minY + 18, width: 3, height: max(4, r.height - 22)))
        }
        if r.width > 24 {
            var a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .semibold)]
            a[.foregroundColor] = NSColor(white: 0, alpha: muted ? 0.5 : 0.78)
            let label = (c.tune?.enabled == true ? "♪ " : "") + (c.hasVideo ? "▶ " : "") + c.name
            (label as NSString).draw(at: CGPoint(x: r.minX + 6, y: r.minY + 2), withAttributes: a)
        }
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor((selected ? Theme.accentNS : col.withAlphaComponent(muted ? 0.3 : 0.7)).cgColor)
        ctx.setLineWidth(selected ? 1.5 : 1); ctx.strokePath()
    }

    private func audioClipHit(_ pt: NSPoint) -> (ti: Int, clip: AudioClip)? {
        let ti = row(at: pt.y)
        guard ti >= 0, ti < project.tracks.count else { return nil }
        for c in project.tracks[ti].audioClips.reversed() {
            let r = CGRect(x: x(c.start), y: rowTop(ti) + 5, width: max(4, CGFloat(audioWidthBeats(c)) * ppb), height: rowH - 10)
            if r.contains(pt) { return (ti, c) }
        }
        return nil
    }

    /// An end of an audio or video clip, for trimming it by dragging: `startEdge` is the left end.
    private func audioEdgeHit(_ pt: NSPoint) -> (ti: Int, clip: AudioClip, startEdge: Bool)? {
        guard let h = audioClipHit(pt) else { return nil }
        let r = CGRect(x: x(h.clip.start), y: rowTop(h.ti) + 5, width: max(4, CGFloat(audioWidthBeats(h.clip)) * ppb), height: rowH - 10)
        let g = min(edgeGrab(r.width), r.width / 3)
        if pt.x > r.maxX - g { return (h.ti, h.clip, false) }
        if pt.x < r.minX + g { return (h.ti, h.clip, true) }
        return nil
    }

    private func clipHit(_ pt: NSPoint) -> (ti: Int, clip: Clip, edge: Bool)? {
        let ti = row(at: pt.y)
        guard ti >= 0, ti < project.tracks.count else { return nil }
        for c in project.tracks[ti].clips.reversed() {
            let r = CGRect(x: x(c.start), y: rowTop(ti) + 5, width: max(4, CGFloat(c.length) * ppb), height: rowH - 10)
            if r.contains(pt) { return (ti, c, pt.x > r.maxX - edgeGrab(r.width)) }
        }
        return nil
    }

    /// How close to a clip's right edge counts as grabbing the edge: a few points for a mouse, a fingertip's worth on iOS.
    private func edgeGrab(_ width: CGFloat) -> CGFloat {
        #if os(iOS)
        return min(28, max(10, width * 0.3))
        #else
        return 8
        #endif
    }
    private var tempoGrab: CGFloat { touchScale(9, 20) }
    private var loopGrab: CGFloat { touchScale(7, 18) }
    private func touchScale(_ mouse: CGFloat, _ touch: CGFloat) -> CGFloat {
        #if os(iOS)
        return touch
        #else
        return mouse
        #endif
    }

    private func loopEdgeHit(_ px: CGFloat) -> Bool? {   // true = start edge, false = end edge
        let p = project
        guard p.loopEnd > p.loopStart else { return nil }
        if abs(px - x(p.loopStart)) < loopGrab { return true }
        if abs(px - x(p.loopEnd)) < loopGrab { return false }
        return nil
    }

    // MARK: Mouse

    #if os(macOS)
    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if pt.y < ArrangementState.loopH, loopEdgeHit(pt.x) != nil { NSCursor.resizeLeftRight.set(); return }
        if pt.y >= ArrangementState.rulerH, pt.y < ArrangementState.tempoTop {
            if let h = tagHit(pt) { (h.part == .body ? NSCursor.pointingHand : NSCursor.resizeLeftRight).set() } else { NSCursor.crosshair.set() }
            return
        }
        if state.showTempo, pt.y >= ArrangementState.tempoTop, pt.y < headerH { (tempoHit(pt) != nil ? NSCursor.pointingHand : NSCursor.crosshair).set(); return }
        if pt.y >= headerH, let h = clipHit(pt), h.edge { NSCursor.resizeLeftRight.set(); return }
        if pt.y >= headerH, audioEdgeHit(pt) != nil { NSCursor.resizeLeftRight.set(); return }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); pointerDown(PointerEvent(event, in: self)) }
    override func mouseDragged(with event: NSEvent) { pointerDragged(PointerEvent(event, in: self)) }
    override func mouseUp(with event: NSEvent) { pointerUp(PointerEvent(event, in: self)) }

    override func rightMouseDown(with event: NSEvent) {
        let actions = contextActions(at: convert(event.locationInWindow, from: nil))
        guard !actions.isEmpty else { return }
        let menu = NSMenu()
        for a in actions { menu.addItem(ClosureMenuItem(title: a.title, action: a.run)) }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    #endif

    private func setSelection(track ti: Int, clip: Clip?) {
        session.selectedTrackID = project.tracks[ti].id
        if session.selectedClipID != clip?.id { session.selectedNoteIDs = [] }
        session.selectedClipID = clip?.id
    }

    private func beginChange() { if !pushedUndo { session.pushUndo(); pushedUndo = true } }

    func pointerDown(_ event: PointerEvent) {
        let pt = event.location
        mouseDownPoint = pt
        pushedUndo = false
        let p = project

        if event.modifierFlags.contains(.control) { return }       // (a control-click is the Mac's way to ask for the context menu)

        if pt.y < ArrangementState.loopH {
            if let isStart = loopEdgeHit(pt.x) { drag = .loopEdge(start: isStart) }
            else if p.loopEnd > p.loopStart, pt.x > x(p.loopStart), pt.x < x(p.loopEnd) {
                drag = .loopMove(grab: beat(pt.x) - p.loopStart, len: p.loopEnd - p.loopStart)
            } else { drag = .loopNew(anchor: snap(beat(pt.x), 1)) }
            return
        }
        if pt.y < ArrangementState.rulerH {
            drag = .seek
            session.seek(to: event.modifierFlags.contains(.option) ? max(0, beat(pt.x)) : max(0, snap(beat(pt.x), 0.25)))
            return
        }
        if pt.y < ArrangementState.tempoTop {
            session.selectedAudioClipID = nil
            if let hit = tagHit(pt) {
                session.selectedTagID = hit.tag.id
                if event.clickCount == 2 { session.renamingTagID = hit.tag.id; drag = .none; return }
                switch hit.part {
                case .startEdge: drag = .tagEdge(id: hit.tag.id, start: true)
                case .endEdge: drag = .tagEdge(id: hit.tag.id, start: false)
                case .body:
                    session.seek(to: hit.tag.start)                    // clicking a tag takes the playhead there
                    drag = .tagMove(id: hit.tag.id, grab: beat(pt.x) - hit.tag.start)
                }
            } else {
                let b = max(0, event.modifierFlags.contains(.option) ? beat(pt.x) : snap(beat(pt.x), 0.25))
                let id = session.addTag(start: b, ask: false)           // a click marks a spot; dragging on makes it an area
                pushedUndo = true
                drag = .tagNew(id: id, anchor: b)
            }
            return
        }
        session.selectedTagID = nil
        if state.showTempo, pt.y < headerH {
            frozenTempoRange = tempoRange()
            if let hit = tempoHit(pt) {
                if event.clickCount == 2, let id = hit, let i = p.tempoPoints.firstIndex(where: { $0.id == id }) {
                    session.edit { $0.tempoPoints[i].ramp.toggle() }
                    frozenTempoRange = nil
                    drag = .none; return
                }
                drag = .tempoPoint(id: hit, grabDX: 0)
            } else {
                // add a point
                let b = max(1, snap(beat(pt.x), 1))
                let bpm = min(300, max(20, tempoValue(atY: pt.y, frozenTempoRange!).rounded()))
                let tp = TempoPoint(beat: b, bpm: bpm)
                session.edit { $0.tempoPoints.append(tp); $0.tempoPoints.sort { $0.beat < $1.beat } }
                pushedUndo = true
                drag = .tempoPoint(id: tp.id, grabDX: 0)
            }
            return
        }

        // Track rows
        let ti = row(at: pt.y)
        guard ti >= 0, ti < p.tracks.count else { session.selectedClipID = nil; drag = .none; return }
        if let ah = audioClipHit(pt) {
            session.selectedTrackID = p.tracks[ah.ti].id
            session.selectedClipID = nil; session.selectedNoteIDs = []
            if session.selectedAudioClipID != ah.clip.id { session.selectedTuneNoteIDs = [] }
            session.selectedAudioClipID = ah.clip.id
            if event.clickCount == 2 { session.showEditor = true; session.bottomPanel = .tune; drag = .none; return }
            if let e = audioEdgeHit(pt) {                              // an end of the clip: drag to trim it
                drag = .audioTrim(id: ah.clip.id, startEdge: e.startEdge, origStart: ah.clip.start, origOffset: ah.clip.offset, origLength: ah.clip.length)
                return
            }
            drag = .audioMove(id: ah.clip.id, grabBeat: beat(pt.x), origStart: ah.clip.start)
            return
        }
        if let hit = clipHit(pt) {
            session.selectedAudioClipID = nil
            setSelection(track: ti, clip: hit.clip)
            if event.clickCount == 2 {
                session.showEditor = true; session.bottomPanel = .editor
                drag = .none; return
            }
            if hit.edge {
                drag = .clipResize(id: hit.clip.id, origLen: hit.clip.length)
            } else {
                if event.modifierFlags.contains(.option) {
                    session.duplicateClipInPlace(trackID: p.tracks[ti].id, clipID: hit.clip.id)
                    pushedUndo = true
                }
                drag = .clipMove(id: session.selectedClipID ?? hit.clip.id, grabBeat: beat(pt.x), origStart: hit.clip.start, startRow: ti)
            }
        } else {
            setSelection(track: ti, clip: nil)
            session.selectedAudioClipID = nil
            if event.clickCount == 2 && p.tracks[ti].kind == .audio { session.importAudio(); drag = .none; return }
            if event.clickCount == 2 {
                let bpb = p.beatsPerBar
                let start = max(0, (beat(pt.x) / bpb).rounded(.down) * bpb)
                session.addClip(trackID: p.tracks[ti].id, start: start)
                session.showEditor = true; session.bottomPanel = .editor
            }
            drag = .none
        }
    }

    func pointerDragged(_ event: PointerEvent) {
        let pt = event.location
        let noSnap = event.modifierFlags.contains(.shift)
        switch drag {
        case .none, .marquee, .pan: break
        case .seek:
            session.seek(to: max(0, event.modifierFlags.contains(.option) ? beat(pt.x) : snap(beat(pt.x), 0.25)))
        case .loopNew(let anchor):
            let b = max(0, snap(beat(pt.x), 1))
            session.modify { $0.loopStart = min(anchor, b); $0.loopEnd = max(anchor, b) }
        case .loopEdge(let isStart):
            let b = max(0, snap(beat(pt.x), 1))
            session.modify { p in
                if isStart { p.loopStart = min(b, p.loopEnd - 1) } else { p.loopEnd = max(b, p.loopStart + 1) }
            }
        case .loopMove(let grab, let len):
            let s = max(0, snap(beat(pt.x) - grab, 1))
            session.modify { $0.loopStart = s; $0.loopEnd = s + len }
        case .tempoPoint(let id, _):
            let r = frozenTempoRange ?? tempoRange()
            var bpm = tempoValue(atY: pt.y, r)
            bpm = noSnap ? (bpm * 10).rounded() / 10 : bpm.rounded()
            bpm = min(300, max(20, bpm))
            if abs(pt.x - mouseDownPoint.x) > 2 || abs(pt.y - mouseDownPoint.y) > 2 { beginChange() }
            if let id {
                let b = max(1, noSnap ? beat(pt.x) : snap(beat(pt.x), 1))
                session.modify { p in
                    if let i = p.tempoPoints.firstIndex(where: { $0.id == id }) { p.tempoPoints[i].bpm = bpm; p.tempoPoints[i].beat = b }
                }
            } else {
                session.modify { $0.tempo = bpm }
            }
        case .tagNew(let id, let anchor):
            let b = max(0, noSnap ? beat(pt.x) : snap(beat(pt.x), 0.25))
            let len = abs(b - anchor)
            session.modify { p in
                if let i = p.tags.firstIndex(where: { $0.id == id }) { p.tags[i].start = min(anchor, b); p.tags[i].length = len < 0.25 ? 0 : len }
            }
        case .tagMove(let id, let grab):
            if abs(pt.x - mouseDownPoint.x) > 3 { beginChange() } else { return }
            let s = max(0, noSnap ? beat(pt.x) - grab : snap(beat(pt.x) - grab, 0.25))
            session.modify { p in if let i = p.tags.firstIndex(where: { $0.id == id }) { p.tags[i].start = s } }
        case .tagEdge(let id, let isStart):
            beginChange()
            let b = max(0, noSnap ? beat(pt.x) : snap(beat(pt.x), 0.25))
            session.modify { p in
                guard let i = p.tags.firstIndex(where: { $0.id == id }) else { return }
                let end = p.tags[i].end, start = p.tags[i].start
                if isStart { let s = min(b, end - 0.25); p.tags[i].start = s; p.tags[i].length = end - s }
                else { p.tags[i].length = max(0.25, b - start) }
            }
        case .clipMove(let id, let grabBeat, let origStart, let startRow):
            let dx = beat(pt.x) - grabBeat
            if abs(pt.x - mouseDownPoint.x) > 3 || abs(pt.y - mouseDownPoint.y) > 3 { beginChange() } else { return }
            let newStart = max(0, noSnap ? origStart + dx : snap(origStart + dx, 1))
            let targetRow = min(max(0, row(at: pt.y)), project.tracks.count - 1)
            _ = startRow
            session.moveClip(id: id, toTrackIndex: targetRow, start: newStart)
        case .audioMove(let id, let grabBeat, let origStart):
            if abs(pt.x - mouseDownPoint.x) > 3 || abs(pt.y - mouseDownPoint.y) > 3 { beginChange() } else { return }
            let dx = beat(pt.x) - grabBeat
            let newStart = max(0, noSnap ? origStart + dx : snap(origStart + dx, 0.25))
            var targetRow = min(max(0, row(at: pt.y)), project.tracks.count - 1)
            if project.tracks[targetRow].kind != .audio, let cur = session.findAudioClip(id) { targetRow = cur.track }
            session.moveAudioClip(id, toTrackIndex: targetRow, start: newStart)
        case .audioTrim(let id, let startEdge, let origStart, let origOffset, let origLength):
            if abs(pt.x - mouseDownPoint.x) > 3 || abs(pt.y - mouseDownPoint.y) > 3 { beginChange() } else { return }
            guard let loc = session.findAudioClip(id) else { return }
            let c = project.tracks[loc.track].audioClips[loc.clip]
            let p = project
            let b = max(0, noSnap ? beat(pt.x) : snap(beat(pt.x), 0.25))
            let startSec = p.seconds(atBeat: origStart)
            if startEdge {
                // the start moves, the end stays where it is: more or less of the beginning of the file is skipped
                let lowest = max(0, origOffset - startSec)                              // can't be pulled out past the file's start or the project's start
                let newOffset = min(origOffset + origLength - 0.05, max(lowest, origOffset + (p.seconds(atBeat: b) - startSec)))
                let delta = newOffset - origOffset
                session.trimAudioClip(id, start: p.beat(atSeconds: startSec + delta), offset: newOffset, length: origLength - delta)
            } else {
                let len = min(c.duration - origOffset, max(0.05, p.seconds(atBeat: b) - startSec))
                session.trimAudioClip(id, start: origStart, offset: origOffset, length: len)
            }
        case .clipResize(let id, let origLen):
            beginChange()
            guard let loc = session.findClip(id) else { return }
            let c = project.tracks[loc.track].clips[loc.clip]
            var len = origLen + (beat(pt.x) - (c.start + origLen))
            len = max(0.25, noSnap ? len : snap(len, 1))
            session.modify { $0.tracks[loc.track].clips[loc.clip].length = max(0.25, len) }
        }
    }

    func pointerUp(_ event: PointerEvent) {
        switch drag {
        case .loopNew, .loopEdge, .loopMove:
            if project.loopEnd - project.loopStart >= 1, !project.loopEnabled { session.modify { $0.loopEnabled = true } }
        case .tagNew(let id, _):
            session.resortTags()
            session.askAboutNewTag(id)                                // a new tag asks whether to keep it, and its name
        case .tagMove, .tagEdge:
            session.resortTags()
        case .tempoPoint:
            session.modify { $0.tempoPoints.sort { $0.beat < $1.beat } }
            frozenTempoRange = nil
        default: break
        }
        drag = .none
        needsDisplay = true
    }

    /// What a right-click (Mac) or the clip action bar (iOS) can do at a point.
    func contextActions(at pt: CGPoint) -> [ContextAction] {
        var actions: [ContextAction] = []
        func item(_ title: String, _ action: @escaping () -> Void) { actions.append(ContextAction(title: title, destructive: title.hasPrefix("Delete") || title.hasPrefix("Clear"), run: action)) }
        if pt.y < ArrangementState.loopH {
            // the loop strip: how many times the loop plays before the song moves on
            guard project.loopEnd > project.loopStart, pt.x >= x(project.loopStart) - loopGrab, pt.x <= x(project.loopEnd) + loopGrab else { return [] }
            let n = project.loopCount
            item((n == 0 ? "✓ " : "") + "Loop for Ever") { self.session.setLoopCount(0) }
            for k in [2, 4, 8] { item((n == k ? "✓ " : "") + "Loop \(k) Times, Then Play On") { self.session.setLoopCount(k) } }
            #if os(macOS)
            item(n > 0 && ![2, 4, 8].contains(n) ? "✓ Loop \(n) Times…" : "Loop a Set Number of Times…") { self.session.askLoopCount() }
            #endif
        } else if pt.y >= ArrangementState.rulerH, pt.y < ArrangementState.tempoTop {
            if let hit = tagHit(pt) {
                let id = hit.tag.id
                session.selectedTagID = id
                item("Rename Tag…") { self.session.renamingTagID = id }
                item("Next Colour") { self.session.cycleTagColor(id) }
                if hit.tag.isArea { item("Loop This Area") { self.session.loopTag(id) } }
                item("Delete Tag") { self.session.deleteTag(id) }
            } else {
                let b = max(0, snap(beat(pt.x), 0.25))
                item("Add Tag Here") { self.session.addTag(start: b) }
                if project.loopEnd > project.loopStart { item("Tag the Loop Area") { self.session.tagLoopArea() } }
            }
            if !project.tags.isEmpty { item("Clear All Tags") { self.session.clearTags() } }
        } else if state.showTempo, pt.y >= ArrangementState.tempoTop, pt.y < headerH {
            frozenTempoRange = tempoRange()
            defer { frozenTempoRange = nil }
            if let hit = tempoHit(pt), let id = hit, let tp = project.tempoPoints.first(where: { $0.id == id }) {
                item(tp.ramp ? "Make Tempo Change Instant" : "Glide From Previous Tempo") {
                    self.session.edit { p in if let i = p.tempoPoints.firstIndex(where: { $0.id == id }) { p.tempoPoints[i].ramp.toggle() } }
                }
                item("Delete Tempo Change") { self.session.edit { $0.tempoPoints.removeAll { $0.id == id } } }
            }
            if !project.tempoPoints.isEmpty { item("Clear All Tempo Changes") { self.session.edit { $0.tempoPoints.removeAll() } } }
            if actions.isEmpty { return [] }
        } else if pt.y >= headerH {
            let ti = row(at: pt.y)
            guard ti >= 0, ti < project.tracks.count else { return [] }
            let tid = project.tracks[ti].id
            if let ah = audioClipHit(pt) {
                session.selectedTrackID = tid; session.selectedClipID = nil; session.selectedAudioClipID = ah.clip.id
                item("Open in Vocal Tune") { self.session.showEditor = true; self.session.bottomPanel = .tune }
                item("Split Into Sections at Playhead") { self.session.splitAudioClip(ah.clip.id, atBeat: self.session.transport.beat) }
                item((ah.clip.tune?.enabled == true) ? "Turn Tuning Off" : "Turn Tuning On") { self.session.setTuneEnabled(ah.clip.id, !(ah.clip.tune?.enabled ?? false)) }
                item("Analyze Again") { self.session.analyzeClip(ah.clip.id) }
                item("Delete") { self.session.deleteAudioClip(ah.clip.id) }
            } else if let hit = clipHit(pt) {
                setSelection(track: ti, clip: hit.clip)
                item("Edit Notes") { self.session.showEditor = true; self.session.bottomPanel = .editor }
                item("Duplicate") { self.session.duplicateClip(trackID: tid, clipID: hit.clip.id) }
                item("Split at Playhead") { self.session.splitClip(trackID: tid, clipID: hit.clip.id, at: self.session.transport.beat) }
                item("Delete") { self.session.deleteClip(trackID: tid, clipID: hit.clip.id) }
            } else {
                let b = max(0, (beat(pt.x) / project.beatsPerBar).rounded(.down) * project.beatsPerBar)
                setSelection(track: ti, clip: nil)
                item("New Pattern Here") { self.session.addClip(trackID: tid, start: b); self.session.showEditor = true; self.session.bottomPanel = .editor }
            }
        } else { return [] }
        return actions
    }

    #if os(macOS)
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117:   // delete
            if let tid = session.selectedTagID, session.selectedClipID == nil, session.selectedAudioClipID == nil { session.deleteTag(tid); return }
            if let aid = session.selectedAudioClipID, session.selectedClipID == nil { session.deleteAudioClip(aid); return }
            if let tid = session.selectedTrackID, let cid = session.selectedClipID { session.deleteClip(trackID: tid, clipID: cid) }
        default:
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "d",
               let tid = session.selectedTrackID, let cid = session.selectedClipID { session.duplicateClip(trackID: tid, clipID: cid) }
            else { super.keyDown(with: event) }
        }
    }
    #endif

    // MARK: Scroll & zoom

    private func maxScrollY() -> CGFloat {
        max(0, CGFloat(project.tracks.count + 1) * rowH - (bounds.height - headerH))
    }

    /// Two-finger drag (iOS) or the trackpad: moves the view by a number of points.
    func scrollBy(dx: CGFloat, dy: CGFloat, horizontalOnly: Bool = false, bothAxes: Bool = false) {
        if bothAxes {
            state.scrollX = max(0, state.scrollX - dx / ppb)
            state.scrollY = min(maxScrollY(), max(0, state.scrollY - dy))
        } else if horizontalOnly || abs(dx) > abs(dy) {
            state.scrollX = max(0, state.scrollX - (abs(dx) > abs(dy) || horizontalOnly ? dx : dy) / ppb)
        } else {
            state.scrollY = min(maxScrollY(), max(0, state.scrollY - dy))
        }
    }

    #if os(macOS)
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            resizeTracks(by: 1 + event.scrollingDeltaY * 0.01, anchorY: convert(event.locationInWindow, from: nil).y)
            return
        }
        if event.modifierFlags.contains(.option) {
            zoom(by: 1 + event.scrollingDeltaY * 0.01, anchorX: convert(event.locationInWindow, from: nil).x)
            return
        }
        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 8
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8
        if event.modifierFlags.contains(.shift) || abs(dx) > abs(dy) {
            state.scrollX = max(0, state.scrollX - (abs(dx) > abs(dy) ? dx : dy) / ppb)
        } else {
            state.scrollY = min(maxScrollY(), max(0, state.scrollY - dy))
        }
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, anchorX: convert(event.locationInWindow, from: nil).x)
    }
    #endif

    /// Makes every track taller or shorter, keeping the track under the pointer where it is.
    func resizeTracks(by factor: CGFloat, anchorY: CGFloat) {
        let old = state.rowH
        let new = min(ArrangementState.maxRowH, max(ArrangementState.minRowH, old * factor))
        guard abs(new - old) > 0.01 else { return }
        let rowsAboveAnchor = max(0, anchorY - headerH + state.scrollY) / old
        state.rowH = new
        state.scrollY = min(maxScrollY(), max(0, rowsAboveAnchor * new - max(0, anchorY - headerH)))
    }

    func zoom(by f: CGFloat, anchorX: CGFloat) {
        let anchorBeat = beat(anchorX)
        state.ppb = min(240, max(4, state.ppb * f))
        state.scrollX = max(0, CGFloat(anchorBeat) - anchorX / state.ppb)
    }
}

#if os(macOS)
/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, action: @escaping () -> Void) {
        handler = action
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}
#endif
