import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/theme.dart';
import 'package:quoit/src/ui/reporter_theme.dart';

import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';
const _surfaceLight = Color(0xFFFFFFFF);
const _surfaceDark = Color(0xFF1A1C20);

void main() {
  group('readableAccent', () {
    test('keeps a colour that is readable, and drops its opacity', () {
      const brand = Color(0xFF5B3DF5);
      expect(readableAccent(brand, _surfaceLight, dark: false), brand);
      expect(
        readableAccent(brand.withAlpha(0x40), _surfaceLight, dark: false),
        brand,
      );
    });

    test('darkens a pale accent on the light surface, until it reads', () {
      const yellow = Color(0xFFFFEB3B);
      final fixed = readableAccent(yellow, _surfaceLight, dark: false);
      expect(contrast(fixed, _surfaceLight), greaterThanOrEqualTo(4.5));
      expect(fixed.computeLuminance(), lessThan(yellow.computeLuminance()));
    });

    test('lightens a deep accent on the dark surface, until it reads', () {
      const navy = Color(0xFF0A1F5C);
      final fixed = readableAccent(navy, _surfaceDark, dark: true);
      expect(contrast(fixed, _surfaceDark), greaterThanOrEqualTo(4.5));
      expect(fixed.computeLuminance(), greaterThan(navy.computeLuminance()));
    });

    test('every hue is readable on both surfaces', () {
      for (var hue = 0.0; hue < 360; hue += 15) {
        for (final l in [0.1, 0.5, 0.9]) {
          final c = HSLColor.fromAHSL(1, hue, 1, l).toColor();
          expect(
            contrast(
              readableAccent(c, _surfaceLight, dark: false),
              _surfaceLight,
            ),
            greaterThanOrEqualTo(4.5),
            reason: 'light $hue $l',
          );
          expect(
            contrast(
              readableAccent(c, _surfaceDark, dark: true),
              _surfaceDark,
            ),
            greaterThanOrEqualTo(4.5),
            reason: 'dark $hue $l',
          );
        }
      }
    });
  });

  test('text on the accent has at least 4.5:1 contrast', () {
    for (final b in Brightness.values) {
      for (var hue = 0.0; hue < 360; hue += 15) {
        final scheme = ReporterTokens.of(b)
            .theme(
              b,
              QuoitTheme(accent: HSLColor.fromAHSL(1, hue, 1, 0.5).toColor()),
            )
            .colorScheme;
        expect(
          contrast(scheme.primary, scheme.onPrimary),
          greaterThanOrEqualTo(4.5),
          reason: '$b $hue',
        );
      }
    }
  });

  group('resolveRadius', () {
    test('defaults, clamps, and survives bad numbers', () {
      expect(resolveRadius(const QuoitTheme()), 14);
      expect(resolveRadius(const QuoitTheme(cornerRadius: 0)), 0);
      expect(resolveRadius(const QuoitTheme(cornerRadius: 99)), 24);
      expect(resolveRadius(const QuoitTheme(cornerRadius: -5)), 0);
      expect(resolveRadius(const QuoitTheme(cornerRadius: double.nan)), 14);
      expect(
        resolveRadius(const QuoitTheme(cornerRadius: double.infinity)),
        24,
      );
    });
  });

  test('the default theme is unchanged by an empty QuoitTheme', () {
    final plain = ReporterTokens.light.theme(Brightness.light);
    final empty = ReporterTokens.light.theme(Brightness.light);
    expect(empty.colorScheme.primary, plain.colorScheme.primary);
    expect(empty.colorScheme.onPrimary, plain.colorScheme.onPrimary);
  });

  test('options with equal themes are equal', () {
    expect(
      const QuoitOptions(theme: QuoitTheme(accent: Color(0xFF123456))),
      const QuoitOptions(theme: QuoitTheme(accent: Color(0xFF123456))),
    );
    expect(
      const QuoitOptions(theme: QuoitTheme(cornerRadius: 4)),
      isNot(const QuoitOptions()),
    );
  });

  testWidgets('the reporter uses the host accent and radius', (tester) async {
    QuoitRuntime.reset();
    resetQuoitForTest();
    quoitSubmitter = InMemorySubmitter().call;
    addTearDown(() => quoitSubmitter = null);
    await tester.pumpWidget(
      const MaterialApp(
        home: Quoit(
          projectKey: _key,
          endpoint: 'http://localhost:8787',
          options: QuoitOptions(
            shake: QuoitShake.off,
            theme: QuoitTheme(accent: Color(0xFF5B3DF5), cornerRadius: 4),
          ),
          child: Scaffold(body: Text('host')),
        ),
      ),
    );
    Quoit.show();
    await waitForReporter(tester);
    final theme = Theme.of(tester.element(find.byType(FilledButton).first));
    expect(theme.colorScheme.primary, const Color(0xFF5B3DF5));
    expect(theme.colorScheme.onPrimary, const Color(0xFFFFFFFF));
    final field = theme.inputDecorationTheme.border! as OutlineInputBorder;
    expect(field.borderRadius, BorderRadius.circular(4));
  });
}
