# quoit

In-app bug reporting for Flutter. A tester shakes the phone, marks up a screenshot and describes
what went wrong; your team gets a report with the device, build, recent logs and the steps that led
there. When a fix is ready, the tester who reported the bug is asked on their own phone whether it
works.

- **Safe for your app.** No network requests, timers or platform-channel calls before your app's
  first frame. An SDK failure is contained and can never crash the host app. A project can be switched off remotely.
- **Private by default.** Sensitive data is removed on the device, before anything is uploaded.
  Network capture is off unless you turn it on.
- **Nothing gets lost.** Reports are saved on the device first and uploaded when there is a
  connection, even after the app restarts.

Android (API 24+), iOS (13+) and macOS (10.15+). Dart 3.9+, Flutter 3.35+.

## Install

> **Developer preview.** The `0.1.0-dev` versions are early versions for evaluation, not for production apps
> yet. A project key comes with early access; see [quoit.dev](https://quoit.dev).

```sh
flutter pub add quoit:^0.1.0-dev.1
```

## Set up

Wrap your app in `Quoit`:

```dart
import 'package:quoit/quoit.dart';

void main() => runApp(
  Quoit(
    projectKey: 'pk_live_...', // from the dashboard, under Settings → Apps
    endpoint: 'https://ingest.example.com', // your Quoit ingest URL
    child: const MyApp(),
  ),
);
```

The project key is public and safe to ship in the app binary: on its own it can only create
reports. Reading a pending fix for a report also needs the random install id that only the
reporting device knows.

To include the screens a tester visited before the bug, add a navigator observer:

```dart
MaterialApp(navigatorObservers: [QuoitNavigatorObserver()], ...)
```

Use one instance per navigator (for example, one per GoRouter shell route).

macOS apps need the `com.apple.security.network.client` entitlement.

## How testers report

By default, shaking the device opens the reporter in debug builds and on tester installs
(TestFlight, Firebase App Distribution, developer installs), and never on App Store or Google Play
installs. The tester can draw, add arrows, boxes, text and blur on the screenshot, then describe the
problem and send it.

You can also open the reporter yourself, for example from a "Report a problem" menu item:

```dart
Quoit.show();
```

It is safe to call at any time; it does nothing when the SDK is off.

## What a report contains

| | |
| --- | --- |
| Screenshot | Of the current screen, with the tester's markup. Password fields, sensitive autofill fields, platform views, textures and anything wrapped in `QuoitMask` are painted black on the device. |
| Description | What the tester wrote. |
| Device and build | Model, OS, locale, screen size, app version, build number, build mode and distribution channel (for example TestFlight). |
| Steps | Route changes before the report (route names only, never arguments). |
| Logs | The last 500 entries (up to 256 KB) of `debugPrint` output, framework errors and uncaught errors. |
| Network | Only with `captureNetwork: true`: method, URL, status, timing, headers and text bodies up to 32 KB, for requests made with `dart:io` (including `package:http` and Dio's default adapter). |

Logs and network data are redacted on the device before they are stored. Built-in rules remove
credential, cookie and key headers; secret-looking JSON keys and URL query parameters; and emails,
card numbers, bearer tokens and JWTs in text. Add your own:

```dart
Quoit(
  ...
  options: const QuoitOptions(
    redaction: QuoitRedaction(
      headers: {'X-Tenant-Secret'},
      keys: {'iban', 'dateOfBirth'},
    ),
  ),
)
```

Hide any widget in screenshots:

```dart
QuoitMask(child: Text(user.iban))
```

### Telling testers what is sent

Privacy law (for example GDPR Art. 13) makes your app tell testers what a report contains and
who receives it. The reporter always shows one line under the description: "Sent to the app's
developers with this screenshot, recent app logs and device details" (and network requests
when `captureNetwork` is on). Link your privacy policy from it:

```dart
options: QuoitOptions(privacyPolicyUrl: Uri.parse('https://example.com/privacy')),
```

To stop collecting for a tester who objects, build `Quoit` with `enabled: false` for them.

## Who is reporting

Testers are anonymous by default (`QuoitReporter.guest()`): a random id per install and no
personal data. If your testers are signed in to your app, you can say who they are, so your team
can see who reported what. The email is optional:

```dart
Quoit(
  ...
  reporter: QuoitReporter.identified(userId: user.id, email: user.email),
)
```

## "Is this fixed?"

When a pull request that fixes a report is merged and your team sends the tester a build (from the
dashboard), the tester who sent the report sees a card at the bottom of the screen. It never blocks
the app.

- If the fix comes as a new build (a TestFlight, Firebase App Distribution or Google Play testing
  link), the card offers that build first.
- Once the tester runs a build with the fix, the card asks **Is this fixed?**. They answer
  **Fixed** or **Still broken** (with an optional note), or tap **Try it first**: the card shrinks to
  a small "Is it fixed?" pill at the edge of the screen, which they can drag aside, so the whole app
  is usable while they try the fix. Tapping the pill brings the question back. The pill stays, also
  after a restart, until they answer or the fix stops waiting for an answer: the team reopened or
  closed the report, sent a newer fix, or nobody answered for 7 days.
- An answer given offline is kept on the device and sent when the app is next online. If it still
  has not gone through after 8 days, it is dropped and the tester is asked again while the fix is
  still waiting.
- **Later** on the new-build offer puts it away until the next launch, or until the tester comes
  back to the app after 30 minutes away.

The answer goes to your team, and to the linked GitHub issue. Only the install that sent the
report is asked. Only installs that sent a report in the last 60 days, or were offered a fix in the
last 14, ask the server: one small request per launch after the first frame, and again when the app
comes back after 30 minutes away. There are no push notifications. Turn it off with
`QuoitOptions(verification: false)`.

Fixes delivered by code push, with the `quoit_shorebird` package, are in preview.

## Options

| Option | Default | |
| --- | --- | --- |
| `enabled` | `true` | When `false`, the SDK does nothing and renders your app unchanged. |
| `shake` | `QuoitShake.auto` | `auto` (tester installs and debug builds), `on` or `off`. Google Play testing tracks look like production on the device: use `on` for those builds, for example behind a flavor. |
| `showButton` | `false` | A small draggable button that opens the reporter: for simulators and devices without an accelerometer. |
| `maskSelectors` | `{}` | Extra widget types painted black in screenshots (exact runtime type). |
| `redaction` | built-in rules | Extra header names and data keys to redact. Names set for the app in the dashboard (Settings, Apps, Extra redaction) are added on the device too, also in installed versions. |
| `captureNetwork` | `false` | Records the app's HTTP requests (see above). |
| `verification` | `true` | The "Is this fixed?" card. |
| `privacyPolicyUrl` | none | Your privacy policy (https), linked from the reporter's "what is sent" line. |

## Guarantees

- No network requests, timers or platform-channel calls before the app's first frame. The shake
  listener starts after it and pauses while the app is in the background.
- Nothing is triggered or uploaded until the project's remote configuration allows it. It is
  fetched after the first frame and cached on the device. With `captureNetwork`, requests are
  recorded in memory from the start (and dropped if the configuration does not allow it); they
  leave the device only inside a report.
- An invalid configuration turns the SDK off instead of throwing.
- No third-party plugins: the SDK has its own small native layer.
