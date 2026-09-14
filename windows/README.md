# Shush for Windows

Native Windows push-to-talk dictation app — C# port of the macOS
[Shush](https://github.com/tamersolieman/shush) app. Hold a key, talk, release — the text
lands wherever your cursor is, transcribed entirely on-device via Whisper.

See `.claude/plans/windows-port-plan.md` for the full phased porting plan. Status:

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
  is wired into the app's lifecycle (global hotkey, floating non-activating HUD indicator).
  A handful of toggles exist in Settings with no backend yet (`CompareMode`,
  `TranslateToEnglish`, `RemoveFillerWords`, `LearnFromCorrectionsEnabled` — Phase 4/5), and
  hotkey rebinding + the Account/Drive-sync section are stubbed (Phase 5/6).
- ⬜ **Phase 4 — formatting/translation**, **Phase 5 — remaining parity features (mic
  selection, correction-learning, hotkey rebinding UI, Parakeet/Cohere engines)**,
  **Phase 6 — Drive sync**: not started.

See `CLAUDE.md` for this machine's dev-environment setup notes (toolchain, the Smart App
Control code-signing workaround needed to actually launch/test the app, and a missing native
dependency it needed installed).

## Repo layout

- `Shush.Dictionary` / `Shush.Dictionary.Tests` — platform-independent dictionary correction
  logic (net8.0, builds and runs its tests on any OS).
- `Shush.Core` / `Shush.Core.Tests` — the Windows-only core (net8.0-windows10.0.19041.0).
  Builds on macOS via `EnableWindowsTargeting` (compile-time reference assemblies only); its
  tests require the Windows Desktop runtime and can only *execute* on Windows.
- `Shush.App` — the WinUI 3 shell (Phase 3): `Pages/` for the four screens, `Themes/DesignSystem.xaml`
  for all color/type/spacing tokens, `HudWindow` for the floating recording indicator.
- `shared/dictionary-test-vectors.json` — the cross-platform contract also used by the macOS
  repo's Swift tests. Never edit divergently on one side only.
- `reference-macos/` — a read-only clone of the original macOS app, gitignored, kept for
  porting reference. Its own `.git` still points at the original `shush` repo/remote.

## Building on Windows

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
