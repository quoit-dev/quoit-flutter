import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/reporter.dart';

import '../support/recording_platform.dart';
import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';

/// Host app with state of its own: a counter and a pushed route.
class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int count = 0;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Column(
          children: [
            Text('count $count'),
            TextButton(
              onPressed: () => setState(() => count++),
              child: const Text('inc'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('details')),
                ),
              ),
              child: const Text('push'),
            ),
          ],
        ),
      ),
    ),
  );
}

late RecordingPlatform platform;

/// Native calls other than the storage lookup, which every configured
/// Quoit makes once after the first frame (upload queue, slice 7).
List<String> _nativeCalls() =>
    platform.calls.where((c) => c != 'supportDirectory').toList();

Widget _app({
  QuoitOptions options = const QuoitOptions(),
  Widget child = const _Host(),
}) => Quoit(
  projectKey: _key,
  endpoint: 'http://localhost:8787',
  options: options,
  child: child,
);

/// Lets the post-first-frame idle task run.
Future<void> _settleStartup(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 50));

/// Delivers a shake. Stream events arrive in a microtask after the current
/// frame, so a second pump renders the result.
Future<void> _shake(WidgetTester tester) async {
  platform.shakeController.add(null);
  await waitForReporter(tester);
}

void main() {
  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    platform = RecordingPlatform();
    QuoitPlatform.instance = platform;
  });

  group('shake subscription', () {
    testWidgets('starts only after the first frame', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      // Debug build + auto: on, decided without asking for the install source.
      expect(_nativeCalls(), ['shakes.listen']);
      expect(
        platform.phases,
        everyElement(SchedulerPhase.postFrameCallbacks),
      );
    });

    testWidgets('off: the native layer is never touched', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(shake: QuoitShake.off)),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(_nativeCalls(), isEmpty);
    });

    testWidgets('devices without an accelerometer never subscribe', (
      tester,
    ) async {
      QuoitPlatform.instance = platform = RecordingPlatform(
        supportsShake: false,
      );
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(seconds: 5));
      expect(_nativeCalls(), isEmpty);
    });

    testWidgets('paused in the background, resumed in the foreground', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(platform.listening, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(platform.listening, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(platform.listening, isTrue);
    });

    testWidgets('cancelled on dispose', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      await tester.pumpWidget(const SizedBox());
      expect(platform.listening, isFalse);
      expect(platform.calls.last, 'shakes.cancel');
    });

    testWidgets('switching shake off cancels; equal options do not '
        'resubscribe', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      // A new but equal (non-const) options object: no churn.
      // ignore: prefer_const_constructors, testing value equality on purpose.
      await tester.pumpWidget(_app(options: QuoitOptions()));
      await _settleStartup(tester);
      expect(_nativeCalls(), ['shakes.listen']);

      await tester.pumpWidget(
        _app(options: const QuoitOptions(shake: QuoitShake.off)),
      );
      expect(platform.listening, isFalse);
    });

    testWidgets('sensitivity sets the detector; a change listens again', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(platform.shakeTunings, [(thresholdG: 2.7, requiredPeaks: 2)]);

      await tester.pumpWidget(
        _app(
          options: const QuoitOptions(
            shakeSensitivity: QuoitShakeSensitivity.low,
          ),
        ),
      );
      await _settleStartup(tester);
      expect(platform.shakeTunings.last, (thresholdG: 3.2, requiredPeaks: 3));
      expect(platform.listening, isTrue);
      await _shake(tester);
      expect(find.text('Report a bug'), findsOneWidget);
    });

    testWidgets('disabled SDK never subscribes', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(enabled: false)),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(_nativeCalls(), isEmpty);
    });
  });

  group('opening the reporter', () {
    testWidgets('a shake opens it; further shakes while open are ignored', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      await _shake(tester);
      expect(find.byType(ReporterScreen), findsOneWidget);
      await _shake(tester);
      expect(find.byType(ReporterScreen), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);
    });

    testWidgets('after the circuit breaker trips, shakes do nothing', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      QuoitRuntime.instance.disable('test');
      await _shake(tester);
      expect(find.byType(ReporterScreen), findsNothing);
      expect(platform.listening, isFalse);
    });

    testWidgets('the host app keeps its state and navigation', (tester) async {
      await tester.pumpWidget(_app());
      await tester.tap(find.text('inc'));
      await tester.pump();
      await tester.tap(find.text('push'));
      await tester.pumpAndSettle();
      expect(find.text('details'), findsOneWidget);

      Quoit.show();
      await waitForReporter(tester);
      expect(find.byType(ReporterScreen), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();

      expect(find.text('details'), findsOneWidget, reason: 'route kept');
      Navigator.of(tester.element(find.text('details'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('count 1'), findsOneWidget, reason: 'state kept');
    });

    testWidgets('system back closes the reporter, not the host route', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await tester.tap(find.text('push'));
      await tester.pumpAndSettle();
      Quoit.show();
      await waitForReporter(tester);

      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(find.byType(ReporterScreen), findsNothing);
      expect(find.text('details'), findsOneWidget);
    });

    testWidgets('show() does nothing when the SDK is disabled', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(enabled: false)),
      );
      Quoit.show();
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);
    });
  });

  group('floating button', () {
    testWidgets('hidden by default', (tester) async {
      await tester.pumpWidget(_app());
      expect(find.byType(ReportButton), findsNothing);
    });

    testWidgets('tap opens the reporter; drag moves it', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(showButton: true)),
      );
      await tester.pump(); // the remote config applies after the first frame
      final button = find.byType(ReportButton);
      final before = tester.getTopLeft(button);
      await tester.drag(button, const Offset(-100, -100));
      await tester.pump();
      expect(tester.getTopLeft(button), isNot(before));

      await tester.tap(button);
      await waitForReporter(tester);
      expect(find.byType(ReporterScreen), findsOneWidget);
      expect(button, findsNothing, reason: 'hidden while reporting');
    });

    testWidgets('does not block taps on the host app', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(showButton: true)),
      );
      await tester.tap(find.text('inc'));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
    });
  });

  group('works above any app widget', () {
    final hosts = <String, Widget>{
      'MaterialApp': const MaterialApp(home: Text('host')),
      'CupertinoApp': const CupertinoApp(home: Text('host')),
      'WidgetsApp': WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => const Text('host'),
      ),
    };
    for (final MapEntry(key: name, value: host) in hosts.entries) {
      testWidgets(name, (tester) async {
        await tester.pumpWidget(
          _app(options: const QuoitOptions(showButton: true), child: host),
        );
        await tester.pump(); // the remote config applies after the first frame
        expect(find.byType(ReportButton), findsOneWidget);
        Quoit.show();
        await waitForReporter(tester);
        expect(find.byType(ReporterScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.text('host'), findsOneWidget);
      });
    }
  });

  group('after the circuit breaker trips (no shake needed)', () {
    testWidgets('the sensor is released immediately', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      QuoitRuntime.instance.disable('test');
      expect(platform.listening, isFalse);
    });

    testWidgets('the reporter and button disappear', (tester) async {
      await tester.pumpWidget(
        _app(options: const QuoitOptions(showButton: true)),
      );
      Quoit.show();
      await waitForReporter(tester);
      QuoitRuntime.instance.disable('test');
      await tester.pump();
      expect(find.byType(ReportLayer), findsNothing);
    });

    testWidgets('lifecycle changes never re-subscribe', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      QuoitRuntime.instance.disable('test');
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(platform.listening, isFalse);
    });

    testWidgets('dispose still tears everything down', (tester) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      QuoitRuntime.instance.disable('test');
      await tester.pumpWidget(const SizedBox());
      expect(platform.listening, isFalse);
      // No observer left behind: back is no longer consumed by the SDK.
      expect(await tester.binding.handlePopRoute(), isFalse);
    });
  });

  group('profile/release builds (shake auto)', () {
    setUp(() => debugBuildModeIsDebugOverride = false);
    tearDown(() => debugBuildModeIsDebugOverride = null);

    testWidgets('Google Play: asks for the install source, never subscribes', (
      tester,
    ) async {
      platform.source = InstallSource.googlePlay;
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(_nativeCalls(), ['installSource']);
      expect(platform.listening, isFalse);
    });

    testWidgets('TestFlight: install source, then one subscription', (
      tester,
    ) async {
      platform.source = InstallSource.testFlight;
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(_nativeCalls(), ['installSource', 'shakes.listen']);
    });

    testWidgets('the install source is fetched once per process', (
      tester,
    ) async {
      platform.source = InstallSource.testFlight;
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(platform.calls.where((c) => c == 'installSource'), hasLength(1));
    });

    testWidgets('a config change while the answer is pending wins', (
      tester,
    ) async {
      final pending = platform.pendingSource = Completer<InstallSource>();
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      expect(_nativeCalls(), ['installSource']);
      await tester.pumpWidget(
        _app(options: const QuoitOptions(shake: QuoitShake.off)),
      );
      pending.complete(InstallSource.testFlight);
      await _settleStartup(tester);
      expect(platform.listening, isFalse);
    });
  });

  group('robustness', () {
    for (final size in [const Size(20, 20), Size.zero]) {
      testWidgets('the button never throws in a ${size.width}x${size.height} '
          'window', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // An empty host: only the SDK's layout is under test here.
        await tester.pumpWidget(
          _app(
            options: const QuoitOptions(showButton: true),
            child: const SizedBox(),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('toggling showButton does not re-subscribe the sensor', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _settleStartup(tester);
      await tester.pumpWidget(
        _app(options: const QuoitOptions(showButton: true)),
      );
      await _settleStartup(tester);
      expect(_nativeCalls(), ['shakes.listen']);
      expect(find.byType(ReportButton), findsOneWidget);
    });
  });
}
