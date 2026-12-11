import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/diagnostics/disabled_note.dart';
import 'package:quoit/src/diagnostics/operations.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

// The SDK's own health (ADR-0015): classes and counts only, a note that
// survives to a later launch, and the request that sends it.

class _HostError implements Exception {}

class _HostState extends StateError {
  _HostState() : super('host subclass');
}

c.SdkDisabledEventV1 _event() => const c.SdkDisabledEventV1(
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
        count: 2,
      ),
    ],
  ),
);

void main() {
  setUp(QuoitRuntime.reset);

  group('error classes', () {
    test('are decided by type checks, subclasses included', () {
      final cases = <Object, c.SdkErrorClass>{
        const HttpException('x'): c.SdkErrorClass.http,
        TimeoutException('x'): c.SdkErrorClass.timeout,
        const SocketException('x'): c.SdkErrorClass.io,
        const FileSystemException('x'): c.SdkErrorClass.io,
        PlatformException(code: 'x'): c.SdkErrorClass.platform,
        MissingPluginException(): c.SdkErrorClass.platform,
        const FormatException('x'): c.SdkErrorClass.format,
        RangeError('x'): c.SdkErrorClass.range,
        ArgumentError('x'): c.SdkErrorClass.argument,
        StateError('x'): c.SdkErrorClass.state,
        _HostState(): c.SdkErrorClass.state,
        UnimplementedError(): c.SdkErrorClass.unsupported,
        _HostError(): c.SdkErrorClass.other,
        'a string': c.SdkErrorClass.other,
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        expect(
          (key.runtimeType, QuoitRuntime.classifyError(key)),
          (key.runtimeType, value),
        );
      }
    });

    test(
      'operation names come from the vocabulary; anything else is other',
      () {
        expect(metricOperation('config.refresh'), 'config.refresh');
        expect(metricOperation('platform.appInfo'), 'platform.app_info');
        expect(metricOperation('platform.someNewMethod'), 'other');
        expect(metricOperation('user@example.com'), 'other');
      },
    );

    test('every metric name fits the contract unchanged, and is unique', () {
      final pattern = RegExp(r'^[a-z][a-z0-9_.]{0,63}$');
      for (final name in sdkOperations.values) {
        expect(pattern.hasMatch(name), isTrue, reason: name);
      }
      expect(sdkOperations.values.toSet(), hasLength(sdkOperations.length));
    });

    // A rename or a new name must show up in review: every name the code
    // passes to the guards is in the vocabulary.
    test('every operation name in the SDK is in the vocabulary', () {
      final literal = RegExp(
        // _settleVerification passes its name on to guard and guardAsync.
        '(?:guard|guardAsync|contain|recordFailure|_report|_settleVerification)'
        r"(?:<[^>]*>)?\(\s*'([^'$]+)'",
      );
      final used = <String>{
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File && f.path.endsWith('.dart'))
            for (final m in literal.allMatches(f.readAsStringSync())) m[1]!,
        // Built from method names in method_channel_platform.dart.
        for (final method in [
          'appInfo',
          'deviceInfo',
          'supportDirectory',
          'openUrl',
        ])
          'platform.$method',
        'platform.shake.listen',
        'platform.shake.cancel',
      }..remove('config'); // set-up mistakes: recordMisuse, never sent
      expect(used.difference(sdkOperations.keys.toSet()), isEmpty);
    });
  });

  group('health snapshot', () {
    test('null without failures', () {
      expect(QuoitRuntime.instance.healthSnapshot(), isNull);
    });

    test('classes and counts, most frequent first, never messages', () {
      final runtime = QuoitRuntime.instance;
      guard('capture', null, () => throw StateError('user@example.com'));
      guard('outbox.open', null, () => throw const SocketException('x'));
      guard('outbox.open', null, () => throw const SocketException('y'));
      final health = runtime.healthSnapshot()!;
      expect(health.toJson(), {
        'failures': [
          {'operation': 'outbox.open', 'error_class': 'io', 'count': 2},
          {
            'operation': 'capture.screenshot',
            'error_class': 'state',
            'count': 1,
          },
        ],
      });
      expect(jsonEncode(health.toJson()), isNot(contains('example.com')));
      // What the server takes: the contract's own reader agrees.
      expect(c.SdkHealthV1.fromJson(health.toJson()).toJson(), health.toJson());
    });

    test('bounded: at most 10 kinds', () {
      final runtime = QuoitRuntime.instance;
      final errors = <Object>[
        StateError('x'),
        const FormatException('x'),
        ArgumentError('x'),
        RangeError('x'),
        UnsupportedError('x'),
        TimeoutException('x'),
        const SocketException('x'),
        const HttpException('x'),
        PlatformException(code: 'x'),
        _HostError(),
      ];
      for (final op in ['config.refresh', 'outbox.open']) {
        for (final e in errors) {
          runtime.recordFailure(op, e);
        }
      }
      expect(runtime.healthSnapshot()!.failures, hasLength(10));
    });

    test('set-up mistakes trip the breaker but are not SDK failures', () {
      final runtime = QuoitRuntime.instance;
      for (var i = 0; i < QuoitRuntime.maxFailures; i++) {
        runtime.recordMisuse('config', ArgumentError('invalid projectKey'));
      }
      expect(runtime.disabled, isTrue);
      expect(runtime.disabledByFailures, isFalse);
      expect(runtime.healthSnapshot(), isNull);
    });

    test('knows whether failures or the app switched it off', () {
      final runtime = QuoitRuntime.instance..disable('kill switch');
      expect(runtime.disabledByFailures, isFalse);
      QuoitRuntime.reset();
      for (var i = 0; i < QuoitRuntime.maxFailures; i++) {
        guard('op', null, () => throw StateError('x'));
      }
      expect(QuoitRuntime.instance.disabled, isTrue);
      expect(QuoitRuntime.instance.disabledByFailures, isTrue);
    });
  });

  group('the disabled note', () {
    const key = 'pk_test_abcdefghijklmnop';
    late Directory dir;
    late DateTime now;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('quoit_note');
      now = DateTime.utc(2026, 11, 8);
    });
    tearDown(() => dir.deleteSync(recursive: true));
    DisabledNoteStore store() => DisabledNoteStore(dir, clock: () => now);
    File file() => File('${dir.path}/health_pending.json');

    test('survives to a later launch, and a newer one replaces it', () async {
      await store().write(_event(), projectKey: key);
      expect(await store().pendingFor(key), isTrue);
      final newer = _event().toJson()..['sdk_version'] = '0.0.2';
      await store().write(
        c.SdkDisabledEventV1.fromJson(newer),
        projectKey: key,
      );
      Map<String, Object?>? sent;
      await store().sendPending(key, (e) async {
        sent = e;
        return NoteOutcome.sent;
      });
      expect(sent?['sdk_version'], '0.0.2');
      // The project key never goes in the file, only its hash.
    });

    test('never stores the project key itself', () async {
      await store().write(_event(), projectKey: key);
      expect(file().readAsStringSync(), isNot(contains(key)));
    });

    test('belongs to its project key: another key drops it', () async {
      await store().write(_event(), projectKey: key);
      expect(await store().pendingFor('pk_test_otherotherother0'), isFalse);
      expect(file().existsSync(), isFalse);
    });

    test('is dropped after 7 days, when unreadable or oversized', () async {
      await store().write(_event(), projectKey: key);
      now = now.add(DisabledNoteStore.maxAge);
      expect(await store().pendingFor(key), isFalse);
      expect(file().existsSync(), isFalse);
      file().writeAsStringSync('{oops');
      expect(await store().pendingFor(key), isFalse);
      file().writeAsStringSync('x' * (DisabledNoteStore.maxBytes + 1));
      expect(await store().pendingFor(key), isFalse);
      expect(file().existsSync(), isFalse);
    });

    test('kept when the server says later, removed otherwise', () async {
      for (final (outcome, kept) in [
        (NoteOutcome.retry, true),
        (NoteOutcome.sent, false),
        (NoteOutcome.drop, false),
      ]) {
        await store().write(_event(), projectKey: key);
        await store().sendPending(key, (_) async => outcome);
        expect((outcome, file().existsSync()), (outcome, kept));
        await store().delete();
      }
    });

    test('a note written while one was being sent is kept', () async {
      await store().write(_event(), projectKey: key);
      await store().sendPending(key, (_) async {
        final newer = _event().toJson()
          ..['event_id'] = '7a1c2b9e-2c1d-4b8a-9a3e-1f2d3c4b5a69';
        await store().write(
          c.SdkDisabledEventV1.fromJson(newer),
          projectKey: key,
        );
        return NoteOutcome.sent;
      });
      expect(file().existsSync(), isTrue);
    });
  });

  group('the note request', () {
    late HttpServer server;
    late int status;
    late List<(HttpHeaders, String)> seen;
    setUp(() async {
      status = 202;
      seen = [];
      server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
        ..listen((req) async {
          seen.add((req.headers, await utf8.decodeStream(req)));
          req.response.statusCode = status;
          await req.response.close();
        });
    });
    tearDown(() => server.close(force: true));

    HttpUploadTransport transport() => HttpUploadTransport(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
      projectKey: 'pk_dev_acmeshop00000000',
      sdkVersion: '0.0.1',
    );

    test('POSTs the note with the key, never the install id', () async {
      final t = transport();
      addTearDown(t.close);
      expect(await t.sendHealthNote(_event().toJson()), NoteOutcome.sent);
      final (headers, body) = seen.single;
      expect(headers.value('x-quoit-key'), 'pk_dev_acmeshop00000000');
      expect(headers.value('x-quoit-install'), isNull);
      expect(jsonDecode(body), _event().toJson());
    });

    test('429 and 5xx mean later; other 4xx mean never', () async {
      final t = transport();
      addTearDown(t.close);
      for (final (code, outcome) in [
        (429, NoteOutcome.retry),
        (503, NoteOutcome.retry),
        (400, NoteOutcome.drop),
        (401, NoteOutcome.drop),
      ]) {
        status = code;
        expect(
          (code, await t.sendHealthNote(_event().toJson())),
          (code, outcome),
        );
      }
    });

    test('no network means later', () async {
      final t = HttpUploadTransport(
        endpoint: Uri.parse('http://127.0.0.1:1'),
        projectKey: 'pk_dev_acmeshop00000000',
        sdkVersion: '0.0.1',
      );
      addTearDown(t.close);
      expect(await t.sendHealthNote(_event().toJson()), NoteOutcome.retry);
    });
  });
}
