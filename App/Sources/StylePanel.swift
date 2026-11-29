import SwiftUI
import LyricsUI

/// Right column of the Playground: sliders for every KaraokeStyle field,
/// frame stats, reset + copy-JSON.
struct StylePanel: View {
    @Bindable var styleStore: KaraokeStyleStore
    @Binding var statsText: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                group("Frame stats") {
                    Text(statsText.isEmpty ? "—" : statsText)
                        .font(.system(.caption, design: .monospaced))
                }
                HStack {
                    Button("Reset defaults") { styleStore.reset() }
                    Button("Copy JSON") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            styleStore.json(), forType: .string)
                    }
                }
                .controlSize(.small)
                Divider().padding(.vertical, 6)
                group("Text") {
                    slider("fontSize", \.fontSize, 16...48)
                    weightPicker
                    slider("lineSpacing", \.lineSpacing, 0...40)
                    slider("translationScale", \.translationScale, 0.3...0.9)
                    slider("translationOpacity", \.translationOpacity, 0...1)
                }
                group("Fill") {
                    slider("dimOpacity", \.dimOpacity, 0...1)
                    slider("sungOpacity", \.sungOpacity, 0...1)
                    slider("featherPt", \.featherPt, 0...16)
                }
                group("Lift & glow") {
                    slider("liftPt", \.liftPt, 0...8)
                    slider("liftEaseMs", \.liftEaseMs, 0...500)
                    slider("sungGlowOpacity", \.sungGlowOpacity, 0...1)
                    slider("sungGlowRadius", \.sungGlowRadius, 0...16)
                    slider("glowRadius", \.glowRadius, 0...16)
                    slider("glowMinDurationMs", \.glowMinDurationMs, 300...3000)
                }
                group("Inactive lines") {
                    slider("inactiveOpacity", \.inactiveOpacity, 0...1)
                    slider("inactiveScale", \.inactiveScale, 0.7...1)
                    slider("scrollUnblurOpacity",
                           \.scrollUnblurOpacity, 0...1)
                    slider("inactiveBlurPerLine", \.inactiveBlurPerLine, 0...4)
                    slider("maxBlur", \.maxBlur, 0...12)
                }
                group("Background vocals") {
                    slider("bgVocalScale", \.bgVocalScale, 0.4...1)
                    slider("bgVocalOpacity", \.bgVocalOpacity, 0...1)
                }
                group("Scroll") {
                    slider("activeAnchor", \.activeAnchor, 0.1...0.7)
                    slider("springResponse", \.springResponse, 0.1...1.0)
                    slider("springDamping", \.springDamping, 0.5...1.0)
                    slider("staggerMs", \.staggerMs, 0...120)
                    slider("manualPauseSec", \.manualPauseSec, 1...8)
                }
            }
            .padding(12)
        }
        .frame(width: 300)
        .background(Color(white: 0.1))
    }

    private func group(_ title: String,
                       @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            c()
        }
        .padding(.bottom, 6)
    }

    private func slider(_ name: String,
                        _ key: WritableKeyPath<KaraokeStyle, Double>,
                        _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 128, alignment: .leading)
            Slider(value: Binding(
                get: { styleStore.style[keyPath: key] },
                set: { styleStore.style[keyPath: key] = $0 }),
                   in: range)
            Text(String(format: "%.2f",
                        styleStore.style[keyPath: key]))
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 40)
        }
    }

    private var weightPicker: some View {
        HStack(spacing: 6) {
            Text("weight")
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 128, alignment: .leading)
            Picker("", selection: Binding(
                get: { styleStore.style.weightRaw },
                set: { styleStore.style.weightRaw = $0 })) {
                    Text("regular").tag(0)
                    Text("bold").tag(1)
                    Text("heavy").tag(2)
                }
                .pickerStyle(.segmented)
        }
    }
}
