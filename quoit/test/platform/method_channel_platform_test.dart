import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/platform/method_channel_platform.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/runtime.dart';

const _methods = MethodChannel('dev.quoit/platform');
const _shakes = EventChannel('dev.quoit/shake');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(QuoitRuntime.reset);
  tearDown(() {
    messenger
      ..setMockMethodCallHandler(_methods, null)
      ..setMockStreamHandler(_shakes, null);
  });

  MethodChannelQuoitPlatform platform({bool android = true}) =>
      MethodChannelQuoitPlatform(
        timeout: const Duration(milliseconds: 200),
        isAndroid: android,
      );

  void respond(Object? Function(MethodCall call) handler) => messenger
      .setMockMethodCallHandler(_methods, (call) async => handler(call));

  test('reads app info, device info, installer and directory', () async {
    respond(
      (call) => switch (call.method) {
        'appInfo' => {'appId': 'a.b', 'version': '2.3.0', 'buildNumber': '230'},
        'deviceInfo' => {'model': 'Pixel 9', 'osVersion': 'Android 16'},
        'installerId' => 'com.android.vending',
        'supportDirectory' => '/data/x/bugloop',
        _ => null,
      },
    );
    final p = platform();
    final app = await p.appInfo();
    expect((app.appId, app.version, app.buildNumber), ('a.b', '2.3.0', '230'));
    final device = await p.deviceInfo();
    expect((device.model, device.osVersion), ('Pixel 9', 'Android 16'));
    expect(await p.installSource(), InstallSource.googlePlay);
    expect(await p.supportDirectory(), '/data/x/bugloop');
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  test('missing plugin yields unknown values and is not a failure', () async {
    final p = platform(android: false);
    expect((await p.appInfo()).appId, AppInfo.unknown.appId);
    expect((await p.deviceInfo()).model, DeviceDetails.unknown.model);
    expect(await p.installSource(), InstallSource.unknown);
    expect(await p.supportDirectory(), isNull);
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  test('malformed native values fall back field by field', () async {
    respond(
      (call) => switch (call.method) {
        'appInfo' => {'appId': 42, 'version': '', 'buildNumber': '7'},
        'deviceInfo' => 'not a map',
        'supportDirectory' => 123,
        _ => null,
      },
    );
    final p = platform();
    final app = await p.appInfo();
    expect((app.appId, app.version, app.buildNumber), ('unknown', '0', '7'));
    expect((await p.deviceInfo()).model, 'unknown');
    expect(await p.supportDirectory(), isNull);
  });

  test('native errors are contained and recorded by type only', () async {
    respond(
      (call) =>
          throw PlatformException(code: 'native_error', message: 'secret'),
    );
    final p = platform();
    expect((await p.appInfo()).appId, 'unknown');
    expect(await p.installSource(), InstallSource.unknown);
    expect(QuoitRuntime.instance.failures, [
      'platform.appInfo: PlatformException',
      'platform.installerId: PlatformException',
    ]);
  });

  test('a hung native call times out instead of blocking', () async {
    messenger.setMockMethodCallHandler(
      _methods,
      (call) => Completer<Object?>().future, // never completes
    );
    final watch = Stopwatch()..start();
    expect((await platform().deviceInfo()).model, 'unknown');
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    // A timeout is not an SDK fault: it must not count towards the breaker.
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  test('shakes: forwards events and passes the detector settings', () async {
    Object? args;
    messenger.setMockStreamHandler(
      _shakes,
      MockStreamHandler.inline(
        onListen: (arguments, sink) {
          args = arguments;
          sink
            ..success(null)
            ..success(null)
            ..endOfStream();
        },
      ),
    );
    final events = await platform()
        .shakes(thresholdG: 3.5, requiredPeaks: 3)
        .length;
    expect(events, 2);
    expect(args, {'thresholdG': 3.5, 'requiredPeaks': 3});
  });

  test('shakes: a missing plugin never reaches FlutterError.onError', () async {
    final reported = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() => FlutterError.onError = previous);

    final sub = platform().shakes().listen((_) {});
    await pumpEventQueue();
    await sub.cancel();
    await pumpEventQueue();
    expect(reported, isEmpty);
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  test('shakes: a native listen error is contained and recorded', () async {
    final reported = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() => FlutterError.onError = previous);
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.quoit/shake'),
      (call) async => throw PlatformException(code: 'native_error'),
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('dev.quoit/shake'),
        null,
      ),
    );

    final sub = platform().shakes().listen((_) {});
    await pumpEventQueue();
    await sub.cancel();
    await pumpEventQueue();
    expect(reported, isEmpty);
    expect(QuoitRuntime.instance.failures, [
      'platform.shake.listen: PlatformException',
      'platform.shake.cancel: PlatformException',
    ]);
  });

  group('openUrl (ADR-0014 build links)', () {
    test(
      'sends only https links, and reports what the native side did',
      () async {
        final calls = <MethodCall>[];
        respond((call) {
          calls.add(call);
          return true;
        });
        final p = platform();
        expect(await p.openUrl(Uri.parse('https://dist.example/b/9')), isTrue);
        expect(calls.single.method, 'openUrl');
        expect(calls.single.arguments, {'url': 'https://dist.example/b/9'});
        for (final bad in [
          'http://dist.example/b',
          'intent://scan/#Intent;end',
          'file:///sdcard/app.apk',
          'https://user:pass@dist.example/',
          'https://dist.example/${'a' * 500}',
        ]) {
          expect(await p.openUrl(Uri.parse(bad)), isFalse, reason: bad);
        }
        expect(calls, hasLength(1));
      },
    );

    test('a missing plugin or a refusal is false, never a failure', () async {
      final p = platform();
      expect(await p.openUrl(Uri.parse('https://dist.example/')), isFalse);
      respond((_) => false);
      expect(await p.openUrl(Uri.parse('https://dist.example/')), isFalse);
      expect(QuoitRuntime.instance.failures, isEmpty);
    });
  });
}
