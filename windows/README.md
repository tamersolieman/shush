# Shush for Windows

Native Windows push-to-talk dictation app — C# port of the macOS
[Shush](https://github.com/tamersolieman/shush) app. Hold a key, talk, release — the text
lands wherever your cursor is, transcribed entirely on-device via Whisper.

It lives in the same repository as the macOS app (the repository root). Status:

- ✅ **Phase 1 — Core dictation loop** (`Shush.Core`): hotkey hook, audio capture, Whisper +
  Windows Speech engines, text injection, dictation state machine, settings/dictionary/run-log
  persistence. Verified running on real Windows hardware (all tests pass).
- ✅ **Phase 2 — Dictionary** (`Shush.Dictionary`): complete, tested against
  `shared/dictionary-test-vectors.json`, the same behavioral contract the macOS Swift
  implementation runs.
- ✅ **Phase 3 — WinUI 3 shell** (`Shush.App`): all four screens built — Settings (every
  `Settings.cs` property wired to a control), Dictionary (search/add/edit/delete, live-synced
  to `DictionaryStore`), Transcripts (search/copy/delete, plus the Record button), and
  Dashboard (KPI strip, monthly trend, per-app usage, streak calendar). The dictation pipeline
  is wired into the app's lifecycle (global hotkey, floating non-activating HUD indicator,
  click-to-rebind hotkey capture). A handful of toggles exist in Settings with no backend yet
  (`TranslateToEnglish`, `RemoveFillerWords`, `LearnFromCorrectionsEnabled` — Phase 4/5), and
  the Account/Drive-sync section is stubbed (Phase 6).
- ⬜ **Phase 4 — formatting/translation**, **Phase 5 — remaining parity features (mic
  selection, correction-learning, Parakeet/Cohere engines)**, **Phase 6 — Drive sync**: not
  started.

## Repo layout

- `Shush.Dictionary` / `Shush.Dictionary.Tests` — platform-independent dictionary correction
  logic (net8.0, builds and runs its tests on any OS).
- `Shush.Core` / `Shush.Core.Tests` — the Windows-only core (net8.0-windows10.0.19041.0).
  Builds on macOS via `EnableWindowsTargeting` (compile-time reference assemblies only); its
  tests require the Windows Desktop runtime and can only *execute* on Windows.
- `Shush.App` — the WinUI 3 shell (Phase 3): `Pages/` for the four screens, `Themes/DesignSystem.xaml`
  for all color/type/spacing tokens, `HudWindow` for the floating recording indicator.
- `../shared/dictionary-test-vectors.json` — the cross-platform contract, also run by the macOS
  Swift tests. Change it there once, for both apps.

## Building on Windows

Run these from the `windows/` folder.

Requires: Visual Studio 2022 (or the .NET 8 SDK + Windows App SDK workload),
`dotnet workload install winui` or the Windows App SDK extension.

```sh
dotnet restore Shush.slnx
dotnet build Shush.slnx
dotnet test Shush.Dictionary.Tests Shush.Core.Tests
```

The Whisper model downloads on first run to `%LOCALAPPDATA%\Shush\Models\`. Settings,
dictionary, and run history live under `%LOCALAPPDATA%\Shush\`.

## Building on macOS (dev-only, compile-check only)

```sh
dotnet build Shush.slnx        # full solution, including Shush.Core, compiles clean
dotnet test Shush.Dictionary.Tests   # actually runs — pure logic, no Windows dependency
dotnet test Shush.Core.Tests         # builds but FAILS TO RUN — no WindowsDesktop.App runtime on macOS
```

## Builds from GitHub

Every change under `windows/` or `shared/` is built and tested on a Windows machine by
`.github/workflows/windows.yml`. The run installs the app, opens every screen, and keeps `Shush-Setup.exe` as a download.
The app is not signed yet, so Windows Smart App Control blocks it while that setting is on.
Whisper needs the Microsoft Visual C++ Redistributable (x64) installed.
