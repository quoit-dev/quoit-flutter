# Quoit example

A small app that shows how to set up the `quoit` package and what each option does. Read
[`lib/main.dart`](lib/main.dart): every option is explained next to the line that sets it.

## Run it

```sh
flutter pub get
flutter run -d <simulator, emulator or device>
```

The app points at a local ingest (`http://localhost:8787`), which only works in **debug and
profile** builds. A release build rejects `http://` and the SDK turns itself off; use an `https://`
endpoint there. From the Android emulator use `http://10.0.2.2:8787`. Without a reachable ingest the
reporter still cannot open, because the SDK waits for your project's configuration; for a real
project, use your own key and endpoint from the dashboard.

## What to try

| Do this | To see |
| --- | --- |
| Tap **Report a bug** (or the small floating button, or shake a real device) | The reporter: draw, add arrows, boxes, text and blur on the screenshot, then describe the problem. |
| Look at the screenshot in the reporter | The password field and the account number are painted black: password fields are masked automatically, `QuoitMask` masks anything you wrap. |
| Tap **Make a test request**, then report | A network request in the report (`captureNetwork: true`), with the token in the URL removed on the device. The request is made after Quoit starts, so it is captured. |
| Navigate to another screen, then report | The route in the report's steps (`QuoitNavigatorObserver`). |
| Use `print()` or `debugPrint()`, then report | Those lines in the report's logs (`Quoit.runZoned` wraps `main`). |
| Turn the phone dark mode on | The reporter follows the device; its accent here is indigo (`QuoitTheme`). |
| Switch off the network and send | The report is saved on the device and uploaded later, even after a restart. |

## Which option does what

| You want | Set |
| --- | --- |
| Reports with the HTTP requests made before them | `QuoitOptions(captureNetwork: true)`. Off by default: it wraps your HTTP clients. Create clients after `Quoit` builds, or lazily. The dashboard tells you when a report has none and why. |
| `print()` in the logs | Run `main` inside `Quoit.runZoned(...)`. |
| The reporter in your brand colour | `QuoitOptions(theme: QuoitTheme(accent: ..., cornerRadius: ...))` |
| More things hidden in screenshots | `QuoitMask(child: ...)`, or `maskSelectors: {MyWidget}` for a whole type |
| More secrets removed from logs and requests | `QuoitOptions(redaction: QuoitRedaction(headers: {...}, keys: {...}))` |
| A button instead of (or as well as) shake | `showButton: true`, or `Quoit.show()` from your own UI |
| Shake that is harder or easier to trigger | `shakeSensitivity: QuoitShakeSensitivity.low` or `.high` |
| Shake on a Google Play testing build | `shake: QuoitShake.on` (those builds look like production on the device) |
| To know who reported | `reporter: QuoitReporter.identified(userId: ..., email: ...)` |
| Your privacy policy linked in the reporter | `privacyPolicyUrl: Uri.parse('https://...')` |
| No "Is this fixed?" card | `verification: false` |
| Fixes delivered by code push | The `quoit_shorebird` package: `fixInstaller: ShorebirdFixInstaller()` |
| The SDK off for some users | `enabled: false` |

See the package README for what a report contains, how data is redacted on the device, and a
troubleshooting section for when the reporter does not open.
