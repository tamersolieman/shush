# Shush

Shush (**شُوش**) is a native macOS dictation and writing app built around one idea: talking — and tightening up what you've written — should be as fast as typing, anywhere on your Mac. Hold a key, speak, let go, and your words appear right where your cursor already is. Select any text in another app and rewrite it in place with a shortcut or a click. No dedicated window to switch into, no cloud round-trip. It runs quietly in the menu bar, and everything happens on your own machine.

A Windows version is being built in [`windows/`](windows/README.md). It does not have all of these features yet.

## The experience

Press and hold your chosen key (or tap it once, if you'd rather toggle recording on and off) from inside any app — Mail, Slack, a code editor, a terminal, a browser form. A compact floating bar appears on whichever screen you're working on to show you're being heard. Let go, and a fraction of a second later your words are typed where you were working.

When you already have text on screen and want to clean it up or change its tone, select it and press **Control + Command + R** (or pick **Rewrite with Shush** from the right-click **Services** menu) to preview and replace it without leaving the app.

Shush stays out of the way between uses. Closing its window doesn't quit the app — it keeps living in the menu bar, ready for the next hold of the key, and can launch automatically when you log in.

## Features

### Dictation, your way

- **Fast and Accurate presets** — the **Simple** settings page comes down to one choice, both averaging **~0.2 s** after you release the key:
  - **Fast** streams live words as you speak with Apple's on-device transcriber and tidies them with instant rule-based cleanup.
  - **Accurate** uses Apple's on-device dictation engine, which listens specifically for your personal dictionary words, and checks ambiguous *"When it fits"* entries against the sentence.
  - Tweaking individual controls in **Advanced** (**General**, **Dictation**, **Writing**) switches to **Custom**, with a one-click button back to your last preset.
- **Push-to-talk or toggle mode** — hold to record and release to stop, or press once to start and again to finish. You can also start and stop a recording directly from the **Transcripts** page.
- **Any key you like as the shortcut** — press the key or combination you want and Shush learns it on the spot.
- **Cancel mid-sentence** — press **Escape** or click **×** on the floating bar and nothing gets typed.
- **Fine audio control** — choose a specific microphone, mute your Mac's speakers while recording so Shush doesn't pick up whatever's playing, toggle start/stop audio cues, **Skip Silence** (voice activity detection that filters dead air without clipping the start of your speech, and ignores room-noise hallucinations), and strip filler words like *"um"* and *"uh"*.

### Speech recognition and live Arabic switching

Three engines selectable in **Settings → Dictation**, plus live **Arabic** dictation you can toggle mid-sentence from the floating bar:

- **Apple (streaming)** — starts immediately, shows your words live as you speak, no download required.
- **Apple (hears your dictionary)** — Apple's on-device dictation engine, biased toward your dictionary vocabulary and choosing the recognition candidate that matches the most dictionary terms (no live text while speaking).
- **Arabic (TinyASR)** — Shush follows your Mac's keyboard language, so the input source shortcut you already use switches dictation too, before or during a recording. You can also click **EN / ع** in the floating bar or tap **Space** while holding your dictation key, which switches the keyboard with it. TinyASR streams Arabic right-to-left as you speak (with Arabic status messages in the bar), hears what you already said from the start of the hold so nothing is lost, and runs a second, higher-accuracy pass in the background while you speak so even long Arabic dictations are ready quickly on release. Its 33 MB model downloads automatically on first use while English keeps working, and without an Arabic keyboard your next dictation starts in whichever language you used last.
- **Cohere Transcribe (batch)** — on-device multilingual recognition beyond English, covering 14 languages (Arabic, French, German, Spanish, Italian, Portuguese, Dutch, Polish, Greek, Japanese, Chinese, Vietnamese, Korean, and English) and resolving when you release the key.
- **On-device translation** — with a specific spoken language selected, Shush can translate non-English dictations into English locally before typing them.

### Writing, cleanup, self-corrections, and grammar

- **Rewrite selected text anywhere** — select up to 500 words in any app and press **Control + Command + R**, use **Rewrite with Shush** in the Services / right-click menu, or enable **Icon on Selected Text** (Settings → Writing, off by default) to show a small Shush button beside mouse selections in editable fields (automatically skipping terminals, code editors, and password fields). A compact floating panel previews five tones — **Fix** (grammar, spelling, and punctuation only), **Rephrase**, **Enhance**, **Friendly**, and **Formal** — powered by Apple's on-device model and aware of your dictionary spellings. New words are underlined so every edit is easy to spot; click **Replace**, **Copy**, or press **Escape** / click outside to close. Nothing leaves your Mac and nothing is logged.
- **Spoken self-corrections** — change your mind mid-sentence (*"Monday, sorry, Tuesday"*, *"at 3 pm, no wait, 4"*, *"the marketing team, I mean, the sales team"*, or swapping two names from your dictionary like *"Ahmed, sorry, Ali"*) and Shush drops what you took back while leaving genuine apologies untouched. Works deterministically without AI cleanup, and works in **Arabic** too for numbers, amounts, times, and days after cues like `قصدي`, `لأ`, `آسف`, or `معلش` (e.g., `الساعة 3، قصدي الساعة 4`).
- **Basic cleanup, Smart (AI) cleanup, and Polish Writing** — **Basic** rule-based cleanup tidies punctuation, spacing, stutters, and trailing filler commas instantaneously (used by both Fast and Accurate). In Advanced Settings, you can switch cleanup to **Smart (AI)** using Apple's on-device model, and turn on **Polish Writing** to repair grammar, split run-on sentences, and tighten phrasing while keeping your dictionary spellings — protected by a strict guard that rejects invented content words or answer-style replies (a dictated question must come back as a question, or Shush falls back cleanly to Basic cleanup).
- **On-device grammar check on transcripts** — click **Check grammar** on any transcript card to run **Harper** (Apache 2.0, bundled inside the app) locally on your Mac, accepting your personal dictionary words so custom names aren't flagged. Apply suggested fixes in one click and save or copy the result.

### A dictionary that understands context, plus snippets

- **A personal dictionary with multiple mishearings and notes** — teach Shush the names and jargon it gets wrong, group several **"Heard as"** spellings under one word, add an optional **Note** explaining what the term means (e.g., *"our AI coding tool"*), see live false-positive warnings as you type, or reveal `dictionary.txt` directly. Your dictionary biases speech engines up front and runs deterministic whole-word and glued-word passes before and after cleanup — including **Arabic-aware matching** across any alef form (`ا`, `أ`, `إ`, `آ`) and attached prefixes (`ال`, `و`, `ف`, `ب`, `ك`, `ل`, `لل`, including onto Latin words like `الـJira`).
- **"When it fits" context checking** — when a mishearing is also an ordinary everyday word (like *"boss"* vs. *"BAUS"*, preselected automatically for common English words), **Check Words in Context** asks Apple's on-device model to read the surrounding sentence (and your word's note) before replacing, leaving the everyday word alone when you meant it. Whenever a *"When it fits"* change is made, a small notice offers **Keep original** to undo it in one click.
- **Fix a word from Transcripts** — click **Fix a word** on any transcript card, click the misheard word (or click two words to pick a phrase), type what you meant, and Shush fixes the transcript and saves the dictionary rule together.
- **Learn from your own corrections** (opt-in) — fix a word by hand right after Shush types it (Shush waits briefly for your typing to pause) and a toast just above the field offers to remember that correction for next time.
- **Snippets** — say a short cue like *"my calendly"* and Shush types the full saved text verbatim, whether that's a link, a signature, or an intro email. A snippet fires only when the cue is everything you said, so it never rewrites an ordinary sentence. Add them in the app, import/export JSON (`[{"cue": "my calendly", "text": "calendly.com/you"}]`), and use the Markdown formatting bar (bold, italic, bullets, numbers, link) for apps like Slack, Notion, GitHub, and Claude.

### Transcripts and a dashboard for your habits

- **Searchable Transcripts** — browse, search, copy, delete, check grammar, or fix misheard words across your history (with right-to-left rendering for Arabic). Choose how many entries to keep and when old ones auto-delete; only text is stored, never audio.
- **Usage Dashboard** — five color-coded KPI cards (total words, words per minute, total time, day streak, and correction rate), alongside your monthly word trend, top apps you dictate into, correction accuracy, busiest weekday, and a pageable streak calendar. Lifetime stats keep counting even after old transcripts expire, and merge across every synced Mac.

### Sync across your Macs

Sign in with Google and Shush keeps your settings, personal dictionary, snippets, transcript history, and lifetime stats in step across every Mac you use, stored privately in an app-only folder in your own Google Drive — nothing shared, nothing third-party (while machine-local choices like your microphone, Polish Writing, Check Words in Context, Icon on Selected Text, and the local Arabic toggle stay per-Mac). Dictionary and snippet edits made offline on two Macs merge rather than overwrite each other, transcripts from every Mac appear together (deleting one on the Mac that recorded it removes it everywhere; deleting another Mac's transcript hides it locally), and usage stats add up cleanly across machines. Failed or offline edits stay queued and reconcile automatically on launch, wake, reconnect, app activation, and every few minutes — and if Google expires a session, Account tells you clearly and offers **Reconnect** instead of signing out silently.

### Built to stay out of your way

- A collapsible sidebar (**Control + Command + S**) takes you between **Dashboard**, **Transcripts**, **Dictionary**, **Snippets**, and **Settings** — organized into **Simple** (**Fast** or **Accurate**) plus three **Advanced** pages (**General**, **Dictation**, **Writing**), also reachable via **⌘,**.
- Redesigned end-to-end with the two-tone **Shush / شُوش** mark, **Tajawal** typography, and a unified light/dark/system theme across every window, sheet, floating dictation bar, rewrite panel, and toast notice.
- An **English or Arabic (right-to-left) interface**, switched live from the bottom of the sidebar or in **Settings → General**, next to a Light / Dark toggle.
- Lives in the menu bar with quick links to open Shush, jump to Settings, download a newly published update, or quit — plus an in-app **Changelog** when you click the version number in **Settings → General → About**.

## Getting started

Shush needs **Accessibility** and **Microphone** permission to type into other apps and hear you (**System Settings → Privacy & Security**) — it prompts for both the first time it needs them.

- **macOS 26 or later**
- **Apple Silicon**
- **Apple Intelligence** (optional — used for on-device Smart cleanup, Polish Writing, *"When it fits"* context checks, and selected-text Rewriting; dictation, Arabic TinyASR, Cohere Transcribe, Basic cleanup, spoken self-corrections, dictionary rules, snippets, and Harper grammar checks all work without it)

Building from source requires **Rust 1.85 or later** (to compile the pinned TinyASR Arabic speech library; bundling the `.app` also fetches and checksum-verifies the bundled Harper binary).

```sh
make install                        # build, sign, and install to /Applications
make run                            # build, sign, and run from a staging folder
make test                           # build TinyASR and run the Swift test suite
make release CONFIG=release         # build a signed release DMG and update versions/
```

## Download

[![Download for macOS](docs/download-macos.svg)](https://github.com/tamersolieman/shush/raw/main/versions/Shush-1.0.0.dmg)
[![Download for Windows](docs/download-windows.svg)](https://github.com/tamersolieman/shush/releases/tag/windows-latest)

`make release CONFIG=release` publishes the latest signed DMG to `versions/Shush-<version>.dmg`, points the download button at it, and keeps an identical copy at `versions/Shush.dmg` for installed apps.

At launch and once a day, Shush reads [`latest.json`](https://tamersolieman.com/apps/shush/latest.json) on its website and, when a newer version is out, shows a **Download** button. The website copies installers from this repository's GitHub releases, so publish a GitHub release for each Mac version. Nothing is installed automatically, and the check sends no dictation data.

`make release` also writes the version number to `versions/latest.txt`, which versions 1.0.0 and older read. Commit it with the DMG while those copies are still in use.

**Windows (early test build):** 64-bit Windows 10 or 11, with the [Microsoft Visual C++ Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe). Download `Shush-Setup-<version>.exe` from that page and run it to install. It is not signed, so Windows warns before running it, and Smart App Control blocks it while that setting is on. It does not have all the Mac features yet. See [`windows/`](windows/README.md).

**Mac:** Apple Silicon · macOS 26 or later. To build and install from source instead, see [Getting started](#getting-started) above.
