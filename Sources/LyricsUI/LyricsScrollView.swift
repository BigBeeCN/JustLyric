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

    @State private var driver = ScrollDriver()
    @State private var wheelMonitor: Any?

    public init(lines: [LyricLine], positionMs: @escaping () -> Double,
                style: KaraokeStyle, stats: FrameStats? = nil,
                liveCheck: (() -> Bool)? = nil) {
        self.lines = lines
        self.positionMs = positionMs
        self.style = style
        self.stats = stats
        self.liveCheck = liveCheck
    }

    private var rows: [ScrollRow] { ScrollDriver.rows(from: lines) }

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
        }
        .clipped()
        // Fade applies to the VIEWPORT, in fixed points. It used to sit on
        // the VStack, which is far taller than the viewport (all rows +
        // half-viewport padding each side): the fraction computed from the
        // viewport height stretched over that whole height and left long
        // docs' visible rows inside the semi-transparent band (active line
        // measured at ~0.25 effective alpha in the main window).
        .mask(fadeMask)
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
            if driver.live, driver.anchorRow == r {
                TimelineView(.animation) { _ in
                    let _ = stats?.tick()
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
            action: { driver.heights.update(r, $0) }
        .offset(y: driver.displayedShift(
            viewportH: viewportH, style: style))
        .animation(
            style.spring.delay(driver.cascadeDelay(for: r, style: style)),
            value: driver.displayedShift(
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
                    action: { driver.heights.update(r, $0) }
                .offset(y: driver.displayedShift(
                    viewportH: viewportH, style: style))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                lyricText(r, lineIndex: i, line)
                if let tr = line.translation, !tr.isEmpty {
                    Text(tr)
                        .font(.system(size: style.fontSize
                                      * style.translationScale))
                        .foregroundStyle(.white.opacity(
                            r == driver.anchorRow
                                ? style.translationOpacity
                                : style.translationOpacity * 0.6))
                }
            }
            .blur(radius: blur(for: r))
            .opacity(opacity(for: r, line: line))
            .onGeometryChange(for: CGFloat.self) { $0.size.height }
                action: { driver.heights.update(r, $0) }
            .offset(y: driver.displayedShift(
                viewportH: viewportH, style: style))
            .animation(
                style.spring.delay(driver.cascadeDelay(for: r,
                                                       style: style)),
                value: driver.displayedShift(
                    viewportH: viewportH, style: style))
        }
    }

    @ViewBuilder
    private func lyricText(_ r: Int, lineIndex i: Int,
                           _ line: LyricLine) -> some View {
        let size = style.fontSize
            * (line.isBackgroundVocal ? style.bgVocalScale : 1)
        let font = Font.system(size: size, weight: style.weight)
        if driver.live, i == driver.activeIndex || i == driver.leadInIndex {
            // Live row: per-frame fill. TimelineView wraps ONLY this Text.
            TimelineView(.animation) { _ in
                let _ = stats?.tick()
                karaokeText(line)
                    .font(font)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textRenderer(KaraokeRenderer(
                        positionMs: positionMs(), style: style,
                        stats: stats))
            }
        } else {
            let _ = stats?.noteRowEval()
            karaokeText(line)
                .font(font)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func blur(for r: Int) -> CGFloat {
        guard let a = driver.anchorRow else { return 0 }
        return style.distanceBlur(abs(r - a))
    }

    private func opacity(for r: Int, line: LyricLine) -> Double {
        let base = r == driver.anchorRow ? 1 : style.inactiveOpacity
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
