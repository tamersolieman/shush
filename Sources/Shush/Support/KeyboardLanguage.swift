import Carbon.HIToolbox
import Foundation

/// Ties the dictation language to the macOS keyboard language, so the system's own input
/// source shortcut (whatever it is set to) switches Shush too.
@MainActor
struct KeyboardLanguage {
    /// The language the keyboard asks for, or `nil` when there is no Arabic keyboard to follow.
    var current: () -> DictationLanguage?
    /// Moves the keyboard along when the language is switched inside Shush.
    var select: (DictationLanguage) -> Void

    static let system = KeyboardLanguage(
        current: {
            guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
            return language(current: languages(of: source), enabled: enabledSources().map(languages(of:)))
        },
        select: { language in
            let sources = enabledSources()
            guard sources.contains(where: { isArabic(languages(of: $0)) }) else { return }
            if let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
               isArabic(languages(of: source)) == (language == .arabic) {
                return
            }
            // For English, the Latin keyboard used last.
            let target = language == .arabic
                ? sources.first { isArabic(languages(of: $0)) }
                : TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue()
            if let target { TISSelectInputSource(target) }
        }
    )

    /// - Parameters:
    ///   - current: the languages of the keyboard in use, main one first.
    ///   - enabled: the same for every keyboard the user can switch to.
    static func language(current: [String], enabled: [[String]]) -> DictationLanguage? {
        guard enabled.contains(where: isArabic) else { return nil }
        return isArabic(current) ? .arabic : .english
    }

    private nonisolated static func isArabic(_ languages: [String]) -> Bool {
        languages.first.map { $0 == "ar" || $0.hasPrefix("ar-") } ?? false
    }

    private static func enabledSources() -> [TISInputSource] {
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
        return TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private nonisolated static func languages(of source: TISInputSource) -> [String] {
        guard let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return [] }
        return Unmanaged<CFArray>.fromOpaque(value).takeUnretainedValue() as? [String] ?? []
    }
}

/// Calls back whenever the keyboard language changes, even while Shush is in the background.
@MainActor
final class KeyboardLanguageWatcher: NSObject {
    var onChange: (() -> Void)?

    func start() {
        stop()
        // The default behaviour holds notifications back from an app that isn't frontmost.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(changed),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    func stop() {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func changed() {
        onChange?()
    }
}
