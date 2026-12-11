// ignore_for_file: avoid_print, these tests exercise print() capture.

import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/buffers/log_hooks.dart';
import 'package:quoit/src/buffers/tap_recorder.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/recording_platform.dart';
import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';

void main() {
  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
  });

  group('LogBuffer', () {
    test('bounded by count', () {
      final b = LogBuffer.instance..recording = true;
      for (var i = 0; i < maxLogEntries + 100; i++) {
        b.add(RawLog(DateTime(2026), 'line $i'));
      }
      expect(b.length, maxLogEntries);
      expect((b.freeze().first as RawLog).message, 'line 100');
    });

    test('bounded by bytes; messages truncated at write', () {
      final b = LogBuffer.instance..recording = true;
      for (var i = 0; i < 400; i++) {
        b.add(RawLog(DateTime(2026), 'x' * 10000));
      }
      expect(b.bytes, lessThanOrEqualTo(maxLogBytes));
      expect(
        (b.freeze().last as RawLog).message.length,
        c.ContractLimits.maxLogMessage,
      );
    });

    test('truncation never splits an emoji', () {
      final e = RawLog(DateTime(2026), '😀' * 2000);
      expect(
        e.message.length,
        lessThanOrEqualTo(c.ContractLimits.maxLogMessage),
      );
      expect(utf8.decode(utf8.encode(e.message)), e.message);
      expect(e.message.endsWith('😀'), isTrue);
    });

    test('records nothing while not recording', () {
      LogBuffer.instance.add(RawLog(DateTime(2026), 'x'));
      expect(LogBuffer.instance.length, 0);
    });
  });

  group('LogHooks chain to the previous handlers', () {
    late DebugPrintCallback originalPrint;
    late FlutterExceptionHandler? originalFlutterError;
    late ErrorCallback? originalPlatformError;
    setUp(() {
      originalPrint = debugPrint;
      originalFlutterError = FlutterError.onError;
      originalPlatformError = PlatformDispatcher.instance.onError;
      LogBuffer.instance.recording = true;
    });
    tearDown(() {
      LogHooks.instance.uninstall();
      debugPrint = originalPrint;
      FlutterError.onError = originalFlutterError;
      PlatformDispatcher.instance.onError = originalPlatformError;
    });

    test('debugPrint: recorded, then passed on unchanged', () {
      final printed = <(String?, int?)>[];
      debugPrint = (m, {wrapWidth}) => printed.add((m, wrapWidth));
      LogHooks.instance.install();
      debugPrint('hello', wrapWidth: 40);
      expect(printed, [('hello', 40)]);
      expect((LogBuffer.instance.freeze().single as RawLog).message, 'hello');
    });

    test('FlutterError.onError: previous handler gets the same details', () {
      final seen = <FlutterErrorDetails>[];
      FlutterError.onError = seen.add;
      LogHooks.instance.install();
      final details = FlutterErrorDetails(exception: StateError('boom'));
      FlutterError.onError!(details);
      expect(seen.single, same(details));
      final e = LogBuffer.instance.freeze().single as RawError;
      expect((e.errorType, e.source), ('StateError', c.LogSource.flutterError));
    });

    test('PlatformDispatcher.onError: returns the previous result', () {
      for (final previous in [true, false]) {
        PlatformDispatcher.instance.onError = (_, _) => previous;
        LogHooks.instance.install();
        expect(
          PlatformDispatcher.instance.onError!(
            StateError('x'),
            StackTrace.empty,
          ),
          previous,
        );
        LogHooks.instance.uninstall();
      }
    });

    test('PlatformDispatcher.onError: never swallows when there is none', () {
      PlatformDispatcher.instance.onError = null;
      LogHooks.instance.install();
      expect(
        PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
        isFalse,
      );
    });

    test('re-install after the host wrapped our hooks never loops', () {
      // The host wraps each hook after us (as crash reporters do), calling
      // what was there before. Then the SDK reconfigures: uninstall + install.
      var hostPrints = 0;
      var hostFlutterErrors = 0;
      var hostPlatformErrors = 0;
      debugPrint = (m, {wrapWidth}) {};
      PlatformDispatcher.instance.onError = (_, _) => false;
      LogHooks.instance.install();

      final ourPrint = debugPrint;
      debugPrint = (m, {wrapWidth}) {
        hostPrints++;
        ourPrint(m, wrapWidth: wrapWidth);
      };
      final ourFlutterError = FlutterError.onError!;
      FlutterError.onError = (d) {
        hostFlutterErrors++;
        ourFlutterError(d);
      };
      final ourPlatformError = PlatformDispatcher.instance.onError!;
      PlatformDispatcher.instance.onError = (e, s) {
        hostPlatformErrors++;
        return ourPlatformError(e, s);
      };

      LogHooks.instance
        ..uninstall()
        ..install();
      LogBuffer.instance.clear();

      debugPrint('once');
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('e')));
      PlatformDispatcher.instance.onError!(StateError('u'), StackTrace.empty);
      expect((hostPrints, hostFlutterErrors, hostPlatformErrors), (1, 1, 1));
      expect(LogBuffer.instance.length, 3, reason: 'recorded once each');
    });

    test('uninstall restores, but keeps a handler the host set later', () {
      void hostPrint(String? m, {int? wrapWidth}) {}
      LogHooks.instance.install();
      FlutterError.onError = (_) {}; // host replaces after us
      final hostHandler = FlutterError.onError;
      debugPrint = hostPrint;
      LogHooks.instance.uninstall();
      expect(identical(FlutterError.onError, hostHandler), isTrue);
      expect(identical(debugPrint, hostPrint), isTrue);
      expect(PlatformDispatcher.instance.onError, originalPlatformError);
    });
  });

  group('print() in Quoit.runZoned', () {
    late DebugPrintCallback originalPrint;
    late List<String> console;
    setUp(() {
      originalPrint = debugPrint;
      console = [];
      LogBuffer.instance.recording = true;
    });
    tearDown(() {
      LogHooks.instance.uninstall();
      debugPrint = originalPrint;
    });

    /// Runs [body] in Quoit's zone, inside a zone standing in for the
    /// console.
    void zoned(void Function() body) => runZoned(
      () => Quoit.runZoned(body),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => console.add(line),
      ),
    );

    List<String> recorded() => [
      for (final e in LogBuffer.instance.freeze()) (e as RawLog).message,
    ];

    test('recorded once and still printed', () {
      LogHooks.instance.install();
      zoned(() => print('cart total 0'));
      expect(recorded(), ['cart total 0']);
      expect(console, ['cart total 0']);
    });

    test('debugPrint ending in print() is recorded once', () {
      debugPrint = debugPrintThrottled;
      LogHooks.instance.install();
      zoned(() {
        debugPrint('one\ntwo');
        debugPrint('a long line to wrap', wrapWidth: 8);
      });
      expect(recorded(), ['one\ntwo', 'a long line to wrap']);
      expect(console, ['one', 'two', 'a long', 'line to', 'wrap']);
    });

    test('nothing recorded while the hooks are off', () {
      zoned(() => print('x'));
      expect(recorded(), isEmpty);
      expect(console, ['x']);
    });

    test('while the buffer is off, lines are printed, not kept', () {
      LogHooks.instance.install();
      LogBuffer.instance.recording = false;
      zoned(() => print('y'));
      expect(recorded(), isEmpty);
      expect(console, ['y']);
    });
  });

  group('through Quoit', () {
    late InMemorySubmitter submitter;
    setUp(() {
      submitter = InMemorySubmitter();
      quoitSubmitter = submitter.call;
    });
    tearDown(() => quoitSubmitter = null);

    Widget app({
      QuoitOptions options = const QuoitOptions(shake: QuoitShake.off),
    }) => Quoit(
      projectKey: _key,
      endpoint: 'http://localhost:8787',
      options: options,
      child: MaterialApp(
        navigatorObservers: [QuoitNavigatorObserver()],
        routes: {
          '/': (_) => const Text('home'),
          '/checkout': (_) => const _CheckoutScreen(),
        },
      ),
    );

    testWidgets('a report carries redacted logs, errors and navigation', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      await tester.pump(); // hooks install after the first frame
      debugPrint('user ada@example.com opened checkout');
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.pushNamed(
          '/checkout',
          arguments: {'card': '4111111111111111'},
        ),
      );
      await tester.pumpAndSettle();
      FlutterError.reportError(
        FlutterErrorDetails(exception: StateError('total mismatch')),
      );
      tester.takeException();

      Quoit.show();
      await waitForReporter(tester);
      debugPrint('logged while annotating'); // after the trigger: excluded
      await tester.enterText(
        find.widgetWithText(TextField, 'What went wrong?'),
        'wrong total',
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
      final ndjson = utf8.decode(draft.logsNdjson!);
      expect(ndjson.endsWith('\n'), isTrue);
      final entries = [
        for (final line in const LineSplitter().convert(ndjson))
          c.LogEntryV1.fromJson(jsonDecode(line)),
      ];
      expect(entries.whereType<c.LogLineV1>().map((e) => e.message), [
        'user [redacted] opened checkout',
      ]);
      expect(entries.whereType<c.ErrorLineV1>().single.errorType, 'StateError');
      final nav = entries.whereType<c.NavigationLineV1>().last;
      expect(
        (nav.action, nav.route, nav.previousRoute),
        (c.NavigationAction.push, '/checkout', '/'),
      );
      expect(
        ndjson,
        isNot(contains('4111')),
        reason: 'route arguments are never recorded',
      );
      expect(draft.currentRoute, '/checkout');
      expect(
        draft.screen,
        '_CheckoutScreen',
        reason: 'found without the navigator observer',
      );
      expect(draft.logScrubbers, contains(c.LogScrubber.email));
      expect(draft.rulesVersion, 'builtin-4');
    });

    Future<List<c.LogEntryV1>> sendAndRead(WidgetTester tester) async {
      await tester.enterText(
        find.widgetWithText(TextField, 'What went wrong?'),
        'wrong total',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      final bytes = submitter.drafts.single.logsNdjson;
      if (bytes == null) return const []; // nothing captured: no logs asset
      final ndjson = utf8.decode(bytes);
      return [
        for (final line in const LineSplitter().convert(ndjson))
          c.LogEntryV1.fromJson(jsonDecode(line)),
      ];
    }

    Widget tapApp({bool showButton = false}) => Quoit(
      projectKey: _key,
      endpoint: 'http://localhost:8787',
      options: QuoitOptions(shake: QuoitShake.off, showButton: showButton),
      child: MaterialApp(
        routes: {
          '/': (_) => const _CartScreen(),
          '/checkout': (_) => const _CheckoutScreen(),
        },
      ),
    );

    testWidgets('taps reach the report, naming the screen they were on', (
      tester,
    ) async {
      await tester.pumpWidget(tapApp());
      await tester.pump(); // recording starts after the first frame
      debugPrint('cart loaded');
      await tester.tap(find.text('Go to checkout'));
      await tester.pumpAndSettle();
      expect(find.text('checkout'), findsOneWidget);

      Quoit.show();
      await waitForReporter(tester);
      final entries = await sendAndRead(tester);
      final tap = entries.whereType<c.TapLineV1>().single;
      expect(
        (tap.target, tap.label, tap.screen),
        (
          'ElevatedButton',
          'Go to checkout',
          '_CartScreen',
        ),
      );
      expect(
        entries.indexOf(tap),
        greaterThan(
          entries.indexWhere((e) => e is c.LogLineV1),
        ),
        reason: 'merged with the logs by time',
      );
    });

    testWidgets("taps on the SDK's own button are not the app's", (
      tester,
    ) async {
      await tester.pumpWidget(tapApp(showButton: true));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Report a bug'));
      await waitForReporter(tester);
      final entries = await sendAndRead(tester);
      expect(entries.whereType<c.TapLineV1>(), isEmpty);
    });

    testWidgets('a failing describer never reaches the app', (tester) async {
      await tester.pumpWidget(tapApp());
      await tester.pump();
      TapRecorder.instance.install((_) => throw StateError('boom'));
      await tester.tap(find.text('Go to checkout'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(QuoitRuntime.instance.failures, contains('tap: StateError'));
    });

    testWidgets('dispose removes the pointer route', (tester) async {
      await tester.pumpWidget(tapApp());
      await tester.pump();
      expect(TapRecorder.instance.installed, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(TapRecorder.instance.installed, isFalse);
    });

    testWidgets('custom rules are reported in the rules version', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          options: const QuoitOptions(
            shake: QuoitShake.off,
            redaction: QuoitRedaction(keys: {'iban'}),
          ),
        ),
      );
      Quoit.show();
      await waitForReporter(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'What went wrong?'),
        'x',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(submitter.drafts.single.rulesVersion, 'builtin-4+custom');
    });
  });

  testWidgets(
    "unmounting restores every handler (host apps' own widget tests stay "
    'green)',
    (tester) async {
      final print0 = debugPrint;
      final flutterError0 = FlutterError.onError;
      final platformError0 = PlatformDispatcher.instance.onError;
      await tester.pumpWidget(
        const Quoit(
          projectKey: _key,
          endpoint: 'http://localhost:8787',
          child: SizedBox(),
        ),
      );
      await tester.pump();
      expect(LogHooks.instance.installed, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(identical(debugPrint, print0), isTrue);
      expect(identical(FlutterError.onError, flutterError0), isTrue);
      expect(
        identical(PlatformDispatcher.instance.onError, platformError0),
        isTrue,
      );
    },
  );

  testWidgets('disabled SDK never hooks anything', (tester) async {
    await tester.pumpWidget(
      const Quoit(
        projectKey: _key,
        endpoint: 'http://localhost:8787',
        options: QuoitOptions(enabled: false),
        child: SizedBox(),
      ),
    );
    await tester.pump();
    expect(LogHooks.instance.installed, isFalse);
  });

  group('current route', () {
    late InMemorySubmitter submitter;
    setUp(() {
      submitter = InMemorySubmitter();
      quoitSubmitter = submitter.call;
    });
    tearDown(() => quoitSubmitter = null);

    Future<String?> reportRoute(WidgetTester tester) async {
      Quoit.show();
      await waitForReporter(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'What went wrong?'),
        'x',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      for (var i = 0; i < 100 && submitter.drafts.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      return submitter.drafts.single.currentRoute;
    }

    Widget app() => Quoit(
      projectKey: _key,
      endpoint: 'http://localhost:8787',
      options: const QuoitOptions(shake: QuoitShake.off),
      child: MaterialApp(
        navigatorObservers: [QuoitNavigatorObserver()],
        routes: {'/': (_) => const Text('home')},
      ),
    );

    testWidgets('the initial route counts, without any navigation', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      expect(await reportRoute(tester), '/');
    });

    testWidgets('an unnamed dialog on top keeps the named route', (
      tester,
    ) async {
      await tester.pumpWidget(app());
      unawaited(
        showDialog<void>(
          context: tester.element(find.text('home')),
          builder: (_) => const Text('dialog'),
        ),
      );
      await tester.pumpAndSettle();
      expect(await reportRoute(tester), '/');
    });
  });

  testWidgets(
    'rebuilding with an equal identified reporter changes nothing (logs, '
    'storage, shake)',
    (tester) async {
      final platform = RecordingPlatform();
      final previous = QuoitPlatform.instance;
      QuoitPlatform.instance = platform;
      addTearDown(() => QuoitPlatform.instance = previous);
      Widget app(String user) => Quoit(
        projectKey: _key,
        endpoint: 'http://localhost:8787',
        // Not const, as in a real app: a new but equal object on each build.
        reporter: QuoitReporter.identified(userId: user),
        child: const SizedBox(),
      );
      await tester.pumpWidget(app('u-1'));
      await tester.pump();
      debugPrint('before rebuild');
      await tester.pumpWidget(app('u-1'));
      await tester.pump();
      expect(LogBuffer.instance.length, 1, reason: 'buffer not cleared');
      expect(
        platform.calls.where((c) => c == 'supportDirectory'),
        hasLength(1),
      );
      expect(platform.calls.where((c) => c == 'shakes.listen'), hasLength(1));

      // A different but valid user also needs nothing.
      await tester.pumpWidget(app('u-2'));
      await tester.pump();
      expect(LogBuffer.instance.length, 1);
    },
  );
}

class _CheckoutScreen extends StatelessWidget {
  const _CheckoutScreen();

  @override
  Widget build(BuildContext context) => const Text('checkout');
}

class _CartScreen extends StatelessWidget {
  const _CartScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        onPressed: () => Navigator.of(context).pushNamed('/checkout'),
        child: const Text('Go to checkout'),
      ),
    ),
  );
}
