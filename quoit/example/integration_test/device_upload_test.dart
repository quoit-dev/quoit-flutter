// The phone-test path, automated: the real example app sends a report to a
// local edge reached at http://localhost:8787 (on Android via
// `adb reverse tcp:8787 tcp:8787`), and the report must arrive. Run by the
// CI's Android emulator job.
//
// It drives the SDK's reporter, which is internal, on purpose.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/reporter.dart';
import 'package:quoit_example/main.dart' as app;

const _edge = 'http://localhost:8787';
const _timeout = Duration(seconds: 5);

Future<List<String>> _reportIds() async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final request = await client
        .getUrl(Uri.parse('$_edge/_dev/reports'))
        .timeout(_timeout);
    final response = await request.close().timeout(_timeout);
    final body = await utf8.decodeStream(response).timeout(_timeout);
    final json = jsonDecode(body) as Map<String, Object?>;
    return (json['report_ids']! as List).cast<String>();
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a report sent from the app arrives at the edge', (
    tester,
  ) async {
    final before = await tester.runAsync(_reportIds) ?? const <String>[];
    app.main();
    await tester.pumpAndSettle();
    // The button appears once the remote config arrives from the edge
    // (ADR-0011: inert until then).
    for (var i = 0; i < 200; i++) {
      if (find.byType(ReportButton).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.byType(ReportButton));
    for (var i = 0; i < 100; i++) {
      if (find.byType(ReporterScreen).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ReporterScreen), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'What went wrong?'),
      'Device upload test',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    for (var i = 0; i < 200; i++) {
      if (find.text('Report saved').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Report saved'), findsOneWidget);

    var after = before;
    for (var i = 0; i < 60 && after.length == before.length; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      after = await tester.runAsync(_reportIds) ?? before;
    }
    expect(after.length, before.length + 1, reason: 'the report arrived');
  });
}
