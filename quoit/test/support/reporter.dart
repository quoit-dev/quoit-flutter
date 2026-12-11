import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/ui/reporter.dart';

/// Opening the reporter captures a screenshot first, which completes on the
/// real engine clock. Pumps until the reporter is visible (bounded).
Future<void> waitForReporter(WidgetTester tester) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump();
    if (find.byType(ReporterScreen).evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
}
