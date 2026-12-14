import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';

/// How the reporter looks inside your app: one accent colour and the corner
/// radius.
///
/// The reporter has its own neutral look, light and dark, that follows the
/// device setting and is never taken from your app's `ThemeData`. Set these
/// to make it match your brand. Everything else (text sizes, spacing, the
/// colours of surfaces and text) stays the SDK's, so the reporter stays
/// readable whatever you choose.
@immutable
final class QuoitTheme {
  /// Creates a theme. Every field is optional.
  const QuoitTheme({this.accent, this.cornerRadius});

  /// The colour of the Send button, the chosen tool, the focused field and
  /// links. Default: teal.
  ///
  /// The reporter adjusts the colour's lightness when needed so that text and
  /// icons in it stay readable on the reporter's light or dark surface (a pale
  /// yellow is darkened in light mode), and picks black or white for the text
  /// on it. Opacity is ignored.
  final Color? accent;

  /// The corner radius of fields and the screenshot, in logical pixels. Buttons
  /// and the toolbar stay fully round. Default 14; values are limited to 0
  /// through 24.
  final double? cornerRadius;

  @override
  bool operator ==(Object other) =>
      other is QuoitTheme &&
      other.accent == accent &&
      other.cornerRadius == cornerRadius;

  @override
  int get hashCode => Object.hash(accent, cornerRadius);
}

/// Radius used when none is set.
@internal
const defaultCornerRadius = 14.0;

/// [QuoitTheme.cornerRadius] made safe: finite and between 0 and 24.
@internal
double resolveRadius(QuoitTheme theme) {
  final r = theme.cornerRadius;
  if (r == null || r.isNaN) return defaultCornerRadius;
  return r.clamp(0, 24).toDouble();
}

/// Contrast ratio of two colours (WCAG).
@internal
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// [wanted] moved in lightness, as little as needed, until it has [minimum]
/// contrast against [surface]: darker on a light surface, lighter on a dark
/// one. A colour that already passes is returned opaque and unchanged.
@internal
Color readableAccent(
  Color wanted,
  Color surface, {
  required bool dark,
  double minimum = 4.5,
}) {
  final opaque = wanted.withAlpha(0xFF);
  if (contrast(opaque, surface) >= minimum) return opaque;
  final hsl = HSLColor.fromColor(opaque);
  var lightness = hsl.lightness;
  for (var i = 0; i < 100; i++) {
    lightness += dark ? 0.01 : -0.01;
    final next = hsl.withLightness(lightness.clamp(0, 1)).toColor();
    if (contrast(next, surface) >= minimum) return next;
    if (lightness <= 0 || lightness >= 1) break;
  }
  return dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
}

/// Black or white, whichever reads better on [background].
@internal
Color onColor(Color background) =>
    contrast(const Color(0xFFFFFFFF), background) >=
        contrast(const Color(0xFF16181D), background)
    ? const Color(0xFFFFFFFF)
    : const Color(0xFF16181D);
