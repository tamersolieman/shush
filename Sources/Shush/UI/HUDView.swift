import AppKit
import SwiftUI

/// The floating bar while you dictate.
struct HUDView: View {
    @Bindable var controller: DictationController
    @State private var settings = Settings.shared

    var body: some View {
        HUDPill(
            state: controller.state,
            transcript: controller.transcript,
            level: controller.level,
            isArabic: controller.isArabic,
            download: controller.arabicDownload,
            toggleLanguage: { controller.toggleLanguage() },
            cancel: { controller.cancelCurrentRecording() }
        )
        .preferredColorScheme(settings.appearance.colorScheme)
    }
}

/// What the bar shows, from plain values.
struct HUDPill: View {
    let state: DictationController.State
    let transcript: String
    let level: Float
    let isArabic: Bool
    let download: Int?
    var toggleLanguage: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // In Arabic the bars are on the right and the words run leftwards from them. The
            // buttons stay where they are, so switching doesn't move what was just clicked.
            HStack(spacing: DS.Space.roomy) {
                Waveform(level: level, isActive: state == .listening)
                    .frame(width: 84, height: 34)

                Text(Self.fitted(label, width: textWidth))
                    .font(DS.Font.medium(15))
                    .foregroundStyle(isError ? DS.Color.danger : DS.Color.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.head)
                    // The words' own direction, so English messages keep their punctuation
                    // at the end even when they sit on the right.
                    .environment(\.layoutDirection, label.isRightToLeft ? .rightToLeft : .leftToRight)
                    .multilineTextAlignment(isArabic == label.isRightToLeft ? .leading : .trailing)
                    // Against the bars: leading in the row's direction, which is mirrored in Arabic.
                    .frame(width: textWidth, alignment: .leading)
                    .animation(.easeOut(duration: 0.12), value: transcript)
            }
            .environment(\.layoutDirection, isArabic ? .rightToLeft : .leftToRight)
            .padding(.horizontal, DS.Space.wide)
            .padding(.trailing, buttonRoom)
            // In Arabic the bars sit under the buttons, so they start a little lower.
            .padding(.top, isArabic ? DS.Space.roomy : DS.Space.snug)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if state.isActive {
                    LanguageChip(isArabic: isArabic, download: download, action: toggleLanguage)
                }
                CloseButton(action: cancel)
            }
            .padding(8)
        }
        .frame(width: 420, height: 76)
        // Solid, so nothing behind it needs blurring while the words update.
        .background(DS.Color.surface)
        .overlay(alignment: .bottom) {
            DS.Color.accent.frame(height: 3).padding(.horizontal, 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.hud, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.hud, style: .continuous)
                .strokeBorder(DS.Color.borderStrong, lineWidth: DS.Border.hairline)
        }
        .shushText()
    }

    /// Room for the buttons beside the words. In Arabic the words are on the other side.
    private var buttonRoom: CGFloat {
        isArabic ? 0 : DS.Space.wide + (download == nil ? 30 : 64)
    }

    private var textWidth: CGFloat {
        420 - 2 * DS.Space.wide - buttonRoom - 84 - DS.Space.roomy
    }

    /// The end of a long text that fits on two lines, starting at a whole word.
    static func fitted(_ text: String, width: CGFloat) -> String {
        let font = NSFont(name: "Tajawal-Medium", size: 15) ?? .systemFont(ofSize: 15, weight: .medium)
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        func fits(_ candidate: String) -> Bool {
            // A little narrower than the view, as SwiftUI may wrap slightly earlier.
            (candidate as NSString).boundingRect(
                with: NSSize(width: width - 6, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin, attributes: [.font: font]
            ).height <= 2 * lineHeight + 1
        }
        if fits(text) { return text }
        let words = text.split(whereSeparator: \.isWhitespace)
        func tail(from start: Int) -> String { "… " + words[start...].joined(separator: " ") }
        var low = 1
        var high = words.count - 1
        while low < high {
            let middle = (low + high) / 2
            if fits(tail(from: middle)) { high = middle } else { low = middle + 1 }
        }
        return low < words.count ? tail(from: low) : text
    }

    private var isError: Bool {
        if case .error = state { return true }
        return false
    }

    private var label: String {
        switch state {
        case .starting: listening
        case .listening: transcript.isEmpty ? listening : transcript
        // A batch engine transcribes in one pass on release, so there's nothing to show until
        // it lands — say what's happening instead of leaving an empty pill.
        case .finishing: transcript.isEmpty ? "Transcribing…" : transcript
        case .notice(let message): message
        case .error(let message): message
        case .idle: ""
        }
    }

    private var listening: String {
        if let download { return "Downloading Arabic… \(download)%" }
        return isArabic ? "Listening in Arabic…" : "Listening…"
    }
}

/// The language being heard. Clicking it switches, as does tapping Space while the key is held.
private struct LanguageChip: View {
    let isArabic: Bool
    let download: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DS.Font.bold(11))
                .foregroundStyle(isArabic ? DS.Color.textOnAccent : DS.Color.textSecondary)
                .padding(.horizontal, 7)
                .frame(minWidth: 26, minHeight: 18)
                .background(isArabic ? DS.Color.primary : DS.Color.raised, in: .capsule)
        }
        .buttonStyle(.plain)
        .help("Switch between English and Arabic (Space while holding the dictation key)")
    }

    private var title: String {
        if isArabic { return "ع" }
        return download.map { "EN · \($0)%" } ?? "EN"
    }
}

/// Cancels the recording — discards audio, injects nothing. Adding this meant `HUDPanel`
/// had to stop ignoring mouse events entirely (AppKit has no per-pixel click-through for a
/// single window), so the HUD's small footprint now briefly blocks clicks to whatever's
/// beneath it while it's visible — an acceptable trade for a working cancel button.
private struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(DS.Color.textSecondary)
                .frame(width: 18, height: 18)
                .background(DS.Color.raised, in: .circle)
        }
        .buttonStyle(.plain)
        .help("Cancel recording")
    }
}

/// Level-reactive bars. Each bar gets a fixed phase offset so the group ripples rather
/// than pumping in unison.
private struct Waveform: View {
    let level: Float
    let isActive: Bool

    private static let barCount = 12
    private static let phases: [Double] = (0..<barCount).map { index in
        // Irrational multiplier keeps the offsets from lining up into a visible period.
        (Double(index) * 0.618).truncatingRemainder(dividingBy: 1)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<Self.barCount, id: \.self) { index in
                    Capsule()
                        .fill(DS.Color.primary)
                        .frame(width: 4, height: height(for: index, at: t))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func height(for index: Int, at time: TimeInterval) -> CGFloat {
        let floorHeight: CGFloat = 4
        guard isActive else { return floorHeight }

        let phase = Self.phases[index]
        let wave = sin(time * 6.0 + phase * .pi * 2)
        let amplitude = CGFloat(max(0.04, level))
        // Wave rides on top of the level so bars still breathe during quiet passages.
        let scaled = amplitude * (0.55 + 0.45 * CGFloat(wave))
        return floorHeight + max(0, scaled) * 30
    }
}
