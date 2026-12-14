## 0.1.0-dev.3

* Documentation: the README covers logs (`Quoit.runZoned`), masking, theming, every option and a
  troubleshooting section (for example: release builds need an `https://` endpoint); the example
  app and its README now explain each option and what to try.
* Reports now say whether network capture was on, and the dashboard explains why a report
  has no network requests (off in the app, off for the project, or on with none recorded), with
  how to fix it. Capture is still off by default; the README has a new "Network requests" section.
* The reporter was redesigned: a neutral, polished look in light and dark that
  fits every screen from a 320-point phone to a tablet (two panes on wide
  screens) and large text sizes, with a clearer saved screen. Match it to your
  brand with `QuoitOptions(theme: QuoitTheme(accent: ..., cornerRadius: ...))`;
  the accent is adjusted if needed so text on it stays readable. The "Is this
  fixed?" card and pill match, and the card scrolls on small screens at large
  text sizes instead of overflowing.
* When the app's team switches reporting off in the dashboard, a shake (or
  `Quoit.show()`) shows "Reporting is paused for this app." instead of doing
  nothing. Nothing is captured or sent while paused; a release switched off
  for everyone still stays completely silent.
* Fix: tapping the description field on a phone closed the keyboard at once.
* The "Privacy policy" link lines up with the text above it.
* Needs `quoit_contracts` 0.1.0-dev.3.

## 0.1.0-dev.2

* Public wording in comments and the iOS and macOS privacy manifests.
* `QuoitNavigatorObserver()` is documented.
* The source is on GitHub: https://github.com/quoit-dev/quoit-flutter.

## 0.1.0-dev.1

* Developer preview: the first public version of the Quoit Flutter SDK, for
  evaluation. Report with a shake or a button; screenshots masked and logs and
  network calls redacted on the device; reports queued offline and uploaded
  when there is a connection; "Is this fixed?" asked on the reporter's own
  device when a fix is delivered. Not for production apps yet.

## Before the first public version

* "Is this fixed?" no longer stands between the tester and the fix: **Try it
  first** shrinks the card to a small, draggable "Is it fixed?" pill, so the
  app is fully usable while they try it; tapping the pill brings the question
  back. The pill stays until they answer, also after a restart, or until the
  fix stops waiting for an answer.
* **Later** puts a prompt away until the next launch, or until the app comes
  back after 30 minutes away (was: one day). The SDK also checks for a fix
  when the app returns after 30 minutes away, not only at launch, once the
  remote config has refreshed; a prompt still shown is updated or removed.
* The question no longer says the running build contains the fix.
* The SDK's own install id header is redacted like a credential if it ever
  appears in captured network traffic (rules `builtin-4`).
* The card is labelled "Test feedback", without a product name: testers see
  the app they are testing, not a third-party brand.
* An answer is dropped only when the server refuses it (400, 404, 413, 415,
  422); a redirect, a proxy's 407 or a login page keeps it for a later try.
  An answer that could not be sent for 8 days is dropped and the tester is
  asked again while the fix still waits.
* The pill no longer needs the Material icon font, is read once by screen
  readers, and shrinks to its mark where its label does not fit.
* Extra redaction names set for the app in the dashboard (Settings, Apps,
  Extra redaction) are applied on the device, on top of the built-in rules
  and `QuoitOptions.redaction`, once the app refreshes its settings. They
  can only add redaction, never remove it.
* The description field asks testers not to include passwords or personal
  details ("What you expected and what happened. No passwords or personal
  details, please.").
* The reporter tells testers what a report contains and who gets it: "Sent to
  the app's developers with this screenshot, recent app logs and device
  details" (with network requests when `captureNetwork` is on). The new
  `QuoitOptions.privacyPolicyUrl` (https only) adds a link to the app's
  privacy policy. The line hides while the tester types.
* The SDK reports its own failures to Quoit (ADR-0015), so problems in
  the SDK itself are found and fixed: where it failed and how often (for
  example "upload: network error, 3 times"), with the SDK version, platform
  and build mode. Never error messages, stack traces, type names, the install
  ID or anything from the app. Reports carry the failures of the run they
  were made in; when repeated errors switch the SDK off, one short note is
  sent on a later launch, after the start-up delay. Apps switch it off in the
  dashboard (Settings, Apps, "Diagnostics").
* A release Quoit switches off for every app (a serious problem in that
  version) behaves as switched off, and debug builds print why.
* Fixed on iOS: the keyboard could not be closed while writing the
  description. Tapping outside the field closes it again, and a Done button
  in the field does too. The empty field is filled and shows a hint, so it is
  easier to find.
* "Is this fixed?" (ADR-0014): when a fix for one of the tester's reports is
  ready, a card at the bottom of the screen asks the tester to try it again and
  say whether it works (Fixed and Still broken, with the same weight so neither
  is suggested; an optional note; or Later), or first offers the new build
  if it comes as a download link. The note is redacted on the device, and an
  answer made offline is sent on a later launch. Only installs that reported in
  the last 60 days ask the server, once per launch after the first frame.
  `QuoitOptions(verification: false)` turns it off. Reports made with earlier
  SDK versions are not asked about.
* `Quoit(fixInstaller:)` and `QuoitFixInstaller`: fixes delivered as code
  push patches (the `quoit_shorebird` package) are installed from the
  report's own track, then the tester restarts and is asked.
* Reports name the app screen (for example `CheckoutPage` or
  `ConfirmDialog`) without any setup, and the widget path starts there. The
  path now comes from Flutter's hit test: before, a `Scaffold` drawer made
  every path end in `DrawerController > Align`.
* Reports include the tester's last 30 taps before the report: the control
  tapped, its label and the screen. Never typed text or masked areas; digits
  and very short labels (keypads) are left out.
* `Quoit.runZoned`: wrap `main` in it and reports include `print()` output
  (each line once, redacted on the device). `dart:developer` `log()` is not
  captured.
* `QuoitOptions.shakeSensitivity`: `low` for phones where quick movements
  open the reporter, `high` for a lighter shake. `normal` is unchanged.
* More room for the screenshot in the reporter: the drawing tools are icons
  (names on long press and for screen readers), the colours fold behind one
  swatch, the description starts at one line, the character count appears
  only near the limit, and the tools step aside while the keyboard is up
  (tapping outside the field closes it).
* Debug builds print one `[Quoit]` line when the SDK stays off and why: an
  invalid project key, endpoint or reporter, an unreachable config, or the app
  turned off in the dashboard.
* Closing the reporter (Cancel, Escape or system back) after typing or drawing
  asks "Discard this report?" first.
* The confirmation says "Report sent" once the server has the report, instead
  of only "Report saved".

* Remote config and kill switch (ADR-0011): the SDK fetches the project's
  config after the first frame and caches it on the device. Nothing is
  captured, triggered or uploaded until a config allows it; a project switched
  off on the server stops the SDK, keeping reports already saved. Presigned
  uploads must go to the endpoint's host or a host the config lists.
* A save that takes longer than 15 seconds no longer traps the tester: the
  reporter can be closed and the save finishes in the background.
* A device clock corrected backwards no longer delays sending a queued
  report for days.
* The upload queue no longer reads files synchronously on the UI isolate.
* Network capture keeps host apps compiling if a future Dart release adds
  members to `HttpClient`, `HttpClientRequest` or `HttpClientResponse`.
* Token-like URL path segments (password-reset and signed links) are now
  redacted in captured network requests, logs and routes, including Flutter
  web hash routes, percent-encoded tokens and tokens behind an extension
  (rules `builtin-3`).
* A retry after a failed manifest no longer uploads the screenshot and logs
  again.

## 0.0.1

* Initial development release: shake or button to report, masked
  screenshot, annotations, logs and opt-in network capture redacted on the
  device, durable offline queue and two-phase upload.
