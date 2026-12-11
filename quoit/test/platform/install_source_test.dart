import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/platform/platform.dart';

void main() {
  group('InstallSource.fromInstallerId', () {
    const cases = <(String?, bool, InstallSource)>[
      ('testflight', false, InstallSource.testFlight),
      ('app_store', false, InstallSource.appStore),
      ('simulator', false, InstallSource.developer),
      ('xcode', false, InstallSource.developer),
      ('com.android.vending', true, InstallSource.googlePlay),
      (
        'dev.firebase.appdistribution',
        true,
        InstallSource.firebaseAppDistribution,
      ),
      ('com.android.shell', true, InstallSource.developer),
      ('com.google.android.packageinstaller', true, InstallSource.developer),
      ('com.android.packageinstaller', true, InstallSource.developer),
      (null, true, InstallSource.developer),
      (null, false, InstallSource.unknown),
      ('com.sec.android.app.samsungapps', true, InstallSource.otherStore),
      ('something-else', false, InstallSource.unknown),
    ];
    for (final (id, android, expected) in cases) {
      test('$id (android: $android) -> ${expected.name}', () {
        expect(InstallSource.fromInstallerId(id, isAndroid: android), expected);
      });
    }
  });
}
