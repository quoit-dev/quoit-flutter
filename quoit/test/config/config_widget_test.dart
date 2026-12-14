import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/buffers/log_hooks.dart';
import 'package:quoit/src/buffers/network_capture.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/reporter.dart';

import '../support/recording_platform.dart';
import '../support/reporter.dart';

/// The SDK obeys the remote config (ADR-0011): inert before the first one,
/// switched off by `enabled: false`, and narrowed by its upper bounds.
void main() {
  late RecordingPlatform platform;

  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    platform = RecordingPlatform();
    QuoitPlatform.instance = platform;
  });
  tearDown(() => debugQuoitRemoteConfig = RemoteConfig.allowAll);

  Widget app() => const Quoit(
    projectKey: 'pk_test_abcdefghijklmnop',
    endpoint: 'http://localhost:8787',
    options: QuoitOptions(
      shake: QuoitShake.on,
      showButton: true,
      captureNetwork: true,
    ),
    child: MaterialApp(home: Text('host')),
  );

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 50));
  }

  void expectInert(RecordingPlatform platform) {
    expect(find.byType(ReportButton), findsNothing);
    expect(platform.calls, isNot(contains('shakes.listen')));
    expect(LogHooks.instance.installed, isFalse);
    expect(NetworkCapture.instance.installed, isFalse);
  }

  testWidgets('switched off: nothing is triggered, captured or shown', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: false,
      ttl: Duration(minutes: 5),
    );
    await start(tester);
    expectInert(platform);
    Quoit.show();
    await tester.pump();
    expect(find.byType(ReporterScreen), findsNothing);
  });

  testWidgets('paused by the team: a shake says so, nothing else runs', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: false,
      paused: true,
      ttl: Duration(minutes: 5),
    );
    await start(tester);
    expect(find.byType(ReportButton), findsNothing);
    expect(LogHooks.instance.installed, isFalse);
    expect(NetworkCapture.instance.installed, isFalse);
    expect(platform.listening, isTrue);
    // Stream events arrive in a microtask after the current frame.
    platform.shakeController.add(null);
    await tester.pump();
    await tester.pump();
    expect(find.text(quoitPausedNotice), findsOneWidget);
    expect(find.byType(ReporterScreen), findsNothing);
    expect(debugQuoitCapture(), isNull);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text(quoitPausedNotice), findsNothing);
    Quoit.show();
    await tester.pump();
    expect(find.text(quoitPausedNotice), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('kill switch or self-disabled: still fully inert, no notice', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: false,
      blocked: true,
      ttl: Duration(minutes: 5),
    );
    await start(tester);
    expectInert(platform);
    Quoit.show();
    await tester.pump();
    expect(find.text(quoitPausedNotice), findsNothing);
  });

  testWidgets('no config yet: inert, and start-up network capture is removed', (
    tester,
  ) async {
    // No override and no storage on this fake platform: no config can load.
    debugQuoitRemoteConfig = null;
    await start(tester);
    expectInert(platform);
    Quoit.show();
    await tester.pump();
    expect(find.byType(ReporterScreen), findsNothing);
  });

  testWidgets('enabled: everything the host app asked for runs', (
    tester,
  ) async {
    await start(tester);
    expect(find.byType(ReportButton), findsOneWidget);
    expect(platform.calls, contains('shakes.listen'));
    expect(LogHooks.instance.installed, isTrue);
    expect(NetworkCapture.instance.installed, isTrue);
  });

  testWidgets('upper bounds narrow what the host app asked for', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: true,
      ttl: Duration(days: 1),
      shake: false,
      button: false,
      logs: false,
      network: false,
    );
    await start(tester);
    expectInert(platform);
    // The reporter itself still works (Quoit.show() is the app's call).
    Quoit.show();
    await waitForReporter(tester);
    expect(find.byType(ReporterScreen), findsOneWidget);
  });

  testWidgets('screenshot off: the reporter opens without a capture', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: true,
      ttl: Duration(days: 1),
      screenshot: false,
    );
    await start(tester);
    Quoit.show();
    await waitForReporter(tester);
    expect(find.byType(ReporterScreen), findsOneWidget);
    expect(debugQuoitCapture(), isNull);
  });
}
