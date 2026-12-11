import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/triggers/shake_policy.dart';

void main() {
  test('on and off ignore build mode and install source', () {
    for (final debug in [true, false]) {
      for (final source in InstallSource.values) {
        expect(
          resolveShake(QuoitShake.on, isDebug: debug, source: source),
          isTrue,
        );
        expect(
          resolveShake(QuoitShake.off, isDebug: debug, source: source),
          isFalse,
        );
      }
    }
  });

  test('auto is on in debug builds without asking for the install source', () {
    expect(shakeNeedsInstallSource(QuoitShake.auto, isDebug: true), isFalse);
    expect(resolveShake(QuoitShake.auto, isDebug: true), isTrue);
  });

  test('install source is only needed for auto outside debug', () {
    expect(shakeNeedsInstallSource(QuoitShake.auto, isDebug: false), isTrue);
    expect(shakeNeedsInstallSource(QuoitShake.on, isDebug: false), isFalse);
    expect(shakeNeedsInstallSource(QuoitShake.off, isDebug: false), isFalse);
  });

  const expected = {
    InstallSource.testFlight: true,
    InstallSource.firebaseAppDistribution: true,
    InstallSource.developer: true,
    InstallSource.appStore: false,
    InstallSource.googlePlay: false,
    InstallSource.otherStore: false,
    InstallSource.unknown: false,
  };
  test('auto in profile/release covers every install source', () {
    expect(expected.keys.toSet(), InstallSource.values.toSet());
  });
  for (final MapEntry(key: source, value: on) in expected.entries) {
    test('auto outside debug, ${source.name} -> ${on ? 'on' : 'off'}', () {
      expect(
        resolveShake(QuoitShake.auto, isDebug: false, source: source),
        on,
      );
    });
  }
}
