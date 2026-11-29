import SwiftUI
import LyricsKit

/// Apple-Music-style lyric list (P3a/P3b): left-aligned bold lines, the
/// active line anchored at `style.activeAnchor` of the viewport, spring
/// cascade (per-row delay), distance dim + blur, manual wheel scroll
/// pausing follow for `manualPauseSec` then springing back.
///
/// Rows = lines interleaved with interlude-dots slots for silences
/// ≥ InterludeTiming.minGapMs; during a gap the dots row is anchored.
/// Background-vocal lines (whole text in parens) render smaller/dimmer.
///
/// Only the active row (and the next row during its ~300 ms lead-in)
/// re-renders per frame — the TimelineView wraps just that row's Text.
public struct LyricsScrollView: View {
    public var lines: [LyricLine]
    /// Position probe (ms) — read once per frame for the live row.
    public var positionMs: () -> Double
    public var style: KaraokeStyle
    public var stats: FrameStats?
    /// Optional live check (window occlusion) — polled by driveLoop
    /// into `driver.live`; false ⇒ static render, no TimelineViews.
    /// A closed WindowGroup scene keeps its view graph alive and
    /// animating, so surfaces must suspend per-frame work explicitly.
    public var liveCheck: (() -> Bool)?
    /// Rendered-size multiplier — lyric font =
    /// `style.fontSize × fontScale` (main window auto-sizes by column
    /// width); translation and bg-vocal scales apply on top.
    public var fontScale: Double = 1
    /// false ⇒ translation rows are not rendered (P3c-1 toggle).
    public var showTranslation = true
    /// Called with a line when its row is clicked — click-to-seek.
    public var onSeekLine: ((LyricLine) -> Void)?

    @State private var driver = ScrollDriver()
    @State private var wheelMonitor: Any?

    public init(lines: [LyricLine], positionMs: @escaping () -> Double,
                style: KaraokeStyle, stats: FrameStats? = nil,
                liveCheck: (() -> Bool)? = nil,
                fontScale: Double = 1, showTranslation: Bool = true,
                onSeekLine: ((LyricLine) -> Void)? = nil) {
        self.lines = lines
        self.positionMs = positionMs
        self.style = style
        self.stats = stats
        self.liveCheck = liveCheck
        self.fontScale = fontScale
        self.showTranslation = showTranslation
        self.onSeekLine = onSeekLine
    }

    private var rows: [ScrollRow] { ScrollDriver.rows(from: lines) }

    /// Triggers height re-measure when anything that affects row
    /// heights changes (font scale, translation visibility, column
    /// width for wrapping).
    private func layoutKey(width: CGFloat) -> String {
        "\(fontScale)-\(showTranslation)-\(Int(width))"
    }

    /// Rough single-row height used until the first measurement after
    /// a layout change — lyric line + translation if shown.
    private var estimatedRowHeight: CGFloat {
        var h = style.fontSize * fontScale * 1.4
        if showTranslation {
            h += style.fontSize * fontScale * style.translationScale
                * 1.4 + 4
        }
        return h
    }

    public var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: style.lineSpacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    if row.isGap {
                        gapRow(r, row, viewportH: geo.size.height)
                    } else {
                        lineRow(r, lineIndex: row.lineIndex!,
                                lines[row.lineIndex!],
                                viewportH: geo.size.height)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 56)
            .padding(.vertical, geo.size.height / 2)
            // driveLoop captures `lines`/row model — restart the task
            // when the doc changes or it drives stale indices.
            .task(id: lines.map(\.startMs)) { await driveLoop() }
            .onAppear { startWheelMonitor(viewportH: geo.size.height) }
            .onDisappear { stopWheelMonitor() }
            .onChange(of: lines.map(\.startMs)) { _, _ in driver.reset() }
            // Font scale / translation / column width change ⇒ every
            // row's measured height is stale. Re-measure once and
            // disable the cascade so the re-anchor shifts all rows
            // together (staggered corrections overlap rows).
            .onChange(of: layoutKey(width: geo.size.width)) { _, _ in
                driver.heights.fallback = estimatedRowHeight
                driver.noteLayoutChange()
            }
        }
        .clipped()
        // Fade applies to the VIEWPORT, in fixed points. It used to sit on
        // the VStack, which is far taller than the viewport (all rows +
        // half-viewport padding each side): the fraction computed from the
        // viewport height stretched over that whole height and left long
        // docs' visible rows inside the semi-transparent band (active line
        // measured at ~0.25 effective alpha in the main window).
        .mask(fadeMask)
        // AM plus-lighter text: dim glyphs pick up the ambient hue
        // instead of reading gray. Applied AFTER the mask so the blend
        // composites the masked result against the window backdrop —
        // a blend inside the mask's transparency layer would resolve
        // against transparent black and do nothing (P3c-2).
        .blendMode(ExpFlags.noPlusLighter ? .normal : .plusLighter)
    }

    /// AM-style soft fade at the list's top/bottom edges (~40 pt) so
    /// lines leaving the lyric area fade out instead of being hard-cut
    /// at the header/footer boundary.
    private var fadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 40)
            Color.black
            LinearGradient(colors: [.black, .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 40)
        }
    }

    // MARK: - Interlude dots

    /// Three dots fill one after another across the gap (AM style),
    /// breathing gently, fading out in the last ~300 ms. The row is a
    /// TimelineView ONLY while its gap is anchored — otherwise it is a
    /// cheap static spacer (alpha 0) preserving the vertical rhythm.
    @ViewBuilder
    private func gapRow(_ r: Int, _ row: ScrollRow,
                        viewportH: CGFloat) -> some View {
        Group {
            if driver.live, driver.positionAdvancing,
               driver.anchorRow == r {
                liveTimeline {
                    dots(InterludeTiming.state(
                        posMs: positionMs(),
                        gapStartMs: row.startMs,
                        gapEndMs: row.endMs))
                }
            } else {
                dots(nil)
            }
        }
        .frame(height: 28)
        .onGeometryChange(for: CGFloat.self) { $0.size.height }
            action: { h in
                driver.heights.update(r, h)
                driver.noteRemeasure()
            }
        .offset(y: driver.displayedShift(
            viewportH: viewportH, style: style))
        .animation(shiftAnimation(for: r), value: driver.displayedShift(
            viewportH: viewportH, style: style))
    }

    private func dots(_ s: InterludeTiming.State?) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { d in
                let fill: Double = s.map {
                    d < $0.lit ? 1 : (d == $0.lit ? $0.partial : 0)
                } ?? 0
                Circle()
                    .fill(.white.opacity(0.15 + 0.85 * fill))
                    .frame(width: 7, height: 7)
            }
        }
        .scaleEffect(s?.breath ?? 1)
        .opacity(s?.alpha ?? 0)
    }

    // MARK: - Lyric rows

    @ViewBuilder
    private func lineRow(_ r: Int, lineIndex i: Int, _ line: LyricLine,
                         viewportH: CGFloat) -> some View {
        if line.text.isEmpty {
            Color.clear.frame(height: 18)   // instrumental gap spacer
                .onGeometryChange(for: CGFloat.self) { $0.size.height }
                    action: { h in
                        driver.heights.update(r, h)
                        driver.noteRemeasure()
                    }
                .offset(y: driver.displayedShift(
                    viewportH: viewportH, style: style))
        } else {
            let secondary = line.agent == .secondary
            SeekableRow(alignment: secondary ? .trailing : .leading) {
                VStack(alignment: secondary ? .trailing : .leading,
                       spacing: 4) {
                    lyricText(r, lineIndex: i, line)
                    if showTranslation,
                       let tr = line.translation, !tr.isEmpty {
                        Text(tr)
                            .font(.system(size: style.fontSize * fontScale
                                          * style.translationScale))
                            .multilineTextAlignment(
                                secondary ? .trailing : .leading)
                            .foregroundStyle(.white.opacity(
                                r == driver.anchorRow
                                    ? style.translationOpacity
                                    : style.translationOpacity * 0.6))
                    }
                }
            } onTap: { onSeekLine?(line) }
            .blur(radius: blur(for: r))
            .opacity(opacity(for: r, line: line))
            // Inactive rows shrink to `inactiveScale` (leading anchor,
            // trailing for duet secondary) — layout-neutral, glides
            // with the style spring on activation change.
            .scaleEffect(r == driver.anchorRow ? 1 : style.inactiveScale,
                         anchor: secondary ? .trailing : .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height }
                action: { h in
                driver.heights.update(r, h)
                driver.noteRemeasure()
            }
            .offset(y: driver.displayedShift(
                viewportH: viewportH, style: style))
            .animation(shiftAnimation(for: r), value: driver.displayedShift(
                viewportH: viewportH, style: style))
            .animation(style.spring, value: driver.anchorRow)
            .animation(.easeInOut(duration: 0.25), value: driver.paused)
        }
    }

    /// Live-row TimelineView capped at 60 Hz (P3c-3): `.animation`
    /// runs at display cadence — 120–144 Hz on ProMotion — and each
    /// commit walks the window's display cycle; karaoke fill reads
    /// fine at 60 Hz and the commit cost halves.
    @ViewBuilder
    private func liveTimeline<Content: View>(
        @ViewBuilder _ content: @escaping () -> Content
    ) -> some View {
        if ExpFlags.timelineUncapped {
            TimelineView(.animation) { _ in
                let _ = stats?.tick()
                content()
            }
        } else {
            TimelineView(.periodic(from: .now, by: 1.0 / 60)) { _ in
                let _ = stats?.tick()
                content()
            }
        }
    }

    /// The spring+cascade is used ONLY for a forward line advance
    /// (`driver.cascade`). Every other shift — seek, resize, font/
    /// translation re-measure, doc change, manual-scroll resume —
    /// snaps instantly (`nil`): an animated re-anchor whose per-row
    /// targets stream in over several layout passes lets rows cross
    /// each other mid-flight (P3c-1 round-2 overlap fix).
    private func shiftAnimation(for r: Int) -> Animation? {
        driver.cascade
            ? style.spring.delay(driver.rowDelay(for: r, style: style))
            : nil
    }

    @ViewBuilder
    private func lyricText(_ r: Int, lineIndex i: Int,
                           _ line: LyricLine) -> some View {
        let secondary = line.agent == .secondary
        let size = style.fontSize * fontScale
            * (line.isBackgroundVocal ? style.bgVocalScale : 1)
        let font = Font.system(size: size, weight: style.weight)
        if driver.live, driver.positionAdvancing,
           i == driver.activeIndex || i == driver.leadInIndex {
            // Live row: per-frame fill. TimelineView wraps ONLY this Text
            // (+ the subLine's, so the bg vocal fills while the row is
            // active).
            liveTimeline {
                VStack(alignment: secondary ? .trailing : .leading,
                       spacing: 2) {
                    karaokeText(line)
                        .font(font)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(
                            secondary ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textRenderer(KaraokeRenderer(
                            positionMs: positionMs(), style: style,
                            stats: stats))
                    subLineText(line, secondary: secondary, live: true)
                }
            }
        } else {
            let _ = stats?.noteRowEval()
            // Paused/frozen clock: render the active row's fill once,
            // statically — no TimelineView commits until motion resumes.
            let stillActive = i == driver.activeIndex
                || i == driver.leadInIndex
            VStack(alignment: secondary ? .trailing : .leading,
                   spacing: 2) {
                if stillActive {
                    karaokeText(line)
                        .font(font)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(
                            secondary ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textRenderer(KaraokeRenderer(
                            positionMs: positionMs(), style: style,
                            stats: stats))
                } else {
                    karaokeText(line)
                        .font(font)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(
                            secondary ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                subLineText(line, secondary: secondary,
                            live: stillActive)
            }
        }
    }

    /// Background-vocal sub-line under the main lyric (P3c-2):
    /// `bgVocalScale`/`bgVocalOpacity`, same alignment as the main line.
    @ViewBuilder
    private func subLineText(_ line: LyricLine, secondary: Bool,
                             live: Bool) -> some View {
        if let sub = line.subLine {
            let t = karaokeText(LyricLine(
                startMs: sub.startMs, durationMs: sub.durationMs,
                text: sub.text, syllables: sub.syllables))
            .font(.system(size: style.fontSize * fontScale
                          * style.bgVocalScale,
                          weight: style.weight))
            .foregroundStyle(.white.opacity(style.bgVocalOpacity))
            .multilineTextAlignment(secondary ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            if live {
                t.textRenderer(KaraokeRenderer(
                    positionMs: positionMs(), style: style))
            } else {
                t
            }
        }
    }

    private func blur(for r: Int) -> CGFloat {
        if driver.paused || ExpFlags.noBlur { return 0 } // scroll-unblur (AM)
        guard let a = driver.anchorRow else { return 0 }
        return style.distanceBlur(abs(r - a))
    }

    private func opacity(for r: Int, line: LyricLine) -> Double {
        let base = driver.paused
            ? (r == driver.anchorRow ? 1 : style.scrollUnblurOpacity)
            : (r == driver.anchorRow ? 1 : style.inactiveOpacity)
        return line.isBackgroundVocal ? base * style.bgVocalOpacity : base
    }

    // MARK: - Driver loop + wheel

    /// 60 Hz index/lead-in/resume loop — cancelled by .task on disappear;
    /// all writes are change-guarded so the body isn't re-evaluated per frame.
    private func driveLoop() async {
        let rs = rows
        while !Task.isCancelled {
            if let check = liveCheck, check() != driver.live {
                driver.live = check()
            }
            driver.update(positionMs: positionMs(), rows: rs,
                          lines: lines)
            driver.maybeResume(style: style)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func startWheelMonitor(viewportH: CGFloat) {
        wheelMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .scrollWheel) { [driver] e in
                if e.window?.isKeyWindow == true {
                    driver.wheel(deltaY: e.scrollingDeltaY,
                                 viewportH: viewportH, style: style)
                }
                return e
            }
    }

    private func stopWheelMonitor() {
        if let m = wheelMonitor { NSEvent.removeMonitor(m) }
        wheelMonitor = nil
    }
}
