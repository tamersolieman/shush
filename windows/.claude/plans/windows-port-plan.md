# Windows port — Phases 3-6 scope

Reverse-engineered from the macOS [shush](https://github.com/tamersolieman/shush) repo's
source tree, since the original phased plan (referenced by the README as `.claude/plans`)
lived only on the original dev machine and was never committed to either repo. This
supersedes that pointer — this file is the plan going forward.

Phases 1 (Core dictation loop) and 2 (Dictionary) are done — see `Shush.Core` and
`Shush.Dictionary`. What follows is Phases 3-6, grounded in a file-by-file diff against
`Sources/Shush/` in the macOS repo.

A few `Settings` fields (`CompareMode`, `TranslateToEnglish`, `RemoveFillerWords`,
`MicrophoneDeviceId`, `LearnFromCorrectionsEnabled`) already exist in
`Shush.Core/Support/Settings.cs` as forward-looking scaffolding. Nothing reads or acts on
most of them yet — each is called out below under the phase that wires it up.

## Sequencing note

Strict 3 → 4 → 5 → 6 order is wrong in one place: Phase 3's StatsDashboard and
CorrectionToast panels depend on Phase 5's LifetimeStats and CorrectionWatcher ports. Build
Phase 3's shell and Settings cards first against existing Core (no dependency), stub the
two dashboard/toast panels, then backfill once Phase 5 lands.

## Phase 3 — WinUI 3 shell (`Shush.App`, doesn't exist yet)

Port from `Sources/Shush/UI/` (~2,000 lines of SwiftUI across 10 files):

- `MainWindow.swift` (317 lines) → sidebar nav shell: Dashboard / Transcripts / Dictionary /
  Settings
- `DesignSystem.swift` (150 lines) → color/type/spacing/radius tokens, light/dark support
  (`Settings.Appearance` already exists)
- `SettingsWindow.swift` (706 lines) → collapsible setting-section cards wired to the
  already-defined `Settings` properties
- `HUDPanel.swift` / `HUDView.swift` (195 lines) → the floating recording indicator
- `DictionaryPanel.swift` (270 lines) → editor UI over the already-ported `DictionaryStore`
- `CorrectionToastPanel.swift` / `CorrectionToastView.swift` (170 lines) → **stub until
  Phase 5** (needs `CorrectionWatcher`)
- `StatsDashboard.swift` / `DashboardHTML.swift` (897 lines) → **stub until Phase 5** (needs
  `LifetimeStats`)

## Phase 4 — Formatting/translation (`Sources/Shush/Formatting/`, ~310 lines, no Windows equivalent)

- `TextFormatter.swift` → `RuleBasedFormatter`: filler-word stripping, spoken punctuation
  ("new paragraph" → `\n\n`), capitalization, terminal punctuation. This is what
  `Settings.RemoveFillerWords` is currently a no-op stub for.
- `FoundationModelFormatter.swift` (197 lines) → LLM-backed cleanup via Apple's on-device
  Foundation Models. **Open question**: no direct Windows analog — options are Windows'
  Phi Silica / on-device AI APIs (Copilot+ PCs only) or shipping rule-based only.
- `Translator.swift` → uses Apple's `Translation` framework, gated on a specific
  (non-"auto") source language. **Open question**: no equivalent first-party on-device
  Windows API as accessible; likely needs `Microsoft.Windows.AI` on Copilot+ hardware or a
  documented fallback for other machines.

## Phase 5 — Remaining parity features (scattered gaps)

- `MicrophoneDevices.swift` → WASAPI device enumeration/selection (`Settings.MicrophoneDeviceId`
  exists, nothing populates or resolves it)
- `CorrectionWatcher.swift` → post-injection watch-and-learn via UI Automation
  (`Settings.LearnFromCorrectionsEnabled` exists, unused)
- ✅ `KeyRecorder.swift` → ported as `Shush.Core/Core/KeyRecorder.cs`, wired into the Settings
  page's Transcribe Shortcut row (click to rebind, live-reloads the hotkey, no restart
  needed). Note: Fn cannot be captured on Windows — it's intercepted by the keyboard's
  embedded controller before reaching the OS on virtually all non-Apple hardware, unlike
  macOS's dedicated `kVK_Function`/`flagsChanged` event — so unlike the Mac version, Fn is not
  offered as an option here; any other key/modifier (including Right/Left Alt/Ctrl/Shift,
  function keys, letters) works.
- `ParakeetEngine.swift` / `CohereEngine.swift` → second/third transcription engines; Cohere
  is the only one covering Arabic + 12 other languages. Windows currently has only Whisper +
  WindowsSpeech.
- Engine comparison mode (`Settings.CompareMode` exists, unused) — run all engines, show
  side by side, no injection
- `LifetimeStats.swift` (100 lines) → WPM/fixes/word-count aggregation feeding the Phase 3
  dashboard
- `Permissions.swift` → Windows has no Accessibility/Microphone TCC equivalent, but likely
  needs an analog for mic permission + UI Automation capability checks

## Phase 6 — Drive sync (`Sources/Shush/Sync/`, ~730 lines, no Windows equivalent)

- `GoogleAuthService.swift` (211 lines) → hand-rolled OAuth2 PKCE, no SDK dependency —
  portable almost as-is since it already uses a loopback redirect
  (`http://127.0.0.1:<port>`, RFC 8252) rather than a custom URL scheme
- `LoopbackRedirectServer.swift` → trivial port to `HttpListener`
- `KeychainStore.swift` (45 lines) → swap for Windows Credential Locker
  (`Windows.Security.Credentials.PasswordVault`)
- `DriveClient.swift` (164 lines) → REST calls against Drive's `appDataFolder`, no Google
  SDK — should port near-verbatim
- `SyncEngine.swift` (132 lines) → debounced push (3s) + periodic pull (10min)
  orchestration for Settings/Dictionary/LifetimeStats
- `SyncPayloads.swift`, `DeviceID.swift` → wire formats and per-device identity for the
  additive stats-merge logic
