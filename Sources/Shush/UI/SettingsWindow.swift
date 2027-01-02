import AppKit
import Carbon.HIToolbox
import FluidAudio
import ShushDictionary
import Speech
import SwiftUI

/// One settings page, as a destination under the sidebar's "Settings" group: the simple page,
/// then the three under "Advanced".
enum SettingsSection: String, CaseIterable, Identifiable {
    case simple, general, dictation, writing

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .simple: L.t("Simple", "بسيط")
        case .general: L.t("General", "عام")
        case .dictation: L.t("Dictation", "الإملاء")
        case .writing: L.t("Writing", "الكتابة")
        }
    }

    var icon: String {
        switch self {
        case .simple: "bolt"
        case .general: "switch.2"
        case .dictation: "keyboard"
        case .writing: "sparkles"
        }
    }

    var isAdvanced: Bool { self != .simple }
}

/// The cards on one settings page.
private struct SettingsSectionContent: View {
    @Bindable var controller: DictationController
    let section: SettingsSection
    let openDictionary: () -> Void
    @State private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            switch section {
            case .simple:
                SimpleSection(settings: settings, openDictionary: openDictionary)
            case .general:
                SettingsCard(title: L.t("App", "التطبيق")) { AppSection(settings: settings) }
                SettingsCard(title: L.t("Account", "الحساب")) { AccountSection(settings: settings) }
                SettingsCard(title: L.t("History", "السجل")) { HistorySection(settings: settings) }
                SettingsCard(title: L.t("About", "حول التطبيق")) { AboutSection() }
            case .dictation:
                SettingsCard(title: L.t("How you dictate", "طريقة الإملاء")) {
                    DictationSection(controller: controller, settings: settings)
                }
                SettingsCard(title: L.t("Speed and accuracy", "السرعة والدقة")) { SpeedSection(settings: settings) }
                SettingsCard(title: L.t("Sound", "الصوت")) { AudioSection(settings: settings) }
                SettingsCard(title: L.t("Language", "اللغة")) { LanguageSection(settings: settings) }
            case .writing:
                SettingsCard(title: L.t("While dictating", "أثناء الإملاء")) { WritingSection(settings: settings) }
                SettingsCard(title: L.t("In other apps", "في التطبيقات الأخرى")) { OtherAppsSection(settings: settings) }
                SettingsCard(title: L.t("Your words", "كلماتك")) { DictionaryLinkRow(open: openDictionary) }
            }
        }
    }
}

struct SettingsSectionPage: View {
    @Bindable var controller: DictationController
    let section: SettingsSection
    let openDictionary: () -> Void

    var body: some View {
        ScrollView {
            SettingsSectionContent(controller: controller, section: section, openDictionary: openDictionary)
                .padding(.horizontal, DS.Space.panel)
                .padding(.top, DS.Space.base)
                .padding(.bottom, DS.Space.panel)
        }
    }
}

/// The separate ⌘, window: the same four pages, one under the other.
struct SettingsPageView: View {
    @Bindable var controller: DictationController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.section) {
                ForEach(SettingsSection.allCases) { section in
                    VStack(alignment: .leading, spacing: DS.Space.base) {
                        Text(section.title)
                            .font(DS.Font.pageTitle)
                            .foregroundStyle(DS.Color.textPrimary)
                        SettingsSectionContent(controller: controller, section: section) {
                            AppRouter.shared.showDictionary = true
                            openWindow(id: "main")
                        }
                    }
                }
            }
            .padding(DS.Space.panel)
        }
    }
}

/// The standalone ⌘, window — a thin wrapper around `SettingsPageView` so both entry points
/// share one implementation.
struct SettingsWindow: View {
    @Bindable var controller: DictationController

    @State private var settings = Settings.shared

    var body: some View {
        SettingsPageView(controller: controller)
            .background(DS.Color.background)
            .frame(width: 640, height: 720)
            .shushEnvironment(settings)
    }
}

// MARK: - Shared row scaffolding

/// A titled, bordered card holding a few related rows.
private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.isArabic ? title : title.uppercased())
                .font(DS.Font.sectionHeader)
                .kerning(L.isArabic ? 0 : 0.6)
                .foregroundStyle(DS.Color.accent)
                .padding(.horizontal, DS.Space.roomy)
                .padding(.top, DS.Space.base)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
        }
        .card()
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var value: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.roomy) {
            Text(title)
                .font(DS.Font.label)
                .foregroundStyle(DS.Color.textPrimary)
            Spacer(minLength: DS.Space.roomy)
            control
        }
        .padding(.horizontal, DS.Space.roomy)
        .frame(height: 48)
    }
}

/// A settings row whose control is "value text + chevron" — the whole row opens a menu.
private struct MenuRow<MenuItems: View>: View {
    let title: String
    let value: String
    @ViewBuilder var menuItems: MenuItems

    var body: some View {
        SettingsRow(title: title) {
            Menu {
                menuItems
            } label: {
                MenuValue(value)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(DS.Color.primary)
        }
    }
}

// MARK: - Simple

private struct SimpleSection: View {
    @Bindable var settings: Settings
    let openDictionary: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.roomy) {
            ForEach(SpeechPreset.allCases, id: \.self) { preset in
                PresetButton(preset: preset, isSelected: settings.preset == preset) {
                    settings.apply(preset)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if let preset = settings.preset { settings.lastPreset = preset }
        }

        if settings.preset == nil {
            customNotice
        }

        SettingsCard(title: L.t("Your words", "كلماتك")) { DictionaryLinkRow(open: openDictionary) }
    }

    private var customNotice: some View {
        HStack(spacing: DS.Space.roomy) {
            Text(customMessage)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let last = settings.lastPreset {
                Button(L.t("Back to \(last.localizedTitle)", "العودة إلى \(last.localizedTitle)")) { settings.apply(last) }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }
        }
        .padding(DS.Space.roomy)
        .background(DS.Color.warning.opacity(0.15), in: .rect(cornerRadius: DS.Radius.card))
    }

    private var customMessage: String {
        guard let last = settings.lastPreset else {
            return L.t(
                "Custom. Your current settings match neither Fast nor Accurate.",
                "مخصّص. إعداداتك الحالية لا تطابق وضع سريع ولا دقيق."
            )
        }
        let sep = L.isArabic ? "، " : ", "
        let changed = settings.presetValues.localizedDifferences(from: last.values).joined(separator: sep)
        return L.t(
            "Custom. You changed \(changed) in Advanced.",
            "مخصّص. قمت بتغيير \(changed) في الإعدادات المتقدمة."
        )
    }
}

private struct PresetButton: View {
    let preset: SpeechPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Space.snug) {
                HStack {
                    Text(preset.localizedTitle)
                        .font(DS.Font.heavy(17))
                        .foregroundStyle(DS.Color.textPrimary)
                    Spacer()
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? DS.Color.primary : DS.Color.textTertiary)
                }
                Text(preset.localizedSummary)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(preset.typicalWait)
                    .font(DS.Font.heavy(28))
                    .foregroundStyle(isSelected ? DS.Color.primary : DS.Color.textPrimary)
                    .environment(\.layoutDirection, .leftToRight)
                Text(L.t("typical wait after you release the key", "متوسط الانتظار بعد رفع إصبعك عن المفتاح"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            .padding(DS.Space.wide)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.card))
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .strokeBorder(isSelected ? DS.Color.primary : DS.Color.border, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DictionaryLinkRow: View {
    let open: () -> Void

    var body: some View {
        SettingsRow(title: L.t("Dictionary", "القاموس")) {
            Button(action: open) {
                HStack(spacing: 4) {
                    Text(L.t("Open", "فتح"))
                    Image(systemName: L.isArabic ? "chevron.left" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .buttonStyle(.shushLink)
        }
        RowSubtitle(L.t(
            "Words and replacements. The same list in Fast and Accurate.",
            "الكلمات والاستبدالات. نفس القائمة في وضعي «سريع» و«دقيق»."
        ))
    }
}

// MARK: - App

private struct AppSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: L.t("Launch at Login", "التشغيل عند تسجيل الدخول"), isOn: $settings.launchAtLogin)
        CardDivider()

        MenuRow(title: L.t("Theme", "المظهر"), value: settings.appearance.localizedName) {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                Button(mode.localizedName) { settings.appearance = mode }
            }
        }
        CardDivider()

        MenuRow(title: L.t("Interface Language", "لغة الواجهة"), value: settings.appLanguage.displayName) {
            ForEach(AppLanguage.allCases, id: \.self) { language in
                Button(language.displayName) { settings.appLanguage = language }
            }
        }
    }
}

// MARK: - Dictation

private struct DictationSection: View {
    @Bindable var controller: DictationController
    @Bindable var settings: Settings

    @State private var recorder = KeyRecorder()
    @State private var isRecording = false

    var body: some View {
        SettingsRow(title: L.t("Dictation Key", "مفتاح الإملاء")) {
            HStack(spacing: DS.Space.snug) {
                Button {
                    beginRecording()
                } label: {
                    Text(isRecording ? L.t("Press any key…", "اضغط أي مفتاح…") : settings.pushToTalkKey.displayName)
                        .font(DS.Font.value)
                        .foregroundStyle(isRecording ? DS.Color.primary : DS.Color.textTertiary)
                }
                .buttonStyle(.plain)
                if !isRecording, settings.pushToTalkKey != .default {
                    ResetButton {
                        settings.pushToTalkKey = .default
                        controller.reloadHotkey()
                    }
                }
            }
        }
        RowSubtitle(L.t("Escape cancels a recording.", "مفتاح Escape يُلغي التسجيل."))
            // Leaving the page mid-capture must not take the next key pressed elsewhere.
            .onDisappear {
                recorder.stop()
                isRecording = false
            }
        CardDivider()

        MenuRow(
            title: L.t("Recording", "التسجيل"),
            value: settings.pushToTalkEnabled
                ? L.t("Hold the key", "اضغط مع الاستمرار")
                : L.t("Press to start and stop", "اضغط للبدء والإيقاف")
        ) {
            Button(L.t("Hold the key", "اضغط مع الاستمرار")) { settings.pushToTalkEnabled = true }
            Button(L.t("Press to start and stop", "اضغط للبدء والإيقاف")) { settings.pushToTalkEnabled = false }
        }
    }

    private func beginRecording() {
        isRecording = true
        recorder.start { captured in
            isRecording = false
            guard captured.keyCode != Int64(kVK_Escape) else { return }
            settings.pushToTalkKey = captured
            controller.reloadHotkey()
        }
    }
}

// MARK: - Language

private struct LanguageSection: View {
    @Bindable var settings: Settings
    @State private var availableLocales: [Locale] = []

    private var cohereLanguages: [CohereAsrConfig.Language] {
        CohereAsrConfig.Language.allCases.sorted { $0.englishName < $1.englishName }
    }

    private var currentLabel: String {
        if settings.engine == .cohere {
            let code = String(settings.speechLanguage.prefix(2)).lowercased()
            return (CohereAsrConfig.Language(rawValue: code) ?? .english).englishName
        }
        return settings.speechLanguage == "auto"
            ? L.t("Auto Detect", "تحديد تلقائي")
            : displayName(for: settings.speechLanguage)
    }

    var body: some View {
        SettingsRow(title: L.t("Language", "اللغة")) {
            HStack(spacing: DS.Space.snug) {
                if settings.engine == .cohere {
                    Menu {
                        ForEach(cohereLanguages, id: \.rawValue) { language in
                            Button(language.englishName) { settings.speechLanguage = language.rawValue }
                        }
                    } label: {
                        MenuValue(currentLabel)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                } else {
                    Menu {
                        Button(L.t("Auto Detect", "تحديد تلقائي")) { settings.speechLanguage = "auto" }
                        if !availableLocales.isEmpty { Divider() }
                        ForEach(availableLocales, id: \.identifier) { locale in
                            Button(displayName(for: locale.identifier)) {
                                settings.speechLanguage = locale.identifier
                            }
                        }
                    } label: {
                        MenuValue(currentLabel)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                if settings.speechLanguage != "auto" {
                    ResetButton { settings.speechLanguage = "auto" }
                }
            }
        }
        CardDivider()

        ToggleRow(title: L.t("Translate to English", "الترجمة إلى الإنجليزية"), isOn: $settings.translateToEnglish)
            .disabled(settings.speechLanguage == "auto")
            .opacity(settings.speechLanguage == "auto" ? 0.5 : 1)
        .task(id: settings.engine) {
            let locales = settings.engine == .appleDictionary
                ? await DictationTranscriber.supportedLocales
                : await SpeechTranscriber.supportedLocales
            availableLocales = locales.sorted { displayName(for: $0.identifier) < displayName(for: $1.identifier) }
        }
    }

    private func displayName(for identifier: String) -> String {
        settings.appLanguage.locale.localizedString(forIdentifier: identifier)?.capitalized ?? identifier
    }
}

// MARK: - Audio

private struct AudioSection: View {
    @Bindable var settings: Settings
    @State private var availableMicrophones: [MicrophoneDevice] = []

    private var currentMicName: String {
        guard let id = settings.microphoneDeviceID,
              let device = availableMicrophones.first(where: { $0.id == id })
        else { return L.t("Default", "الافتراضي") }
        return device.name
    }

    var body: some View {
        SettingsRow(title: L.t("Microphone", "الميكروفون")) {
            HStack(spacing: DS.Space.snug) {
                Menu {
                    Button(L.t("Default", "الافتراضي")) { settings.microphoneDeviceID = nil }
                    if !availableMicrophones.isEmpty { Divider() }
                    ForEach(availableMicrophones) { device in
                        Button(device.name) { settings.microphoneDeviceID = device.id }
                    }
                } label: {
                    MenuValue(currentMicName)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                if settings.microphoneDeviceID != nil {
                    ResetButton { settings.microphoneDeviceID = nil }
                }
            }
        }
        CardDivider()

        ToggleRow(title: L.t("Mute While Recording", "كتم الصوت أثناء التسجيل"), isOn: $settings.muteWhileRecording)
        CardDivider()

        ToggleRow(title: L.t("Audio Feedback", "تنبيهات صوتية"), isOn: $settings.soundEnabled)
            .task { availableMicrophones = MicrophoneDevices.available() }
    }
}

// MARK: - Speed and accuracy

private struct SpeedSection: View {
    @Bindable var settings: Settings

    private var cleanupName: String {
        if !settings.cleanupEnabled { return L.t("Off", "متوقف") }
        return settings.smartCleanup ? L.t("Smart (AI)", "ذكي (AI)") : L.t("Basic", "أساسي")
    }

    var body: some View {
        MenuRow(title: L.t("Speech Engine", "محرك الكلام"), value: settings.engine.localizedName) {
            ForEach(SpeechEngineChoice.allCases, id: \.self) { choice in
                Button(choice.localizedName) { settings.engine = choice }
            }
        }
        RowSubtitle(modelNote(settings.engine))
        CardDivider()

        MenuRow(title: L.t("Cleanup", "التنقيح"), value: cleanupName) {
            Button(L.t("Smart (AI)", "ذكي (AI)")) {
                settings.cleanupEnabled = true
                settings.smartCleanup = true
            }
            .disabled(!FoundationModelFormatter.isAvailable)
            Button(L.t("Basic", "أساسي")) {
                settings.cleanupEnabled = true
                settings.smartCleanup = false
            }
            Button(L.t("Off", "متوقف")) { settings.cleanupEnabled = false }
        }
        RowSubtitle(
            FoundationModelFormatter.unavailableReason
                ?? L.t(
                    "Smart uses Apple Intelligence on this Mac. Basic uses fixed rules. The dictionary runs either way.",
                    "الوضع الذكي يستخدم Apple Intelligence على جهازك. الوضع الأساسي يعتمد على قواعد ثابتة. القاموس يعمل في الحالتين."
                )
        )
        CardDivider()

        ToggleRow(title: L.t("Remove Filler Words", "إزالة كلمات التردد"), isOn: $settings.removeFillerWords)
        CardDivider()

        ToggleRow(title: L.t("Skip Silence", "تخطي الصمت"), isOn: $settings.vadEnabled)
        RowSubtitle(L.t("Filters silence out of recordings.", "يزيل فترات الصمت من التسجيلات."))
    }

    private func modelNote(_ choice: SpeechEngineChoice) -> String {
        switch choice {
        case .apple:
            L.t("Apple's on-device transcriber. Streams text while you speak; no download.",
                "محرك Apple المدمج على جهازك. يعرض النص مباشرة أثناء التحدث بدون تنزيل.")
        case .appleDictionary:
            L.t("Apple's dictation engine. Listens for your dictionary words; no live text.",
                "محرك الإملاء من Apple. ينتبه لكلمات القاموس؛ بدون عرض مباشر للنص.")
        case .cohere:
            L.t("Cohere Transcribe. Covers Arabic and 13 other languages. Resolves on release.",
                "Cohere Transcribe. يدعم العربية و13 لغة أخرى. يُظهر النص بعد رفع المفتاح.")
        }
    }
}

// MARK: - Writing

private struct WritingSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: L.t("Polish Writing", "تحسين الصياغة"), isOn: $settings.polishWriting)
        RowSubtitle(L.t(
            "Fixes grammar and tightens phrasing. It may reword you. Needs Smart cleanup.",
            "يُصلح القواعد ويُحسّن الصياغة. قد يُعيد صياغة بعض الجمل. يتطلب التنقيح الذكي."
        ))
        CardDivider()

        ToggleRow(title: L.t("Check Words in Context", "فحص الكلمات في السياق"), isOn: $settings.checkWhenItFits)
        RowSubtitle(L.t(
            "For dictionary words set to \u{201C}When it fits\u{201D}, reads the sentence before replacing. Off leaves them as heard.",
            "لكلمات القاموس المضبوطة على «عندما يناسب السياق»، يقرأ الجملة قبل الاستبدال. عند الإيقاف تُترك كما سُمعت."
        ))
        CardDivider()

        ToggleRow(title: L.t("Learn From Corrections", "التعلّم من تصحيحاتك"), isOn: $settings.learnFromCorrectionsEnabled)
        RowSubtitle(L.t(
            "After Shush types something, watch briefly for you fixing a word by hand and offer to save it. This reads text from the app you dictated into.",
            "بعد أن يكتب شُوش النص، يراقب لفترة وجيزة إذا قمت بتعديل كلمة يدوياً ويقترح حفظها في القاموس."
        ))
    }
}

private struct OtherAppsSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: L.t("Icon on Selected Text", "أيقونة عند تحديد النص"), isOn: $settings.selectionIcon)
        RowSubtitle(L.t(
            "Shows a Shush button after you select text in another app, to rewrite it. Control + Command + R works with this off.",
            "يُظهر زر شُوش بعد تحديد نص في أي تطبيق آخر لإعادة صياغته. الاختصار Control + Command + R يعمل حتى عند إيقافه."
        ))
    }
}

// MARK: - History

private struct HistorySection: View {
    @Bindable var settings: Settings

    var body: some View {
        MenuRow(title: L.t("Keep Transcripts For", "الاحتفاظ بالنصوص لمدة"), value: settings.autoDeleteInterval.localizedName) {
            ForEach(AutoDeleteInterval.allCases, id: \.self) { interval in
                Button(interval.localizedName) { settings.autoDeleteInterval = interval }
            }
        }
        RowSubtitle(L.t("Only the text is saved, never the audio.", "يتم حفظ النص فقط، ولا يتم حفظ الصوت أبداً."))
        CardDivider()

        SettingsRow(title: L.t("History Limit", "حد السجل")) {
            HStack(spacing: DS.Space.snug) {
                Stepper(value: $settings.historyLimit, in: 1...1000) {
                    Text("\(settings.historyLimit)")
                        .font(DS.Font.value)
                        .foregroundStyle(DS.Color.textPrimary)
                        .frame(width: 32, alignment: .trailing)
                }
                Text(L.t("entries", "عنصر"))
                    .font(DS.Font.value)
                    .foregroundStyle(DS.Color.textTertiary)
            }
        }
    }
}

// MARK: - Account

private struct AccountSection: View {
    @Bindable var settings: Settings
    @State private var auth = GoogleAuthService.shared
    @State private var isConnecting = false
    @State private var connectError: String?

    var body: some View {
        if let email = settings.googleAccountEmail {
            SettingsRow(title: L.t("Signed In", "تم تسجيل الدخول")) {
                Text(email)
                    .font(DS.Font.value)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            CardDivider()

            if auth.needsReconnect {
                SettingsRow(title: L.t("Sign-in expired", "انتهت صلاحية الجلسة")) {
                    Button(isConnecting ? L.t("Connecting…", "جارٍ الربط…") : L.t("Reconnect", "إعادة الربط")) { connect() }
                        .buttonStyle(.plain)
                        .font(DS.Font.button)
                        .foregroundStyle(DS.Color.primary)
                        .disabled(isConnecting)
                }
                RowSubtitle(L.t(
                    "Google ended this sign-in, so nothing is syncing. Reconnect to resume — nothing on this Mac was lost.",
                    "أنهت Google هذه الجلسة فتوقفت المزامنة. أعد الربط للمتابعة — لم يُفقد أي شيء على جهازك."
                ), isError: true)
                if let connectError { RowSubtitle(connectError, isError: true) }
                CardDivider()
            }

            ToggleRow(
                title: L.t("Sync Settings, Dictionary, Snippets, Transcripts & Stats", "مزامنة الإعدادات والقاموس والمقتطفات والنصوص والإحصائيات"),
                isOn: $settings.syncEnabled
            )
            RowSubtitle(L.t(
                "Synced via a private, app-only folder in your Google Drive.",
                "تتم المزامنة عبر مجلد خاص بالتطبيق فقط في Google Drive."
            ))
            CardDivider()

            SettingsRow(title: L.t("Last Synced", "آخر مزامنة")) {
                Button(L.t("Sync Now", "مزامنة الآن")) { Task { await SyncEngine.shared.syncNow() } }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }
            RowSubtitle(lastSyncSubtitle, isError: settings.lastSyncError != nil)
            CardDivider()

            SettingsRow(title: L.t("Disconnect", "فصل الحساب")) {
                Button(L.t("Disconnect", "فصل الحساب")) { Task { await auth.disconnect() } }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.danger)
            }
        } else {
            SettingsRow(title: L.t("Google Account", "حساب Google")) {
                Button(isConnecting ? L.t("Connecting…", "جارٍ الربط…") : L.t("Connect", "ربط الحساب")) { connect() }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
                    .disabled(isConnecting)
            }
            RowSubtitle(L.t(
                "Sync Settings, Dictionary, Snippets, Transcripts and lifetime stats across your Macs via a private, app-only Drive folder.",
                "مزامنة الإعدادات والقاموس والمقتطفات والنصوص والإحصائيات عبر أجهزتك من خلال مجلد خاص في Google Drive."
            ))
            if let connectError { RowSubtitle(connectError, isError: true) }
        }
    }

    private func connect() {
        Task {
            isConnecting = true
            defer { isConnecting = false }
            do {
                try await auth.signIn()
                connectError = nil
            } catch {
                connectError = error.localizedDescription
            }
        }
    }

    private var lastSyncSubtitle: String {
        if let error = settings.lastSyncError {
            return L.t("Sync failed: \(error)", "فشلت المزامنة: \(error)")
        }
        if let date = settings.lastSyncDate {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = settings.appLanguage.locale
            let rel = formatter.localizedString(for: date, relativeTo: Date())
            return L.t("Synced \(rel)", "تمت المزامنة \(rel)")
        }
        return L.t("Not synced yet", "لم تتم المزامنة بعد")
    }
}

// MARK: - About

private struct AboutSection: View {
    @State private var showChangelog = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    var body: some View {
        SettingsRow(title: L.t("Version", "الإصدار")) {
            Button {
                showChangelog = true
            } label: {
                HStack(spacing: 4) {
                    Text("v\(appVersion)")
                        .environment(\.layoutDirection, .leftToRight)
                    Image(systemName: L.isArabic ? "chevron.left" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                }
            }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.primary)
                .help(L.t("View the changelog", "عرض سجل التغييرات"))
                .sheet(isPresented: $showChangelog) {
                    ChangelogSheet(currentVersion: appVersion)
                }
        }
        CardDivider()

        SettingsRow(title: L.t("Website", "الموقع الإلكتروني")) {
            Button(L.t("Visit website", "زيارة الموقع")) {
                NSWorkspace.shared.open(URL(string: "https://www.tamersolieman.com")!)
            }
            .buttonStyle(.plain)
            .font(DS.Font.button)
            .foregroundStyle(DS.Color.primary)
        }
        CardDivider()

        SettingsRow(title: L.t("App Data Folder", "مجلد بيانات التطبيق")) {
            Button(L.t("Open", "فتح")) { NSWorkspace.shared.activateFileViewerSelecting([RunLog.directory]) }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.primary)
                .help(RunLog.directory.path)
        }
        CardDivider()

        SettingsRow(title: L.t("Grammar Checker", "المدقق النحوي")) {
            Text("Harper (Apache 2.0)")
                .font(DS.Font.value)
                .foregroundStyle(DS.Color.textTertiary)
        }
        RowSubtitle(L.t("By Automattic. The licence is included in the app.", "من تطوير Automattic. الترخيص مرفق داخل التطبيق."))
    }
}

struct ReleaseNote: Identifiable {
    let version: String
    let changes: [String]
    var id: String { version }

    static let all: [ReleaseNote] = [
        ReleaseNote(
            version: "1.0.0",
            changes: [
                "Shush for Mac and Shush for Windows now share one version number.",
                "The version number shows at the bottom of the menu. Click it to see what changed.",
            ]
        ),
        ReleaseNote(
            version: "0.15.2",
            changes: [
                "Escape while Shush is still transcribing now types nothing.",
                "A stuck speech engine no longer leaves Shush on \u{201C}Transcribing\u{2026}\u{201D}.",
                "Mute While Recording no longer leaves the sound muted after an error, or unmutes sound you muted yourself.",
                "Pasting no longer replaces something you copied in the meantime.",
                "No crash when no microphone is connected, and choosing Default goes back to the default microphone.",
                "Basic cleanup leaves addresses such as google.com as they are.",
                "A link can no longer clear your history without asking.",
                "The downloaded file now has the version number in its name.",
            ]
        ),
        ReleaseNote(
            version: "0.15.1",
            changes: [
                "Arabic: counts of words, days and other things use the right form.",
                "Microphone, timeout and speech errors in the floating bar follow the app's language.",
                "The selection button shows over full-screen apps, and its tooltip is translated.",
                "Transcript times follow the app's language.",
            ]
        ),
        ReleaseNote(
            version: "0.15.0",
            changes: [
                "Your keyboard language shortcut now switches the dictation language too, before or during a recording.",
                "Switching inside Shush, with Space or the language button, moves the keyboard with it.",
            ]
        ),
        ReleaseNote(
            version: "0.14.0",
            changes: [
                "Full Arabic (RTL) interface alongside English, with a live language switch at the bottom of the sidebar and in Settings → General.",
                "Quick Light / Dark theme toggle icon at the bottom of the sidebar, synced across every window, sheet and floating panel.",
                "Collapse / Expand sidebar icon beside the logo for a compact icon-only rail.",
            ]
        ),
        ReleaseNote(
            version: "0.13.2",
            changes: [
                "The floating bar, the rewrite panel and the small notices show over full-screen apps.",
            ]
        ),
        ReleaseNote(
            version: "0.13.1",
            changes: [
                "Arabic: correcting an amount in thousands replaces all of it, and more numbers are understood.",
                "Arabic: saying a time or day doesn't work is no longer taken as a correction.",
                "Arabic: text that opens with an English word reads in the right order.",
                "Dictionary words saved with ال are also found without it.",
                "The streak calendar no longer skips days between pages.",
                "The rewrite panel and the small notices follow Shush's theme.",
                "The floating bar stays quick during long dictations.",
            ]
        ),
        ReleaseNote(
            version: "0.13.0",
            changes: [
                "A new logo and look on every screen, in light and dark.",
                "A much smaller panel for rewriting selected text.",
                "The floating bar shows its messages in Arabic while you dictate Arabic.",
                "Long Arabic dictations are ready much sooner after you release the key.",
            ]
        ),
        ReleaseNote(
            version: "0.12.1",
            changes: [
                "Arabic: dictionary words are matched with attached letters and any alef form.",
                "Arabic: spoken corrections of times, numbers and days are applied.",
            ]
        ),
        ReleaseNote(
            version: "0.12.0",
            changes: [
                "Arabic dictation with live text, on your Mac. The model (33 MB) downloads the first time.",
                "Switch language while dictating: click EN or ع in the floating bar, or tap Space while holding your key.",
            ]
        ),
        ReleaseNote(
            version: "0.11.10",
            changes: [
                "Shush now tells you when a newer version is out, with a Download button in the main window and the menu bar menu.",
            ]
        ),
        ReleaseNote(
            version: "0.11.9",
            changes: [
                "Simpler Settings: choose Fast or Accurate, with the rest on three Advanced pages.",
                "Accurate uses Apple's dictation engine, which listens for your dictionary words. It shows no live text.",
                "More spoken \"sorry\" corrections are applied without AI.",
                "The start of a recording is no longer cut off.",
                "Parakeet is removed. Smart cleanup and Polish are now off unless you turn them on.",
                "Fixed a false \"unsafe\" error when rewriting selected text.",
            ]
        ),
        ReleaseNote(
            version: "0.11.8",
            changes: [
                "Rewrite selected text in five tones, with a preview: from the Services menu or Control + Command + R.",
                "Optional \"Icon on Selected Text\" setting (off by default) shows a Shush button beside a selection.",
                "The rewrite window closes on a click outside it or Escape.",
            ]
        ),
        ReleaseNote(
            version: "0.11.7",
            changes: [
                "New \"Check grammar\" button on a transcript: spelling and grammar checked on your Mac by Harper, with suggested fixes.",
                "Harper is included in the app, so the download is larger.",
            ]
        ),
        ReleaseNote(
            version: "0.11.6",
            changes: [
                "Dictionary words can be \"When it fits\": Apple's on-device model reads the sentence before replacing, so an everyday word is left alone when you mean it.",
                "A notice after such a change offers \"Keep original\".",
            ]
        ),
        ReleaseNote(
            version: "0.11.5",
            changes: [
                "Dictionary words can have several \"Heard as\" spellings and a note, and they are now applied before cleanup.",
                "New \"Fix a word\" button on a transcript: pick one or more misheard words, type the right one, and Shush remembers it.",
                "Smart Cleanup is faster and catches clear self-corrections such as \"Monday, sorry, Tuesday\".",
            ]
        ),
        ReleaseNote(
            version: "0.11.4",
            changes: [
                "Smart Cleanup is stricter about replies: a question you dictate has to come back as a question, otherwise the basic cleanup is used instead of typing an answer.",
                "Basic cleanup no longer leaves a stray comma when a trailing \"um\" or \"uh\" is removed (\"I think so, um\" becomes \"I think so.\").",
                "Basic cleanup keeps a deliberate \"that that\" instead of collapsing it.",
            ]
        ),
        ReleaseNote(
            version: "0.11.3",
            changes: [
                "Smart Cleanup (on-device AI) is now enabled by default, removing pause-induced stray commas and conversational fluff while rephrasing broken sentences cleanly.",
                "Fixed crashes in Accessibility observation/injection and panel dismissal callbacks (`CFGetTypeID` guards and safe main-actor dispatch).",
                "Tightened cleanup guard and fallback rules to preserve genuine phrases and backwards-compatible settings sync.",
                "Increased VAD silence tail (1.5s streaming / 0.6s batch) to reduce mid-sentence comma breaks.",
            ]
        ),
        ReleaseNote(
            version: "0.11.2",
            changes: [
                "Self-correction with \"sorry\": saying \"sorry\" mid-dictation (e.g. \"meet at 3, sorry, 4\") discards the retracted phrase and keeps the correction, while preserving genuine apologies.",
                "More reliable \"Save correction?\" toast: detects 1–2 character edits in fields that already contain text, stays visible for 15 seconds, and pauses auto-dismiss while hovered.",
                "Added this changelog view when clicking the version badge in Settings → About.",
            ]
        ),
        ReleaseNote(
            version: "0.11.1",
            changes: [
                "Waits for a brief typing pause before reading a hand-correction so partial edits aren't misread.",
            ]
        ),
        ReleaseNote(
            version: "0.11.0",
            changes: [
                "Self-healing Google Drive sync and cross-Mac transcript syncing.",
            ]
        ),
        ReleaseNote(
            version: "0.10.0",
            changes: [
                "Added Snippets: spoken cues expand to saved text verbatim.",
            ]
        ),
    ]
}

struct ChangelogSheet: View {
    let currentVersion: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Space.hair) {
                    Text(L.t("Changelog", "سجل التغييرات"))
                        .font(DS.Font.sheetTitle)
                        .foregroundStyle(DS.Color.textPrimary)
                    Text(L.t("Shush v\(currentVersion)", "شُوش v\(currentVersion)"))
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.Color.textTertiary)
                }
                Spacer()
                Button(L.t("Done", "تم")) { dismiss() }
                    .buttonStyle(.shushPrimary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.base) {
                    ForEach(ReleaseNote.all) { note in
                        VStack(alignment: .leading, spacing: DS.Space.snug) {
                            HStack(spacing: DS.Space.snug) {
                                Text("v\(note.version)")
                                    .font(DS.Font.cardTitle)
                                    .foregroundStyle(DS.Color.textPrimary)
                                if note.version == currentVersion {
                                    Text(L.t("Current", "الحالي"))
                                        .font(DS.Font.meta)
                                        .foregroundStyle(DS.Color.primary)
                                        .padding(.horizontal, DS.Space.snug)
                                        .padding(.vertical, DS.Space.hair)
                                        .overlay(Capsule().strokeBorder(DS.Color.primary, lineWidth: DS.Border.hairline))
                                }
                            }

                            VStack(alignment: .leading, spacing: DS.Space.tight) {
                                ForEach(note.changes, id: \.self) { change in
                                    HStack(alignment: .top, spacing: DS.Space.snug) {
                                        Text("•")
                                            .font(DS.Font.body)
                                            .foregroundStyle(DS.Color.textTertiary)
                                        Text(change)
                                            .font(DS.Font.body)
                                            .foregroundStyle(DS.Color.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                        .padding(DS.Space.roomy)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
            }
        }
        .padding(DS.Space.section)
        .frame(width: 480, height: 420)
        .background(DS.Color.surface)
        .shushEnvironment()
    }
}

private struct RowSubtitle: View {
    let text: String
    let isError: Bool
    init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    var body: some View {
        HStack {
            Text(text)
                .font(DS.Font.meta)
                .foregroundStyle(isError ? DS.Color.danger : DS.Color.textTertiary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.roomy)
        .padding(.bottom, DS.Space.base)
        // Sits under its title, inside the row's fixed height.
        .padding(.top, -DS.Space.snug)
    }
}

// MARK: - Small shared pieces

/// A menu's current choice, with the chevron that says it opens.
private struct MenuValue: View {
    let value: String
    init(_ value: String) { self.value = value }

    var body: some View {
        // One `Text`, because a borderless menu keeps only the first view of its label.
        let chevron = Text(Image(systemName: L.isArabic ? "chevron.left" : "chevron.right"))
            .font(.system(size: 10, weight: .semibold))
        Text("\(value) \(chevron)")
            .font(DS.Font.value)
            .foregroundStyle(DS.Color.textSecondary)
    }
}

private struct CardDivider: View {
    var body: some View {
        Rectangle().fill(DS.Color.border).frame(height: DS.Border.hairline)
    }
}

private struct ResetButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Color.textSecondary)
        }
        .buttonStyle(.plain)
        .help(L.t("Reset to default", "إعادة للافتراضي"))
    }
}
