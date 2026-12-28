# Release 0: go / no-go tests

A separate test app for the writing assistant. It doesn't change Shush, and it
saves none of the text you test with.

## Set up (once)

In Terminal:

```sh
cd /Users/tamersolieman/dev/shush
git fetch origin claude/project-thread-8mq1qt
git worktree add ../shush-spike origin/claude/project-thread-8mq1qt
make -C ../shush-spike/Spike
```

This puts the test code in its own folder, `/Users/tamersolieman/dev/shush-spike`,
so your current folder and branch stay as they are.

Then allow **ShushSpike** in System Settings → Privacy & Security → Accessibility.
Quit it from its menu bar icon (a test tube) and reopen it without rebuilding:

```sh
open ~/Library/Caches/ShushSpikeBuild/ShushSpike.app
```

A rebuild can reset that permission. If it does, remove ShushSpike from the list and
allow it again.

Keep Shush running while you test.

## Test 1: apps (A and C)

Start with TextEdit, then Chrome, Gmail, Slack, Notion and Google Docs. In each:

1. Type a sentence in a writing box and select it. A pencil icon appears.
2. Click it, choose **Fix grammar**, then **Replace**. (If the Apple model is not
   available, choose **Test replace**, which turns the text into capitals.)
3. Press ⌘Z.
4. Select one word, click the icon and choose **Underline this**. Scroll, move
   and resize the window.
5. In the test window, tick what worked. For **Formatting kept**, try once on
   text with a bold word.
6. Remove the underline from the menu bar icon.

No icon? Keep the text selected and choose **No icon here: diagnose this field**
from the menu bar icon.

At the end, dictate something with Shush and tick **Dictation still works**.

## Test 2: Harper (B)

Open the **Harper** tab, paste 20 real paragraphs with a blank line between them,
and click **Run Harper test**. Tick every wrong flag, then **Save scores to report**.

## Test 3: rewrite quality

This compares Apple's model with a local one. For the local one, install
[Ollama](https://ollama.com), open it, then run `ollama pull qwen3.5:4b`
(about 4 GB).

Open the **Rewrite quality** tab, paste 20 real sentences, one per line, and run
each model. Tick **Usable without edits** and **Changed a fact** where they apply,
then **Save scores to report**.

## Send the results

On the **Apps** tab click **Copy report** and paste it in the project thread.
The report has app names, yes/no answers and timings, and none of your text.

## Remove it afterwards

```sh
cd /Users/tamersolieman/dev/shush
git worktree remove --force ../shush-spike
rm -rf ~/Library/Caches/ShushSpikeBuild ~/Library/Application\ Support/ShushSpike
```
