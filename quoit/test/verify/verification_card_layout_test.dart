import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/ui/verification_card.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit/src/verify/verification.dart';

const _fix = PendingFix(
  attemptId: 'a',
  reportId: 'r',
  delivery: 'build_link',
  description: 'The total stays at 84 after a discount code is applied.',
  hasScreenshot: false,
);

Widget _card(
  VerificationPrompt prompt, {
  QuoitTheme brand = const QuoitTheme(),
}) => MaterialApp(
  home: Scaffold(
    body: VerificationCard(
      prompt: prompt,
      brand: brand,
      onOpenBuild: () {},
      onLater: () {},
      onAnswer: ({required fixed, note}) {},
      onTryFirst: () {},
    ),
  ),
);

void main() {
  for (final prompt in <VerificationPrompt>[
    const AskFixedPrompt(_fix, null),
    InstallBuildPrompt(_fix, Uri.parse('https://example.com/build')),
  ]) {
    testWidgets('${prompt.runtimeType} fits a 320 pt phone at 200% text '
        '(it scrolls instead of overflowing)', (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(640, 1136);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(_card(prompt));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  }

  testWidgets('the card takes the host accent', (tester) async {
    await tester.pumpWidget(
      _card(
        const AskFixedPrompt(_fix, null),
        brand: const QuoitTheme(accent: Color(0xFF5B3DF5)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Fixed'),
    );
    final bg = button.style?.backgroundColor?.resolve({});
    final theme = Theme.of(tester.element(find.text('Fixed')));
    expect(theme.colorScheme.primary, const Color(0xFF5B3DF5));
    expect(bg, anyOf(isNull, const Color(0xFF5B3DF5)));
  });
}
