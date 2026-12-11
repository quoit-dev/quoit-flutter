// Proxy for the SDK host-safety budgets. See README.md in this directory.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/runtime.dart';

import '../support/recording_platform.dart';

const _key = 'pk_test_abcdefghijklmnop';

Widget _hostApp() => MaterialApp(
  home: Scaffold(
    body: ListView(
      children: [for (var i = 0; i < 50; i++) ListTile(title: Text('Row $i'))],
    ),
  ),
);

Widget _wrapped() => Quoit(
  projectKey: _key,
  endpoint: 'http://localhost:8787',
  child: _hostApp(),
);

class _RecordingHttpOverrides extends HttpOverrides {
  int created = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    throw StateError('Quoit must not open network connections at start-up');
  }
}

/// Records every platform channel used while [body] runs.
Future<List<String>> _channelsUsed(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final channels = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger
    ..allMessagesHandler = (channel, handler, message) {
      channels.add(channel);
      return handler?.call(message);
    };
  try {
    await body();
  } finally {
    messenger.allMessagesHandler = null;
  }
  return channels;
}

int _elementCount(WidgetTester tester) => tester.allElements.length;

void main() {
  setUp(QuoitRuntime.reset);

  testWidgets('no network at start-up or while idle', (tester) async {
    final overrides = _RecordingHttpOverrides();
    await HttpOverrides.runZoned(
      () async {
        await tester.pumpWidget(_wrapped());
        await tester.pump(const Duration(seconds: 5));
      },
      createHttpClient: overrides.createHttpClient,
    );
    expect(overrides.created, 0);
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  testWidgets('no platform-channel traffic beyond the bare app', (
    tester,
  ) async {
    final bare = await _channelsUsed(tester, () async {
      await tester.pumpWidget(_hostApp());
      await tester.pump(const Duration(seconds: 1));
    });
    await tester.pumpWidget(const SizedBox());
    final wrapped = await _channelsUsed(tester, () async {
      await tester.pumpWidget(_wrapped());
      await tester.pump(const Duration(seconds: 1));
    });
    // Since slice 7, one call on the SDK's own channel after the first frame:
    // the storage lookup for the upload queue (pinned by the gate below).
    expect(
      wrapped.toSet().difference(bare.toSet()),
      anyOf(isEmpty, equals({'dev.quoit/platform'})),
    );
  });

  testWidgets('idle SDK schedules no frames and leaves no timers', (
    tester,
  ) async {
    await tester.pumpWidget(_wrapped());
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
    // flutter_test fails the test if any Timer is still pending here.
  });

  // Budget: at most 2 elements. They are Quoit
  // itself and a Stack that keeps the host app at a fixed position, so
  // showing the reporter never remounts it. No further wrapper fits.
  testWidgets('wrapper adds at most two elements', (tester) async {
    await tester.pumpWidget(_hostApp());
    final bare = _elementCount(tester);
    await tester.pumpWidget(_wrapped());
    final wrapped = _elementCount(tester);
    expect(wrapped - bare, lessThanOrEqualTo(2));
  });

  testWidgets('rebuild cost is within noise of the bare app (loose proxy)', (
    tester,
  ) async {
    Future<Duration> measure(Widget Function() app) async {
      final sw = Stopwatch();
      for (var i = 0; i < 60; i++) {
        await tester.pumpWidget(KeyedSubtree(key: ValueKey(i), child: app()));
        sw.start();
        await tester.pump();
        sw.stop();
      }
      return sw.elapsed;
    }

    await measure(_hostApp); // warm-up
    final bare = await measure(_hostApp);
    final wrapped = await measure(_wrapped);
    final perFrameOverheadMs =
        (wrapped - bare).inMicroseconds /
        60 /
        Duration.microsecondsPerMillisecond;
    // Budget is 1 ms/frame on device; this only catches gross regressions.
    expect(perFrameOverheadMs, lessThan(1.0));
  });

  // Gate changed in M1 slice 3: a shake listener must stay subscribed while
  // the app is idle, so "never touched" became these exact rules.
  group('native layer', () {
    late RecordingPlatform recording;
    late QuoitPlatform previous;
    setUp(() {
      previous = QuoitPlatform.instance;
      recording = RecordingPlatform();
      QuoitPlatform.instance = recording;
    });
    tearDown(() => QuoitPlatform.instance = previous);

    testWidgets('untouched until the first frame has been produced', (
      tester,
    ) async {
      await tester.pumpWidget(_wrapped());
      // Only after the frame was built, laid out, painted and handed to the
      // engine, i.e. from post-frame callbacks or later, never during it.
      expect(
        recording.phases,
        everyElement(
          isIn([SchedulerPhase.postFrameCallbacks, SchedulerPhase.idle]),
        ),
      );
    });

    testWidgets('afterwards: the storage lookup and one shake subscription, '
        'nothing else (debug build, shake auto)', (tester) async {
      await tester.pumpWidget(_wrapped());
      await tester.pump(const Duration(seconds: 5));
      expect(recording.calls.toSet(), {'supportDirectory', 'shakes.listen'});
      expect(recording.calls, hasLength(2));
    });

    testWidgets('shake off: only the storage lookup', (tester) async {
      await tester.pumpWidget(
        Quoit(
          projectKey: _key,
          endpoint: 'http://localhost:8787',
          options: const QuoitOptions(shake: QuoitShake.off),
          child: _hostApp(),
        ),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(recording.calls, ['supportDirectory']);
    });
  });

  // Logging must stay cheap with the SDK's hook in front of debugPrint: an
  // O(1) append, no regex (redaction runs only when a report is made).
  testWidgets('debugPrint overhead stays small (loose proxy)', (tester) async {
    final original = debugPrint;
    debugPrint = (m, {wrapWidth}) {};
    try {
      Duration time() {
        final sw = Stopwatch()..start();
        for (var i = 0; i < 10000; i++) {
          debugPrint('user ada@example.com did thing $i');
        }
        return sw.elapsed;
      }

      time(); // warm-up
      final bare = time();
      await tester.pumpWidget(_wrapped());
      await tester.pump(); // hooks install after the first frame
      final hooked = time();
      final perCallUs = (hooked - bare).inMicroseconds / 10000;
      expect(perCallUs, lessThan(20));
      await tester.pumpWidget(const SizedBox());
    } finally {
      debugPrint = original;
    }
  });
}
