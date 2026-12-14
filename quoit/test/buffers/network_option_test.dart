import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/buffers/network_capture.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';

Widget _app({bool capture = false}) => Quoit(
  projectKey: _key,
  endpoint: 'http://localhost:8787',
  options: QuoitOptions(shake: QuoitShake.off, captureNetwork: capture),
  child: const MaterialApp(home: Text('host')),
);

Future<ReportDraft> _sendReport(
  WidgetTester tester,
  InMemorySubmitter submitter,
) async {
  Quoit.show();
  await waitForReporter(tester);
  await tester.enterText(
    find.widgetWithText(TextField, 'What went wrong?'),
    'cart',
  );
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Send'));
  for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  return submitter.drafts.single;
}

void main() {
  late InMemorySubmitter submitter;
  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    submitter = InMemorySubmitter();
    quoitSubmitter = submitter.call;
  });
  tearDown(() => quoitSubmitter = null);

  testWidgets('off by default: HTTP overrides untouched', (tester) async {
    final before = HttpOverrides.current;
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(identical(HttpOverrides.current, before), isTrue);
    expect(NetworkCapture.instance.installed, isFalse);
  });

  testWidgets('the report says whether network capture was on', (tester) async {
    await tester.pumpWidget(_app());
    expect(
      (await _sendReport(tester, submitter)).networkCapture,
      c.NetworkCaptureState.offInApp,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on in the app but off for the project: says so', (tester) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: true,
      ttl: Duration(days: 1),
      network: false,
    );
    addTearDown(() => debugQuoitRemoteConfig = RemoteConfig.allowAll);
    await tester.pumpWidget(_app(capture: true));
    expect(
      (await _sendReport(tester, submitter)).networkCapture,
      c.NetworkCaptureState.offInProject,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on: requests end up redacted in the report', (tester) async {
    final before = HttpOverrides.current;
    await tester.pumpWidget(_app(capture: true));
    expect(NetworkCapture.instance.installed, isTrue);

    // flutter_test answers every request with a mock 400; that is enough to
    // see the exchange recorded.
    await tester.runAsync(() async {
      final client = HttpClient();
      final req = await client.getUrl(
        Uri.parse('https://api.shop.example/v1/cart?token=abc123&page=2'),
      );
      req.headers.set('authorization', 'Bearer abcdefghijklmnop');
      final res = await req.close();
      await res.drain<void>();
      client.close();
    });

    Quoit.show();
    await waitForReporter(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'What went wrong?'),
      'cart',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final draft = submitter.drafts.single;
    expect(draft.networkCapture, c.NetworkCaptureState.on);
    final ndjson = utf8.decode(draft.networkNdjson!);
    final entry = c.NetworkEntryV1.fromJson(jsonDecode(ndjson.trim()));
    expect(
      entry.url,
      'https://api.shop.example/v1/cart?token=[redacted]&page=2',
    );
    expect(ndjson, isNot(contains('abcdefghijklmnop')));
    // Header redaction and its count are covered against a real server in
    // network_capture_test.dart: flutter_test's mock client keeps no headers.

    await tester.pumpWidget(const SizedBox());
    expect(
      identical(HttpOverrides.current, before),
      isTrue,
      reason: 'restored',
    );
  });

  testWidgets("the project's remote names are redacted too (ADR-0016)", (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: true,
      ttl: Duration(days: 1),
      redaction: QuoitRedaction(keys: {'page'}),
    );
    addTearDown(() => debugQuoitRemoteConfig = RemoteConfig.allowAll);
    await tester.pumpWidget(_app(capture: true));
    await tester.runAsync(() async {
      final client = HttpClient();
      final req = await client.getUrl(
        Uri.parse('https://api.shop.example/v1/cart?token=abc123&page=2'),
      );
      final res = await req.close();
      await res.drain<void>();
      client.close();
    });

    Quoit.show();
    await waitForReporter(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'What went wrong?'),
      'cart',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final ndjson = utf8.decode(submitter.drafts.single.networkNdjson!);
    final entry = c.NetworkEntryV1.fromJson(jsonDecode(ndjson.trim()));
    // The remote name is added; the built-in rule (token) still applies.
    expect(
      entry.url,
      'https://api.shop.example/v1/cart?token=[redacted]&page=[redacted]',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the circuit breaker removes capture', (tester) async {
    final before = HttpOverrides.current;
    await tester.pumpWidget(_app(capture: true));
    QuoitRuntime.instance.disable('test');
    expect(NetworkCapture.instance.installed, isFalse);
    expect(identical(HttpOverrides.current, before), isTrue);
  });
}
