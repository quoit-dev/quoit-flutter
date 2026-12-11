import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/verification_card.dart';

import '../support/recording_platform.dart';
import 'pngs.dart';

/// The verification loop on the device (ADR-0014), against a loopback server.
void main() {
  late HttpServer server;
  late Directory dir;
  late RecordingPlatform platform;
  late List<String> requests;
  late List<String> answers;
  late Map<String, Object?>? pending;

  /// Requests the server has finished answering.
  var responded = 0;

  /// The screenshot the server returns (null: 404).
  Uint8List? screenshot;

  /// When set, the pending check waits for it before answering.
  Completer<void>? holdCheck;

  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    requests = [];
    answers = [];
    responded = 0;
    screenshot = null;
    holdCheck = null;
    pending = {
      'attempt_id': '5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69',
      'report_id': '01928f3e-7b1a-7c3d-9e4f-000000000001',
      'delivery': 'build_link',
      'build_url': 'https://dist.example/b/9',
      'description': 'Checkout does nothing',
      'reported_build_number': '230',
      'has_screenshot': false,
    };
    dir = Directory.systemTemp.createTempSync('quoit-verify-widget');
  });
  tearDown(() {
    debugQuoitRemoteConfig = RemoteConfig.allowAll;
    debugQuoitNow = null;
    dir.deleteSync(recursive: true);
  });

  /// Lets requests in flight finish, so no timer outlives the test: waits
  /// until the server answered every request, then lets the client read it.
  Future<void> drain(WidgetTester tester) async {
    bool answerSaved() {
      try {
        return File(
          '${dir.path}/verification',
        ).readAsStringSync().contains('"answer"');
      } on Object {
        return false;
      }
    }

    for (
      var i = 0;
      i < 400 && (responded < requests.length || answerSaved());
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    // Short UI timers (a button's press highlight) end in fake time.
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// A widget test that lets requests finish before its end.
  void testVerify(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        await drain(tester);
      });

  Future<void> serve(WidgetTester tester) => tester.runAsync(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((req) async {
        final body = await utf8.decodeStream(req);
        requests.add('${req.method} ${req.uri.path}');
        if (req.method == 'POST') {
          answers.add(body);
          req.response.statusCode = 202;
        } else if (req.uri.path == '/v1/verification' && pending != null) {
          await holdCheck?.future;
          req.response.write(jsonEncode(pending));
        } else if (req.uri.path.endsWith('/screenshot') && screenshot != null) {
          req.response.add(screenshot!);
        } else {
          req.response.statusCode = req.uri.path == '/v1/verification'
              ? 204
              : 404;
        }
        await req.response.close();
        responded++;
      });
  });

  /// Starts the SDK on build [build]; [reportedDaysAgo] null: never reported.
  Future<void> start(
    WidgetTester tester, {
    String build = '231',
    int? reportedDaysAgo = 2,
    bool verification = true,
    Widget host = const MaterialApp(home: Text('host')),
    QuoitFixInstaller? installer,
  }) async {
    await serve(tester);
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
    if (reportedDaysAgo != null) {
      final at = DateTime.now().subtract(Duration(days: reportedDaysAgo));
      File(
        '${dir.path}/last_report_sent',
      ).writeAsStringSync('${at.millisecondsSinceEpoch}');
    }
    platform = RecordingPlatform(
      directory: dir.path,
      app: AppInfo(appId: 'test.app', version: '1.0.0', buildNumber: build),
    );
    QuoitPlatform.instance = platform;
    await tester.pumpWidget(
      Quoit(
        projectKey: 'pk_test_abcdefghijklmnop',
        endpoint: 'http://127.0.0.1:${server.port}',
        options: QuoitOptions(verification: verification),
        fixInstaller: installer,
        child: host,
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
    await tester.pump();
  }

  bool shown(String text) => find.text(text).evaluate().isNotEmpty;

  /// Waits for [text], then for the card's fade-in (taps are ignored
  /// meanwhile).
  Future<void> showsCard(WidgetTester tester, String text) async {
    await settle(tester, () => shown(text));
    expect(find.text(text), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testVerify('on a new build: asks; "Fixed" is sent and the card goes', (
    tester,
  ) async {
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    expect(find.textContaining('Checkout does nothing'), findsOneWidget);
    // The host app stays usable underneath.
    expect(find.text('host'), findsOneWidget);
    // Neither answer is pushed: both buttons have the same weight.
    Type kind(String label) => tester
        .widget(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              )
              .first,
        )
        .runtimeType;
    expect(kind('Fixed'), kind('Still broken'));
    expect(find.textContaining('Try it, then tell us'), findsOneWidget);
    // Labelled as test feedback, never with our product name.
    expect(find.text('Test feedback'), findsOneWidget);
    expect(find.textContaining('Bug-Loop'), findsNothing);
    expect(find.textContaining('Quoit'), findsNothing);
    await tester.tap(find.text('Fixed'));
    await settle(tester, () => answers.isNotEmpty);
    expect(answers.map(jsonDecode), [
      {'result': 'fixed'},
    ]);
    expect(find.text('Is this fixed?'), findsNothing);
  });

  testVerify('"Try it first" shrinks the question to a pill, and back', (
    tester,
  ) async {
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    await tester.tap(find.text('Try it first'));
    await tester.pump();
    // The card is gone; the app is usable; the pill waits at the edge.
    expect(find.text('Is this fixed?'), findsNothing);
    expect(find.text('Is it fixed?'), findsOneWidget);
    expect(find.text('host'), findsOneWidget);
    await settle(
      tester,
      () => File(
        '${dir.path}/verification',
      ).readAsStringSync().contains('"trying"'),
    );
    // Tapping the pill brings the question back, and the answer still works.
    await tester.tap(find.text('Is it fixed?'));
    await showsCard(tester, 'Is this fixed?');
    await tester.tap(find.text('Fixed'));
    await settle(tester, () => answers.isNotEmpty);
    expect(answers.map(jsonDecode), [
      {'result': 'fixed'},
    ]);
    expect(find.text('Is it fixed?'), findsNothing);
  });

  testVerify('after "Try it first", the next launch starts with the pill', (
    tester,
  ) async {
    File('${dir.path}/verification').writeAsStringSync(
      jsonEncode({'trying': '5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69'}),
    );
    await start(tester);
    await settle(tester, () => shown('Is it fixed?'));
    expect(find.text('Is it fixed?'), findsOneWidget);
    expect(find.text('Is this fixed?'), findsNothing);
  });

  testVerify('"Later" stores nothing: asked again on the next launch', (
    tester,
  ) async {
    await start(tester, build: '230');
    await showsCard(tester, 'A fix for your report is ready');
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('A fix for your report is ready'), findsNothing);
    final file = File('${dir.path}/verification');
    final saved = file.existsSync() ? file.readAsStringSync() : '';
    expect(saved, isNot(contains('snooze')));
  });

  testVerify('"Still broken": the note is redacted on the device', (
    tester,
  ) async {
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    await tester.tap(find.text('Still broken'));
    await tester.pump();
    await tester.enterText(
      find.byType(TextField),
      'still crashes, mail me at tester@example.com',
    );
    await tester.tap(find.text('Send'));
    await settle(tester, () => answers.isNotEmpty);
    final body = jsonDecode(answers.single) as Map<String, Object?>;
    expect(body['result'], 'still_broken');
    expect(body['note'], contains('still crashes'));
    expect(body['note'], isNot(contains('tester@example.com')));
  });

  testVerify('on the reported build: offers the new build link', (
    tester,
  ) async {
    await start(tester, build: '230');
    await showsCard(tester, 'A fix for your report is ready');
    expect(find.textContaining('dist.example'), findsOneWidget);
    await tester.tap(find.text('Get the new build'));
    await settle(tester, () => platform.opened.isNotEmpty);
    expect(platform.opened, [Uri.parse('https://dist.example/b/9')]);
    expect(find.text('A fix for your report is ready'), findsNothing);
    expect(answers, isEmpty);
  });

  testVerify('nothing waiting: no card', (tester) async {
    pending = null;
    await start(tester);
    await settle(tester, () => requests.isNotEmpty);
    expect(requests, ['GET /v1/verification']);
    expect(find.byType(Card), findsNothing);
  });

  testVerify('no request without a recent report', (tester) async {
    await start(tester, reportedDaysAgo: null);
    await settle(tester, () => false);
    expect(requests, isEmpty);
  });

  testVerify('no request when the option or the remote config is off', (
    tester,
  ) async {
    await start(tester, verification: false);
    await settle(tester, () => false);
    expect(requests, isEmpty);
  });

  testVerify('no request when the remote config does not allow it', (
    tester,
  ) async {
    debugQuoitRemoteConfig = const RemoteConfig(
      enabled: true,
      ttl: Duration(days: 1),
    );
    await start(tester);
    await settle(tester, () => false);
    expect(requests, isEmpty);
  });

  testVerify('taps outside the card reach the host app', (tester) async {
    var taps = 0;
    await start(
      tester,
      host: MaterialApp(
        home: Align(
          alignment: Alignment.topCenter,
          child: TextButton(
            onPressed: () => taps++,
            child: const Text('host button'),
          ),
        ),
      ),
    );
    await showsCard(tester, 'Is this fixed?');
    await tester.tap(find.text('host button'));
    expect(taps, 1);
  });

  testVerify('a tap during the fade-in is ignored', (tester) async {
    await start(tester);
    await settle(tester, () => shown('Is this fixed?'));
    await tester.tap(find.text('Fixed'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Is this fixed?'), findsOneWidget);
  });

  testVerify('the screenshot is shown small; a huge one is left out', (
    tester,
  ) async {
    pending = {...pending!, 'has_screenshot': true};
    screenshot = smallPng;
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    expect(requests, contains(endsWith('/screenshot')));
    final image = tester.widget<RawImage>(find.byType(RawImage));
    expect(image.image?.width, 40);
    expect(find.byType(Image), findsNothing); // nothing in the image cache
  });

  testVerify('an image declaring a huge size is never decoded', (tester) async {
    pending = {...pending!, 'has_screenshot': true};
    screenshot = hugePng;
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    expect(find.byType(RawImage), findsNothing);
  });

  testVerify(
    'turned off while the check is in flight: no card, no screenshot',
    (
      tester,
    ) async {
      pending = {...pending!, 'has_screenshot': true};
      screenshot = smallPng;
      holdCheck = Completer<void>();
      await start(tester);
      await settle(tester, () => requests.isNotEmpty);
      await tester.pumpWidget(
        Quoit(
          projectKey: 'pk_test_abcdefghijklmnop',
          endpoint: 'http://127.0.0.1:${server.port}',
          options: const QuoitOptions(verification: false),
          child: const MaterialApp(home: Text('host')),
        ),
      );
      holdCheck!.complete();
      await settle(tester, () => responded >= 1);
      await settle(tester, () => false);
      expect(find.text('Is this fixed?'), findsNothing);
      expect(requests, ['GET /v1/verification']);
    },
  );

  testVerify('the circuit breaker withdraws the card', (tester) async {
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    QuoitRuntime.instance.disable('test');
    await tester.pump();
    expect(find.text('Is this fixed?'), findsNothing);
  });

  /// Sends the app to the background and back, [away] apart.
  Future<void> awayFor(WidgetTester tester, Duration away) async {
    var clock = DateTime(2026, 12, 9, 12);
    debugQuoitNow = () => clock;
    final binding = tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(away);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  testVerify('back after 30 minutes or more: checks again; sooner: not', (
    tester,
  ) async {
    pending = null;
    await start(tester);
    await settle(tester, () => requests.isNotEmpty);
    expect(requests, ['GET /v1/verification']);
    await awayFor(tester, const Duration(minutes: 29));
    await settle(tester, () => false);
    expect(requests, hasLength(1));
    await awayFor(tester, const Duration(minutes: 31));
    await settle(tester, () => requests.length > 1);
    expect(requests, ['GET /v1/verification', 'GET /v1/verification']);
  });

  testVerify('"Later" on a new build offer: shown again after a long break', (
    tester,
  ) async {
    await start(tester, build: '230');
    await showsCard(tester, 'A fix for your report is ready');
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('A fix for your report is ready'), findsNothing);
    await awayFor(tester, const Duration(minutes: 45));
    await showsCard(tester, 'A fix for your report is ready');
  });

  testVerify('a pill whose fix is no longer waiting goes after a long break', (
    tester,
  ) async {
    File('${dir.path}/verification').writeAsStringSync(
      jsonEncode({'trying': '5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69'}),
    );
    await start(tester);
    await settle(tester, () => shown('Is it fixed?'));
    // Recorded as no_answer, withdrawn or replaced meanwhile.
    pending = null;
    await awayFor(tester, const Duration(days: 9));
    await settle(tester, () => !shown('Is it fixed?'));
    expect(find.text('Is it fixed?'), findsNothing);
    expect(find.text('Is this fixed?'), findsNothing);
  });

  testVerify('a recheck keeps the same question as it is, note and all', (
    tester,
  ) async {
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    // Tried first, then opened again from the pill: not shrunk back.
    await tester.tap(find.text('Try it first'));
    await settle(
      tester,
      () => File(
        '${dir.path}/verification',
      ).readAsStringSync().contains('"trying"'),
    );
    await tester.tap(find.text('Is it fixed?'));
    await showsCard(tester, 'Is this fixed?');
    await tester.tap(find.text('Still broken'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'half typed');
    await awayFor(tester, const Duration(hours: 1));
    await settle(tester, () => requests.length > 1);
    await settle(tester, () => false);
    expect(find.text('half typed'), findsOneWidget);
    expect(find.text('Is it fixed?'), findsNothing);
  });

  testVerify('taps beside the pill reach the app; the pill takes its own', (
    tester,
  ) async {
    var taps = 0;
    File('${dir.path}/verification').writeAsStringSync(
      jsonEncode({'trying': '5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69'}),
    );
    await start(
      tester,
      host: MaterialApp(
        home: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await settle(tester, () => shown('Is it fixed?'));
    final pill = tester.getRect(find.byType(VerificationPill).last);
    final body = tester.getRect(find.text('Is it fixed?'));
    // Just left of the pill, and the middle of the screen.
    await tester.tapAt(Offset(body.left - 40, body.center.dy));
    await tester.tapAt(tester.getCenter(find.byType(SizedBox).first));
    expect(taps, 2);
    expect(pill, isNot(Rect.zero));
    await tester.tap(find.text('Is it fixed?'));
    await showsCard(tester, 'Is this fixed?');
    expect(taps, 2);
  });

  testVerify('the card text has no invisible characters from the server', (
    tester,
  ) async {
    pending = {
      ...pending!,
      'description': 'Check⁠out؜ does᠎ nothing',
    };
    await start(tester);
    await showsCard(tester, 'Is this fixed?');
    final text = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.contains('Check'));
    expect(text, contains('Check out does nothing'));
    expect(text, isNot(contains('This version')));
  });

  group('the pill', () {
    Future<void> pill(
      WidgetTester tester, {
      Size size = const Size(400, 800),
      double scale = 1,
    }) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(scale),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: VerificationPill(onPressed: () {}),
        ),
      ),
    );

    testWidgets('grows with large text and keeps a 44 pt target', (
      tester,
    ) async {
      await pill(tester, scale: 2);
      expect(tester.takeException(), isNull);
      final rect = tester.getRect(find.byType(Material));
      expect(rect.height, greaterThanOrEqualTo(VerificationPill.minHeight));
      expect(find.text(VerificationPill.label), findsOneWidget);
    });

    testWidgets('where the label does not fit, only the mark is shown', (
      tester,
    ) async {
      await pill(tester, size: const Size(120, 400), scale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text(VerificationPill.label), findsNothing);
      expect(find.byType(Material), findsOneWidget);
    });

    testWidgets('is read once by screen readers, as a button', (tester) async {
      final semantics = tester.ensureSemantics();
      await pill(tester);
      expect(
        find.bySemanticsLabel('Is it fixed? Answer about your report'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(VerificationPill.label), findsNothing);
      semantics.dispose();
    });
  });

  testWidgets('the card is never drawn over the open reporter', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ReportLayer(
          reporterOpen: true,
          showButton: false,
          onOpen: () {},
          onClose: () {},
          reporter: const Text('reporter'),
          verification: const Text('card'),
        ),
      ),
    );
    expect(find.text('reporter'), findsOneWidget);
    expect(find.text('card'), findsNothing);
  });

  testVerify('a Shorebird fix: install it, then a restart is asked for', (
    tester,
  ) async {
    pending = {
      ...pending!,
      'delivery': 'shorebird',
      'track': 'bugloop-5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69',
      'patch_number': 4,
    }..remove('build_url');
    final installer = _Installer();
    await start(tester, installer: installer);
    await showsCard(tester, 'A fix for your report is ready');
    await tester.tap(find.text('Install the fix'));
    await settle(tester, () => shown('Restart the app to apply the fix'));
    expect(installer.installs, [
      'bugloop-5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69',
    ]);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(find.text('Restart the app to apply the fix'), findsNothing);
  });
}

class _Installer implements QuoitFixInstaller {
  final installs = <String>[];

  @override
  Future<int?> runningPatch() async => 1;

  @override
  Future<int?> downloadedPatch() async => null;

  @override
  Future<bool> install(String track) async {
    installs.add(track);
    return true;
  }
}
