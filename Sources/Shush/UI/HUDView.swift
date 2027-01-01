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
            level: { controller.level },
            isArabic: controller.isArabic,
            download: controller.arabicDownload,
            toggleLanguage: { controller.toggleLanguage() },
            cancel: { controller.cancelCurrentRecording() }
        )
        .shushEnvironment(settings)
    }
}

/// What the bar shows, from plain values.
struct HUDPill: View {
    let state: DictationController.State
    let transcript: String
    /// Read only by the waveform: it changes many times a second, and the text need not follow.
    let level: () -> Float
    let isArabic: Bool
    let download: Int?
    var toggleLanguage: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: DS.Space.roomy) {
                Waveform(level: level, isActive: state == .listening)
                    .frame(width: 84, height: 34)

                // The right-to-left mark keeps Arabic running that way when it opens with a Latin word.
                Text((isRightToLeft ? "\u{200F}" : "") + Self.fitted(label, width: textWidth))
                    .font(DS.Font.medium(15))
                    .foregroundStyle(isError ? DS.Color.danger : DS.Color.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.head)
                    .frame(width: textWidth, alignment: .leading)
                    // Leading means the right edge for Arabic.
                    .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
                    .animation(.easeOut(duration: 0.12), value: transcript)
            }
            .padding(.horizontal, DS.Space.wide)
            .padding(.trailing, buttonRoom)
            .padding(.top, DS.Space.snug)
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

    /// Room for the language button, which is wider while Arabic downloads.
    private var buttonRoom: CGFloat {
        DS.Space.wide + (download == nil ? 30 : 64)
    }

    private var textWidth: CGFloat {
        420 - 2 * DS.Space.wide - buttonRoom - 84 - DS.Space.roomy
    }

    /// What is heard in Arabic, and the app's own Arabic messages. English errors and notices
    /// stay left to right in either mode.
    private var isRightToLeft: Bool {
        label.isRightToLeft || (isArabic && !transcript.isEmpty && label == transcript)
    }

    /// The end of a long text that fits on two lines, starting at a whole word. A "…" after the
    /// last word marks the cut, at the far end of the last line in either direction.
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
        let words = text.split(whereSeparator: \.isWhitespace)
        // Two lines never hold this many words, and measuring a long dictation is slow.
        let most = 80
        if words.count <= most, fits(text) { return text }
        func tail(from start: Int) -> String {
            let kept = words[start...].joined(separator: " ")
            // Arabic live text may already end with dots.
            return kept.hasSuffix("…") || kept.hasSuffix("...") ? kept : kept + "…"
        }
        var low = max(1, words.count - most)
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

    var label: String {
        switch state {
        case .starting: listening
        case .listening: transcript.isEmpty ? listening : transcript
        // A batch engine transcribes in one pass on release, so there's nothing to show until
        // it lands — say what's happening instead of leaving an empty pill.
        case .finishing: transcript.isEmpty ? (isArabic ? "جارٍ الكتابة…" : "Transcribing…") : transcript
        case .notice(let message): message
        case .error(let message): message
        case .idle: ""
        }
    }

    private var listening: String {
        if let download {
            return L.t("Downloading Arabic… \(download)%", "جارٍ تنزيل النموذج العربي… \(download)%")
        }
        return isArabic ? "أستمع إليك…" : "Listening…"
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
        .help(L.t(
            "Switch between English and Arabic (Space while holding the dictation key, or your keyboard language shortcut)",
            "التبديل بين العربية والإنجليزية (اضغط Space أثناء الضغط على مفتاح الإملاء، أو استخدم اختصار تغيير لغة لوحة المفاتيح)"
        ))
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
        .help(L.t("Cancel recording", "إلغاء التسجيل"))
    }
}

/// Level-reactive bars. Each bar gets a fixed phase offset so the group ripples rather
/// than pumping in unison.
private struct Waveform: View {
    let level: () -> Float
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
        let amplitude = CGFloat(max(0.04, level()))
        // Wave rides on top of the level so bars still breathe during quiet passages.
        let scaled = amplitude * (0.55 + 0.45 * CGFloat(wave))
        return floorHeight + max(0, scaled) * 30
    }
}
