# Host-safety budget tests (proxy)

These run under `flutter test` (no device, no engine raster) and are a **proxy** for the
real budgets (≤1 ms/frame idle, ≤2 MB, zero network at start-up), which CI also measures on an
Android emulator.

What they prove deterministically:
- zero HTTP clients created while the wrapped app starts and idles;
- zero platform-channel messages beyond what the bare app sends, with the real channels on a
  host without an accelerometer;
- the SDK's native layer (recorded through a fake) is never called before the first frame has
  been produced; afterwards exactly one shake subscription and nothing else (debug build, shake
  `auto`), and nothing at all with shake `off` (changed in M1 slice 3: a shake listener has to
  stay subscribed while the app is idle);
- no frames scheduled while idle (an idle SDK costs no frame time);
- no timers left pending (so host apps' own widget tests are not affected);
- the wrapper adds at most two elements: `Quoit` and a `Stack` that keeps the host app at a
  fixed position, so opening the reporter never remounts it.

What they do **not** prove: real frame times, raster cost or memory on a device. Those need a
profile-mode `integration_test` on an emulator/device, planned for M1 (see the plan's M1 outline).
The rebuild-time comparison below is a loose sanity check only.
