import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/fix_installer.dart';
import 'package:quoit/src/platform/method_channel_platform.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit/src/verify/verification.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// What the SDK decides to show about a waiting fix (ADR-0014).
void main() {
  const install = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
  final now = DateTime(2026, 10, 16, 12);
  late Directory dir;
  late VerificationStore store;
  late FakeApi api;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('quoit-verify');
    store = VerificationStore(dir);
    api = FakeApi();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<VerificationPrompt?> check({
    DateTime? lastReportAt,
    String build = '231',
    DateTime? at,
  }) => checkForFix(
    store: store,
    api: api,
    installId: install,
    lastReportAt: lastReportAt ?? now.subtract(const Duration(days: 3)),
    buildNumber: build,
    canOpen: isOpenableUrl,
    now: at ?? now,
  );

  test('no request without a recent report or a recent offer', () async {
    api.fix = fix();
    expect(
      await check(lastReportAt: now.subtract(const Duration(days: 61))),
      isNull,
    );
    expect(api.calls, isEmpty);
    // A report "from the future" (clock moved) does not count either.
    expect(
      await check(lastReportAt: now.add(const Duration(days: 2))),
      isNull,
    );
    expect(api.calls, isEmpty);
  });

  test(
    'a fix offered recently is still asked about after the window',
    () async {
      api.fix = fix();
      await store.markSeen(now.subtract(const Duration(days: 2)));
      final prompt = await check(
        lastReportAt: now.subtract(const Duration(days: 90)),
      );
      expect(prompt, isA<AskFixedPrompt>());
    },
  );

  test(
    'on the reported build: offer the new build; on a new one: ask',
    () async {
      api.fix = fix();
      final offer = await check(build: '230');
      expect(offer, isA<InstallBuildPrompt>());
      expect((offer! as InstallBuildPrompt).url.host, 'dist.example');
      final ask = await check();
      expect(ask, isA<AskFixedPrompt>());
      expect((ask! as AskFixedPrompt).screenshot, [7]);
      expect(api.calls, contains('screenshot'));
    },
  );

  test('an unsafe build link is never offered', () async {
    api.fix = fix(url: 'http://dist.example/b');
    expect(await check(build: '230'), isNull);
  });

  test('Shorebird and unknown deliveries are skipped quietly', () async {
    api.fix = fix(delivery: 'shorebird');
    expect(await check(), isNull);
    api.fix = fix(delivery: 'carrier_pigeon');
    expect(await check(), isNull);
  });

  test('a snoozed prompt stays away until its time', () async {
    api.fix = fix();
    await store.snooze('a1', 'ask', now.add(const Duration(hours: 12)));
    expect(await check(), isNull);
    expect(
      await check(at: now.add(const Duration(hours: 12, minutes: 1))),
      isA<AskFixedPrompt>(),
    );
  });

  test('"Try it first" is remembered for the latest attempt only', () async {
    expect(await store.trying('a1'), isFalse);
    await store.markTrying('a1');
    expect(await store.trying('a1'), isTrue);
    await store.markTrying('a2');
    expect(await store.trying('a1'), isFalse);
    expect(await store.trying('a2'), isTrue);
  });

  test(
    'a waiting answer goes first; nothing new is asked until it is sent',
    () async {
      api.fix = fix();
      await store.saveAnswer(
        const VerificationAnswer(attemptId: 'a0', fixed: false, note: 'n'),
        now,
      );
      api.delivery = AnswerDelivery.retry;
      expect(await check(), isNull);
      expect(api.calls, ['answer']);
      expect(await store.pendingAnswer(), isNotNull);
      api.delivery = AnswerDelivery.sent;
      expect(await check(), isA<AskFixedPrompt>());
      expect(await store.pendingAnswer(), isNull);
      expect(api.answers.last.toBody(), {
        'result': 'still_broken',
        'note': 'n',
      });
    },
  );

  test('a dropped answer is forgotten', () async {
    await store.saveAnswer(
      const VerificationAnswer(attemptId: 'a0', fixed: true),
      now,
    );
    api.delivery = AnswerDelivery.dropped;
    expect(
      await flushAnswer(store: store, api: api, installId: install, now: now),
      isTrue,
    );
    expect(await store.pendingAnswer(), isNull);
  });

  test(
    'an answer the server never takes expires instead of blocking',
    () async {
      api.fix = fix();
      await store.saveAnswer(
        const VerificationAnswer(attemptId: 'a0', fixed: true),
        now.subtract(const Duration(days: 9)),
      );
      api.delivery = AnswerDelivery.retry;
      expect(await check(), isA<AskFixedPrompt>());
      expect(api.calls, isNot(contains('answer')));
      expect(await store.pendingAnswer(), isNull);
    },
  );

  test('refused with its note: sent again without it', () async {
    await store.saveAnswer(
      const VerificationAnswer(attemptId: 'a0', fixed: false, note: 'n'),
      now,
    );
    api.deliveries = [AnswerDelivery.dropped, AnswerDelivery.sent];
    expect(
      await flushAnswer(store: store, api: api, installId: install, now: now),
      isTrue,
    );
    expect(api.answers.map((a) => a.toBody()), [
      {'result': 'still_broken', 'note': 'n'},
      {'result': 'still_broken'},
    ]);
  });

  test(
    'an answer that expired unsent is asked again while the fix still waits',
    () async {
      api.fix = fix();
      await store.saveAnswer(
        const VerificationAnswer(attemptId: 'a1', fixed: true),
        now.subtract(const Duration(days: 9)),
      );
      expect(await check(), isA<AskFixedPrompt>());
      expect(await store.answered(), isNot(contains('a1')));
    },
  );

  test('the kill switch stops a waiting answer from being sent', () async {
    api.fix = fix();
    await store.saveAnswer(
      const VerificationAnswer(attemptId: 'a0', fixed: true),
      now,
    );
    final prompt = await checkForFix(
      store: store,
      api: api,
      installId: install,
      lastReportAt: now.subtract(const Duration(days: 3)),
      buildNumber: '231',
      canOpen: isOpenableUrl,
      stillWanted: () => false,
      now: now,
    );
    expect(prompt, isNull);
    expect(api.calls, isEmpty);
    expect(await store.pendingAnswer(), isNotNull);
  });

  test(
    'an attempt answered here is not asked again while the server catches up',
    () async {
      await store.saveAnswer(
        const VerificationAnswer(attemptId: 'a1', fixed: true),
        now,
      );
      expect(
        await flushAnswer(store: store, api: api, installId: install, now: now),
        isTrue,
      );
      api.fix = fix();
      expect(await check(), isNull);
    },
  );

  test(
    'a delivery the SDK cannot handle does not keep the install checking',
    () async {
      api.fix = fix(delivery: 'shorebird');
      expect(await check(), isNull);
      expect(await store.lastSeen(), isNull);
    },
  );

  test('stops before any request once no longer wanted', () async {
    api.fix = fix();
    final prompt = await checkForFix(
      store: store,
      api: api,
      installId: install,
      lastReportAt: now,
      buildNumber: '231',
      canOpen: isOpenableUrl,
      stillWanted: () => false,
      now: now,
    );
    expect(prompt, isNull);
    expect(api.calls, isEmpty);
  });

  group('limitNote', () {
    test('keeps short notes, drops empty ones', () {
      expect(limitNote('  still broken  '), 'still broken');
      expect(limitNote('   '), isNull);
      expect(limitNote(null), isNull);
    });

    test('cuts to the contract limit on a character boundary', () {
      final cjk = limitNote('漢' * 3000)!;
      expect(cjk.length, maxVerificationNote);
      final emoji = limitNote('${'a' * 1999}😀b')!;
      expect(emoji, 'a' * 1999); // the emoji would split
      expect(
        c.VerificationAnswerV1.fromJson({
          'result': 'still_broken',
          'note': cjk,
        }).note,
        cjk,
      );
    });
  });

  test('the answer body matches the contract', () {
    for (final a in const [
      VerificationAnswer(attemptId: 'a', fixed: true),
      VerificationAnswer(attemptId: 'a', fixed: false, note: 'x'),
    ]) {
      final parsed = c.VerificationAnswerV1.fromJson(a.toBody());
      expect(parsed.toJson(), a.toBody());
    }
  });

  group('Shorebird patches (M3d)', () {
    PendingFix patchFix() => const PendingFix(
      attemptId: 'a2',
      reportId: '01928f3e-7b1a-7c3d-9e4f-000000000002',
      delivery: 'shorebird',
      description: 'Checkout does nothing',
      hasScreenshot: false,
      track: 'bugloop-a2',
      patchNumber: 4,
    );

    Future<VerificationPrompt?> checkWith(QuoitFixInstaller? installer) =>
        checkForFix(
          store: store,
          api: api,
          installId: install,
          lastReportAt: now,
          buildNumber: '230',
          canOpen: isOpenableUrl,
          installer: installer,
          now: now,
        );

    test(
      'without an installer: skipped, and the install does not keep checking',
      () async {
        api.fix = patchFix();
        expect(await checkWith(null), isNull);
        expect(await store.lastSeen(), isNull);
      },
    );

    test('not on the device: offer to install it on its own track', () async {
      api.fix = patchFix();
      final prompt = await checkWith(FakeInstaller(running: 2));
      expect(prompt, isA<InstallFixPrompt>());
      expect((prompt! as InstallFixPrompt).track, 'bugloop-a2');
    });

    test('downloaded: ask for a restart', () async {
      api.fix = patchFix();
      expect(
        await checkWith(FakeInstaller(running: 2, downloaded: 4)),
        isA<RestartPrompt>(),
      );
    });

    test('running (or a later patch): ask "Is this fixed?"', () async {
      api.fix = patchFix();
      expect(await checkWith(FakeInstaller(running: 4)), isA<AskFixedPrompt>());
      expect(await checkWith(FakeInstaller(running: 5)), isA<AskFixedPrompt>());
    });

    test('never another track than the fix’s own', () async {
      api.fix = const PendingFix(
        attemptId: 'a2',
        reportId: '01928f3e-7b1a-7c3d-9e4f-000000000002',
        delivery: 'shorebird',
        description: 'x',
        hasScreenshot: false,
        track: 'stable',
        patchNumber: 4,
      );
      expect(await checkWith(FakeInstaller(running: 2)), isNull);
    });

    test(
      'an installer that throws is "unknown", never an SDK failure',
      () async {
        api.fix = patchFix();
        expect(
          await checkWith(FakeInstaller(fails: true)),
          isA<InstallFixPrompt>(),
        );
      },
    );
  });

  test('a corrupt state file is as if empty', () async {
    File('${dir.path}/verification').writeAsStringSync('{not json');
    api.fix = fix();
    expect(await check(), isA<AskFixedPrompt>());
  });
}

PendingFix fix({
  String delivery = 'build_link',
  String? reportedBuild = '230',
  String url = 'https://dist.example/b/9',
}) => PendingFix(
  attemptId: 'a1',
  reportId: '01928f3e-7b1a-7c3d-9e4f-000000000001',
  delivery: delivery,
  description: 'Checkout does nothing',
  hasScreenshot: true,
  buildUrl: Uri.parse(url),
  reportedBuildNumber: reportedBuild,
);

class FakeApi implements VerificationApi {
  PendingFix? fix;
  AnswerDelivery delivery = AnswerDelivery.sent;

  /// Outcomes for the next answers, in order; then [delivery].
  List<AnswerDelivery> deliveries = [];
  final calls = <String>[];
  final answers = <VerificationAnswer>[];

  @override
  Future<PendingFix?> pending(String installId) async {
    calls.add('pending');
    return fix;
  }

  @override
  Future<Uint8List?> screenshot(String installId, String attemptId) async {
    calls.add('screenshot');
    return Uint8List.fromList([7]);
  }

  @override
  Future<AnswerDelivery> answer(
    String installId,
    VerificationAnswer answer,
  ) async {
    calls.add('answer');
    answers.add(answer);
    return deliveries.isEmpty ? delivery : deliveries.removeAt(0);
  }

  @override
  void close() {}
}

class FakeInstaller implements QuoitFixInstaller {
  FakeInstaller({this.running, this.downloaded, this.fails = false});

  final int? running;
  final int? downloaded;
  final bool fails;
  final installs = <String>[];

  @override
  Future<int?> runningPatch() async {
    if (fails) throw StateError('updater');
    return running;
  }

  @override
  Future<int?> downloadedPatch() async {
    if (fails) throw StateError('updater');
    return downloaded;
  }

  @override
  Future<bool> install(String track) async {
    installs.add(track);
    return !fails;
  }
}
