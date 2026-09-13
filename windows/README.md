# Shush for Windows

Native Windows push-to-talk dictation app — C# port of the macOS
[Shush](https://github.com/tamersolieman/shush) app. Hold a key, talk, release — the text
lands wherever your cursor is, transcribed entirely on-device via Whisper.

See `.claude/plans` (or ask the assistant) for the full phased porting plan. Status:

- ✅ **Phase 2 — Dictionary** (`Shush.Dictionary`): complete, tested against
  `shared/dictionary-test-vectors.json`, the same behavioral contract the macOS Swift
  implementation runs.
- ✅ **Phase 1 — Core dictation loop** (`Shush.Core`): hotkey hook, audio capture, Whisper +
  Windows Speech engines, text injection, dictation state machine, settings/dictionary/run-log
  persistence. Compiles clean (verified via `EnableWindowsTargeting` — see below) but **not
  runnable or test-executable on macOS**: it depends on WPF/WinForms/WASAPI/UI-Automation,
  none of which have a macOS runtime. Needs a real Windows machine to actually exercise.
- ⬜ **Phase 3 — WinUI 3 shell**, **Phase 4 — formatting/translation**, **Phase 5 — remaining
  parity features**, **Phase 6 — Drive sync**: not started.

## Repo layout

- `Shush.Dictionary` / `Shush.Dictionary.Tests` — platform-independent dictionary correction
  logic (net8.0, builds and runs its tests on any OS).
- `Shush.Core` / `Shush.Core.Tests` — the Windows-only core (net8.0-windows10.0.19041.0).
  Builds on macOS via `EnableWindowsTargeting` (compile-time reference assemblies only); its
  tests require the Windows Desktop runtime and can only *execute* on Windows.
- `Shush.App` — not yet created; the WinUI 3 shell (Phase 3) goes here.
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
