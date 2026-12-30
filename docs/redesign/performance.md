# Performance

MacBook with Apple M1, 8 GB, macOS 27.4. Measured 30 Dec 2026. Only numbers were read from
the run log, never transcript text.

## Before the redesign

| What | Value | How |
| --- | --- | --- |
| Key release to text ready, English (Apple, streaming) | median 0.23 s, 90th percentile 0.43 s (17 runs) | `processSeconds` in the run log, app 0.12.0 |
| Key release to text ready, Arabic (TinyASR) | median 0.14 s, 90th percentile 0.31 s (13 runs) | same |
| Idle memory | 156 MB | `footprint` on the running 0.12.0 |
| Idle CPU | about 0.25% of one core | CPU time used over 60 s, `ps -o time` |
| Open the main window on the Dashboard | 114 ms | `ScreenBenchmarkTests`, debug build, made-up data, median of 10, window never shown |
| Save an edit to a transcript (200 in history) | 4.4 ms | same, median of 15 |
| Rewrite the history page at launch | 2.5 ms | same (fonts add about 0.6 ms in the app) |
| App bundle, release build of 0.12.1 | 87,040 KB (program 22,188 KB) | `du -sk` |
| App launch time | not measured | it needs Shush to be quit and reopened |

## After the redesign

| What | Before | After |
| --- | --- | --- |
| Open the main window on the Dashboard | 114 ms (one run) | 85 to 103 ms (six runs) |
| Save an edit to a transcript | 4.4 ms | 4.3 to 5.6 ms |
| Rewrite the history page at launch | 2.5 ms | 2.4 to 3.1 ms |
| App bundle, release build | 87,040 KB | 84,872 KB |
| Program inside the bundle | 22,188 KB | 22,236 KB |
| Key release to text ready | 0.23 s English, 0.14 s Arabic | not measured; that code did not change |
| Idle memory and CPU | 156 MB, about 0.25% | see the last table |
| App launch time | not measured | see the last table |

The single "before" window timing is too few to claim a speed-up; read it as no slower.

What changed for speed:

- The floating bar is a solid pill, so it no longer blurs what is behind it while you speak.
  This should cost the graphics chip less; it was not measured.
- The logo is read from disk once instead of on every redraw.
- The Dashboard works out the streak once per redraw instead of several times.

To repeat the timings and draw every screen with made-up data:

```bash
SHUSH_BENCH=1 SHUSH_SHOTS=/tmp/shush-shots CFFIXED_USER_HOME=$(mktemp -d) make test
```

## The new build running on the Mac

Installed over the old app on 30 Dec 2026 (branch at 212cad6). The machine was busy while
measuring (load average 6 to 16), so treat small differences as noise.

| What | Old app, 0.12.0 | New build |
| --- | --- | --- |
| Launch, six runs | 221, 232, 327, 700, 782, 794 ms | 220, 276, 732, 787, 1082 ms, plus 3302 ms on the very first run |
| Idle CPU | about 0.25% of a core | 0.3 to 0.7% of a core |
| Memory, just launched | not measured | 63 MB |
| Memory, after dictating | 156 MB | 164 MB |
| Key release to text ready, English, 12 to 30 s of speech | 0.40 s median (4 runs, 0.16 to 0.47) | 0.38 and 0.27 s (2 runs) |
| The same, Arabic | 0.28 s median (2 runs, 0.25 to 0.31) | 0.48 s (1 run) |

Neither launch time nor dictation speed shows a clear difference; there are too few runs.
The redesign did not change the dictation code.

How: launch is from asking macOS to open the app until it reports it has finished launching,
with the app quit between runs. CPU is the process's CPU time over a quiet 60 s; memory is
`footprint`. Dictation times are `processSeconds` from the run log, numbers only.

## Arabic: the second pass now runs while you speak

Before, the accurate second pass started when the key was released, so the wait grew with the
length of the dictation. Now it is fed while you speak and only the end is left.

| Speech (synthetic voice) | Release to text, before | After |
| --- | --- | --- |
| 5 s | 0.07 to 0.13 s | 0.07 to 0.12 s (one first run 0.63 s) |
| 17 s | 0.26 to 0.40 s | 0.22 to 0.28 s |
| 48 s | 0.79 to 2.38 s | 0.13 to 0.19 s |

The text was the same as before for all three. Each live step, fed at the speed of speech, took
about as long as before (7 ms median on the longest file, 95th percentile about 0.1 s in both).
Short dictations are not faster. The extra work happens while you speak; battery and heat were
not measured. Measured in debug test builds on the Mac above, with other work running.

To repeat: put WAV files (16 kHz mono float) in a folder and run
`SHUSH_ARABIC_AUDIO=<folder> SHUSH_ARABIC_REALTIME=1 swift test --filter TinyASREngineTests`.

Launch time, memory and English dictation have not been improved. The Arabic model accounts
for most of the memory after an Arabic dictation; freeing it when idle would save it but make
the next Arabic dictation wait while it loads again.
