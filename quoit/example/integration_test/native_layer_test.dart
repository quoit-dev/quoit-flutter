// Runs on a real device, simulator or desktop and exercises the SDK's native
// layer end to end (ADR-0006): `flutter test integration_test -d <device>`.
//
// The native layer is internal to the SDK, and plugin integration tests must
// live in an app, so this device-level check uses the internal API on purpose.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/runtime.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final platform = QuoitPlatform.instance;

  testWidgets('app info comes from the host bundle', (tester) async {
    final app = await platform.appInfo();
    expect(app.appId, contains('quoit'));
    expect(app.version, '1.0.0');
    expect(app.buildNumber, '1');
  });

  testWidgets('device info is real, not the fallback', (tester) async {
    final device = await platform.deviceInfo();
    expect(device.model, isNot(DeviceDetails.unknown.model));
    expect(device.model, isNotEmpty);
    final os = Platform.isAndroid
        ? 'Android'
        : Platform.isIOS
        ? 'iOS'
        : 'macOS';
    expect(device.osVersion, startsWith(os));
  });

  testWidgets('support directory exists and is writable', (tester) async {
    final path = await platform.supportDirectory();
    expect(path, isNotNull);
    expect(path, endsWith('bugloop'));
    final probe = File('$path/.probe');
    await probe.writeAsString('ok');
    expect(await probe.readAsString(), 'ok');
    await probe.delete();
  });

  testWidgets('install source resolves without errors', (tester) async {
    final source = await platform.installSource();
    // Local runs: developer builds on Android/iOS; unknown on macOS.
    expect(
      source,
      anyOf(InstallSource.developer, InstallSource.unknown),
    );
  });

  testWidgets('the native side refuses links that are not https', (
    tester,
  ) async {
    // Straight to the channel, past the Dart check: the native layer must
    // refuse on its own. (An https link is not opened here: it would launch
    // a browser on the test machine.)
    const channel = MethodChannel('dev.quoit/platform');
    for (final url in [
      'http://example.com/build',
      'file:///etc/hosts',
      'https://user:pass@example.com/',
      'https://example.com/a b',
    ]) {
      expect(
        await channel.invokeMethod<bool>('openUrl', {'url': url}),
        isFalse,
        reason: url,
      );
    }
  });

  testWidgets('no native call failed', (tester) async {
    expect(QuoitRuntime.instance.failures, isEmpty);
  });
}
