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

### Logs

Reports carry `debugPrint` output, Flutter framework errors and uncaught errors. To also record
plain `print()` calls, run all of `main` inside `Quoit.runZoned`:

```dart
void main() => Quoit.runZoned(() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Quoit(projectKey: 'pk_live_...', endpoint: 'https://...', child: MyApp()));
});
```

`ensureInitialized` and `runApp` must both be inside it, or Flutter warns about a zone mismatch.
Every line still reaches your console unchanged. Loggers that write with `print` (for example
`package:logger`'s default output) are captured; `log()` from `dart:developer` is not, because it
goes to DevTools only. Log lines are redacted on the device like everything else.

### Hiding more in screenshots

Password fields, sensitive autofill fields, platform views and textures are painted black without
any setup. For anything else, wrap it in `QuoitMask`, or list a widget type once for the whole app
(exact runtime type; subclasses do not match):

```dart
options: QuoitOptions(maskSelectors: {CreditCardField, AccountBalanceText}),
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

## Network requests

Reports include the requests made just before them only when you turn it on:

```dart
Quoit(
  ...
  options: QuoitOptions(captureNetwork: true),
)
```

It is off by default on purpose. Recording requests means wrapping every HTTP client your app
creates (a chained global `HttpOverrides`), and requests can carry sensitive data, so it is your
decision, not the SDK's. Tokens, cookies and secret-looking values are removed on the device first.

If a report shows no requests, the dashboard says why:

- **Off in the app:** `captureNetwork` is not set. Set it to `true`.
- **Off for the project:** switched off in the project's capture settings in the dashboard.
- **On, but none recorded:** the app made none just before the report, or it used an HTTP client
  created before `Quoit` started (for example in `main()` or at dependency setup; create it after
  `Quoit` builds, or create it lazily), or a client that does not use `dart:io` (Cronet,
  `cupertino_http`), which cannot be seen.

## Matching your brand

The reporter has its own neutral look, light and dark by the device setting, so it sits well in any
app, and it never reads your app's `ThemeData`. Two things can be changed:

```dart
options: QuoitOptions(
  theme: QuoitTheme(accent: Color(0xFF5B3DF5), cornerRadius: 10),
),
```

The accent colors the Send button, the chosen tool and links. It is adjusted if needed so text on it
stays readable (a pale yellow becomes olive in light mode), and the text on it is picked
automatically. The corner radius (0 to 24, default 14) applies to fields and the screenshot.
Layouts, text sizes and spacing stay the SDK's: the reporter is checked on screens from 320-point
phones to tablets and at 200% text, and stays that way whatever you choose.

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
| `shakeSensitivity` | `QuoitShakeSensitivity.normal` | `low` if everyday movements open the reporter, `high` if testers struggle to trigger it. |
| `showButton` | `false` | A small draggable button that opens the reporter: for simulators and devices without an accelerometer. |
| `maskSelectors` | `{}` | Extra widget types painted black in screenshots (exact runtime type). |
| `redaction` | built-in rules | Extra header names and data keys to redact. Names set for the app in the dashboard (Settings, Apps, Extra redaction) are added on the device too, also in installed versions. |
| `captureNetwork` | `false` | Records the app's HTTP requests (see "Network requests" above). |
| `verification` | `true` | The "Is this fixed?" card. |
| `privacyPolicyUrl` | none | Your privacy policy (https), linked from the reporter's "what is sent" line. |
| `theme` | teal accent, 14 radius | `QuoitTheme(accent:, cornerRadius:)` (see "Matching your brand"). |

`Quoit` itself also takes `reporter` (who is reporting) and `fixInstaller` (code push fixes, with
the `quoit_shorebird` package).

## Troubleshooting

**Nothing happens when I shake or call `Quoit.show()`.**
- *Release builds need an `https://` endpoint.* An `http://` endpoint only works in debug and
  profile builds (and `localhost` / `10.0.2.2` for local development); in release the SDK turns
  itself off. In debug the console says why.
- Shake is off on App Store and Google Play installs by default (see `shake`); use
  `QuoitShake.on` for a Play testing build, or open the reporter with a button or `Quoit.show()`.
- The simulator and desktop have no accelerometer: use `showButton: true` or `Quoit.show()`.
- The reporter only opens once the project's remote configuration has loaded (after the first
  frame; it is cached on the device). A device that has never been online has none yet.
- The project may be switched off or paused in the dashboard: a pause shows "Reporting is paused
  for this app."; a full switch-off is silent.
- The project key must belong to the same environment as the endpoint.

**A report has no network requests.** See "Network requests": it is off unless you turn it on, and
the dashboard says which case applies.

**A report has no logs.** Only `debugPrint` and errors are recorded unless `main` runs inside
`Quoit.runZoned` (see "Logs"). The project can also switch log capture off in its settings.

**A screenshot is missing.** The project's capture settings can switch it off. Platform views (maps,
web views, video) are painted black, not captured.

## Guarantees

- No network requests, timers or platform-channel calls before the app's first frame. The shake
  listener starts after it and pauses while the app is in the background.
- Nothing is triggered or uploaded until the project's remote configuration allows it. It is
  fetched after the first frame and cached on the device. With `captureNetwork`, requests are
  recorded in memory from the start (and dropped if the configuration does not allow it); they
  leave the device only inside a report.
- An invalid configuration turns the SDK off instead of throwing.
- When your team switches the app off in the dashboard, a shake only shows "Reporting is paused
  for this app.": nothing is captured or sent. A release switched off for everyone stays silent.
- No third-party plugins: the SDK has its own small native layer.
