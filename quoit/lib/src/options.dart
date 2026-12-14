import 'package:flutter/foundation.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/theme.dart';

/// When shaking the device opens the bug reporter.
///
/// Values may be added in minor releases: a `switch` over this enum should
/// have a default branch.
enum QuoitShake {
  /// On for debug builds and tester installs (TestFlight, Firebase App
  /// Distribution, developer installs); off for App Store and Google Play
  /// installs.
  ///
  /// Google Play internal and closed testing tracks cannot be told apart from
  /// production on the device. For a Play testing build, use [on], for example
  /// behind a flavor or `--dart-define`.
  auto,

  /// Always on (on devices with an accelerometer).
  on,

  /// Never. Use the floating button or `Quoit.show()` instead.
  off,
}

/// How hard the device must be shaken to open the bug reporter.
///
/// Phones differ: if quick everyday movements open the reporter, use [low];
/// if testers struggle to trigger it, use [high].
///
/// Values may be added in minor releases: a `switch` over this enum should
/// have a default branch.
enum QuoitShakeSensitivity {
  /// Needs a firmer, longer shake: three strong movements instead of two.
  low,

  /// The default.
  normal,

  /// Opens with a lighter shake.
  high,
}

/// Configuration for the `Quoit` widget.
@immutable
final class QuoitOptions {
  /// Creates options. All fields have safe defaults.
  const QuoitOptions({
    this.enabled = true,
    this.shake = QuoitShake.auto,
    this.shakeSensitivity = QuoitShakeSensitivity.normal,
    this.showButton = false,
    this.maskSelectors = const {},
    this.redaction = const QuoitRedaction(),
    this.captureNetwork = false,
    this.verification = true,
    this.privacyPolicyUrl,
    this.theme = const QuoitTheme(),
  });

  /// Master switch. When false the SDK does nothing at all and `Quoit`
  /// renders its child unchanged.
  final bool enabled;

  /// Whether shaking the device opens the reporter. See [QuoitShake].
  final QuoitShake shake;

  /// How hard a shake must be. See [QuoitShakeSensitivity].
  final QuoitShakeSensitivity shakeSensitivity;

  /// Shows a small draggable button that opens the reporter. Useful on
  /// devices without an accelerometer (desktop, simulators). Default off.
  final bool showButton;

  /// Extra widget types whose area is painted black in screenshots, on the
  /// device, in addition to password fields, sensitive autofill fields,
  /// platform views, textures and `QuoitMask`.
  ///
  /// Matches the exact runtime type only: subclasses and other generic
  /// instantiations are not matched.
  final Set<Type> maskSelectors;

  /// Extra redaction rules for captured logs and network data, applied on the
  /// device on top of the built-in rules.
  final QuoitRedaction redaction;

  /// Records the app's HTTP requests made with `dart:io` (which includes
  /// `package:http` and Dio's default adapter) for reports: method, URL,
  /// status, timing, headers and text bodies up to 32 KB. Redacted on the
  /// device. The SDK's own uploads are never recorded. Default off.
  ///
  /// Installs a global `HttpOverrides` that chains to any existing one, so
  /// the app's proxy or certificate setup keeps working. Clients created
  /// before `Quoit` is built (for example in `main()`) are not captured.
  ///
  /// Off by default because it wraps every HTTP client the app creates, and
  /// requests can carry sensitive data: that should be the app developer's
  /// decision. Reports then have no network section, and the dashboard says
  /// so, with the reason: off in the app, off for the project in its settings,
  /// or on but nothing was recorded (a client made too early, or one that does
  /// not use `dart:io`, such as Cronet or `cupertino_http`).
  final bool captureNetwork;

  /// Asks the tester "Is this fixed?" when a fix for one of their reports is
  /// ready, and offers the new build when it comes as a download link.
  /// Default on.
  ///
  /// Only on installs that sent a report in the last 60 days, or were
  /// offered a fix in the last 14: the SDK then makes one small request per
  /// launch, after the first frame and the config refresh. The project's
  /// remote config can turn it off; this option can only narrow it.
  final bool verification;

  /// Your app's privacy policy, linked from the reporter.
  ///
  /// The reporter always says what a report contains (the screenshot, recent
  /// app logs, network requests when [captureNetwork] is on, and device
  /// details) and that it goes to your team. Testers must be told this, and
  /// usually what you do with it; this link lets them read your policy before
  /// they send. https only; any other link is not shown. Default none.
  final Uri? privacyPolicyUrl;

  /// The reporter's accent colour and corner radius. See [QuoitTheme].
  final QuoitTheme theme;

  @override
  bool operator ==(Object other) =>
      other is QuoitOptions &&
      other.enabled == enabled &&
      other.shake == shake &&
      other.shakeSensitivity == shakeSensitivity &&
      other.showButton == showButton &&
      setEquals(other.maskSelectors, maskSelectors) &&
      other.redaction == redaction &&
      other.captureNetwork == captureNetwork &&
      other.verification == verification &&
      other.privacyPolicyUrl == privacyPolicyUrl &&
      other.theme == theme;

  @override
  int get hashCode => Object.hash(
    enabled,
    shake,
    shakeSensitivity,
    showButton,
    Object.hashAllUnordered(maskSelectors),
    redaction,
    captureNetwork,
    verification,
    privacyPolicyUrl,
    theme,
  );
}
