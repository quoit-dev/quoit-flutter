import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/diagnostics/disabled_note.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/upload/outbox.dart' show startupUploadDelay;
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/recording_platform.dart';

/// The SDK's own health in the running widget (ADR-0015), against a loopback
/// server.
void main() {
  late HttpServer server;
  late Directory dir;
  late List<(String, HttpHeaders)> requests;

  File noteFile() => File('${dir.path}/health_pending.json');

  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    requests = [];
    dir = Directory.systemTemp.createTempSync('quoit-health-widget');
  });
  tearDown(() {
    debugQuoitRemoteConfig = RemoteConfig.allowAll;
    QuoitRuntime.reset();
    dir.deleteSync(recursive: true);
  });

  const key = 'pk_test_abcdefghijklmnop';

  Future<void> start(
    WidgetTester tester, {
    bool diagnostics = true,
    bool enabled = true,
    bool blocked = false,
  }) async {
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        ..listen((req) async {
          await req.drain<void>();
          requests.add(('${req.method} ${req.uri.path}', req.headers));
          req.response.statusCode = req.method == 'POST' ? 202 : 204;
          await req.response.close();
        });
    });
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
    debugQuoitRemoteConfig = RemoteConfig(
      enabled: enabled && !blocked,
      ttl: const Duration(days: 1),
      diagnostics: diagnostics,
      blocked: blocked,
    );
    QuoitPlatform.instance = RecordingPlatform(directory: dir.path);
    await tester.pumpWidget(
      Quoit(
        projectKey: key,
        endpoint: 'http://127.0.0.1:${server.port}',
        options: const QuoitOptions(verification: false),
        child: const MaterialApp(home: Text('host')),
      ),
    );
  }

  /// Pumps, letting real I/O run, until [done] (bounded).
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
  }

  Future<void> writeNote() => DisabledNoteStore(dir).write(
    projectKey: key,
    const c.SdkDisabledEventV1(
      eventId: '6f1c2b9e-2c1d-4b8a-9a3e-1f2d3c4b5a69',
      sdkVersion: '0.0.1',
      platform: c.Platform.ios,
      buildMode: c.BuildMode.release,
      reason: c.SdkDisabledReason.failures,
      health: c.SdkHealthV1(
        failures: [
          c.SdkFailure(
            operation: 'outbox.open',
            errorClass: c.SdkErrorClass.io,
            count: 5,
          ),
        ],
      ),
    ),
  );

  bool sentNote() => requests.any((r) => r.$1 == 'POST /v1/sdk-health');

  testWidgets(
    'a pending note goes after the start-up delay, without the install id',
    (tester) async {
      await tester.runAsync(writeNote);
      await start(tester);
      await settle(tester, () => false);
      expect(sentNote(), isFalse, reason: 'never at start-up');
      await tester.pump(startupUploadDelay + const Duration(seconds: 1));
      await settle(tester, () => sentNote() && !noteFile().existsSync());
      final (_, headers) = requests.firstWhere(
        (r) => r.$1 == 'POST /v1/sdk-health',
      );
      expect(headers.value('x-quoit-install'), isNull);
      expect(noteFile().existsSync(), isFalse);
    },
  );

  testWidgets('the project opt-out removes the note unsent', (tester) async {
    await tester.runAsync(writeNote);
    await start(tester, diagnostics: false);
    await settle(tester, () => !noteFile().existsSync());
    await tester.pump(startupUploadDelay + const Duration(seconds: 1));
    await settle(tester, () => false);
    expect(sentNote(), isFalse);
    expect(noteFile().existsSync(), isFalse);
  });

  testWidgets('a blocked version or a remote kill sends nothing', (
    tester,
  ) async {
    for (final (enabled, blocked) in [(false, false), (true, true)]) {
      await tester.runAsync(writeNote);
      await start(tester, enabled: enabled, blocked: blocked);
      await settle(tester, () => false);
      await tester.pump(startupUploadDelay + const Duration(seconds: 1));
      await settle(tester, () => false);
      expect((enabled, blocked, sentNote()), (enabled, blocked, false));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => server.close(force: true));
      QuoitRuntime.reset();
      resetQuoitForTest();
    }
  });

  testWidgets('leaving before the delay sends nothing', (tester) async {
    await tester.runAsync(writeNote);
    await start(tester);
    await settle(tester, () => false);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(startupUploadDelay + const Duration(seconds: 1));
    await settle(tester, () => false);
    expect(sentNote(), isFalse);
    expect(noteFile().existsSync(), isTrue, reason: 'kept for a later launch');
  });

  testWidgets('no note, no request', (tester) async {
    await start(tester);
    await settle(tester, () => false);
    await tester.pump(startupUploadDelay + const Duration(seconds: 1));
    await settle(tester, () => false);
    expect(requests.where((r) => r.$1.startsWith('POST')), isEmpty);
  });

  testWidgets('the breaker tripping writes a note for a later launch', (
    tester,
  ) async {
    await start(tester);
    await settle(tester, () => false);
    for (var i = 0; i < QuoitRuntime.maxFailures; i++) {
      QuoitRuntime.instance.recordFailure('outbox.open', StateError('x'));
    }
    await settle(tester, noteFile().existsSync);
    final saved = jsonDecode(noteFile().readAsStringSync()) as Map;
    expect((saved['event'] as Map)['health'], {
      'failures': [
        {'operation': 'outbox.open', 'error_class': 'state', 'count': 5},
      ],
    });
    // The SDK is off now, but this is the case the note is for: it still goes
    // after the delay (architecture review F1).
    expect(QuoitRuntime.instance.disabled, isTrue);
    await tester.pump(startupUploadDelay + const Duration(seconds: 1));
    await settle(tester, () => sentNote() && !noteFile().existsSync());
    expect(sentNote(), isTrue);
  });

  testWidgets('failures while the project is switched off write no note', (
    tester,
  ) async {
    await start(tester, enabled: false);
    await settle(tester, () => false);
    for (var i = 0; i < QuoitRuntime.maxFailures; i++) {
      QuoitRuntime.instance.recordFailure('outbox.open', StateError('x'));
    }
    await settle(tester, () => false);
    expect(noteFile().existsSync(), isFalse);
  });
}
