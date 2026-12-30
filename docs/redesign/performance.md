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
| Idle memory and CPU | 156 MB, about 0.25% | not measured; needs the new build to be running |
| App launch time | not measured | not measured |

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
