import 'package:flutter/material.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/theme.dart';

/// The reporter's own look: neutral, so it sits well inside any app, with one
/// accent. Built only from Flutter (the platform font, no assets), and never
/// taken from or given to the host app's theme.
@internal
enum ReporterTokens {
  /// Light.
  light(
    canvas: Color(0xFFF3F4F6),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF16181D),
    muted: Color(0xFF5F6672),
    line: Color(0xFFE2E4E8),
    accent: Color(0xFF0F766E),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE3F1EF),
    danger: Color(0xFFC62828),
    shadow: Color(0x1A101828),
  ),

  /// Dark.
  dark(
    canvas: Color(0xFF111214),
    surface: Color(0xFF1A1C20),
    ink: Color(0xFFECEDEF),
    muted: Color(0xFFA0A6B0),
    line: Color(0xFF2C2F35),
    accent: Color(0xFF2DD4BF),
    onAccent: Color(0xFF052420),
    accentSoft: Color(0xFF15302C),
    danger: Color(0xFFFF8A80),
    shadow: Color(0x80000000),
  );

  const ReporterTokens({
    required this.canvas,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.line,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.danger,
    required this.shadow,
  });

  /// Behind everything, so the screenshot stands out.
  final Color canvas;

  /// Fields, the toolbar and the side panel.
  final Color surface;

  /// Text.
  final Color ink;

  /// Hints and notes.
  final Color muted;

  /// Hairlines.
  final Color line;

  /// The send button, the chosen tool and focus.
  final Color accent;

  /// Text and icons on [accent].
  final Color onAccent;

  /// The chosen tool's background.
  final Color accentSoft;

  /// Errors.
  final Color danger;

  /// The screenshot's and toolbar's lift.
  final Color shadow;

  /// For [brightness].
  static ReporterTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The theme the reporter's widgets read, with the host's [custom] accent
  /// and corner radius applied (see [QuoitTheme]).
  ThemeData theme(
    Brightness brightness, [
    QuoitTheme custom = const QuoitTheme(),
  ]) {
    final radius = resolveRadius(custom);
    final accent = custom.accent == null
        ? this.accent
        : readableAccent(
            custom.accent!,
            surface,
            dark: brightness == Brightness.dark,
          );
    final onAccent = custom.accent == null ? this.onAccent : onColor(accent);
    final accentSoft = custom.accent == null
        ? this.accentSoft
        : Color.alphaBlend(accent.withValues(alpha: 0.14), surface);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onAccent,
      secondary: accent,
      onSecondary: onAccent,
      secondaryContainer: accentSoft,
      onSecondaryContainer: accent,
      error: danger,
      onError: surface,
      errorContainer: danger.withValues(alpha: 0.12),
      onErrorContainer: ink,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: line,
      outlineVariant: line,
      surfaceContainerHighest: canvas,
    );
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: line),
    );
    // Text styles from the platform's own typography: a style without a font
    // family would fall back to a test font, not the platform's.
    final text = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    ).textTheme;
    final label = text.labelLarge!;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.25),
        selectionHandleColor: accent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: text.bodyLarge!.copyWith(color: muted),
        labelStyle: text.bodyLarge!.copyWith(color: muted),
        floatingLabelStyle: text.bodyLarge!.copyWith(color: accent),
        contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        border: field,
        enabledBorder: field,
        disabledBorder: field,
        focusedBorder: field.copyWith(
          borderSide: BorderSide(color: accent, width: 2),
        ),
        errorBorder: field.copyWith(borderSide: BorderSide(color: danger)),
        focusedErrorBorder: field.copyWith(
          borderSide: BorderSide(color: danger, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              disabledBackgroundColor: Colors.transparent,
              disabledForegroundColor: muted,
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: const StadiumBorder(),
              textStyle: label.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? BorderSide(color: line)
                    : BorderSide.none,
              ),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(48, 40),
          textStyle: label.copyWith(fontSize: 16, fontWeight: FontWeight.w500),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(44, 44),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: text.bodySmall!.copyWith(color: canvas, fontSize: 13),
      ),
    );
  }
}
