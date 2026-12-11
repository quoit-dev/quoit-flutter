import 'package:meta/meta.dart';
import 'package:quoit/src/platform/method_channel_platform.dart';

/// App identity from the host app's bundle or package.
@immutable
final class AppInfo {
  /// Creates app info.
  const AppInfo({
    required this.appId,
    required this.version,
    required this.buildNumber,
  });

  /// Used when the native layer is unavailable (tests, unsupported platforms).
  static const unknown = AppInfo(
    appId: 'unknown',
    version: '0',
    buildNumber: '0',
  );

  /// Bundle identifier or Android package name.
  final String appId;

  /// Marketing version, e.g. `2.3.0`.
  final String version;

  /// Build number, e.g. `230`.
  final String buildNumber;
}

/// Hardware and OS of the device.
@immutable
final class DeviceDetails {
  /// Creates device details.
  const DeviceDetails({required this.model, required this.osVersion});

  /// Used when the native layer is unavailable.
  static const unknown = DeviceDetails(model: 'unknown', osVersion: 'unknown');

  /// e.g. `Google Pixel 9` or `iPhone17,1`.
  final String model;

  /// e.g. `Android 16 (API 36)` or `iOS 26.0`.
  final String osVersion;
}

/// How this build reached the device. Drives the `QuoitShake.auto` default.
enum InstallSource {
  /// TestFlight (iOS).
  testFlight,

  /// Firebase App Distribution (Android).
  firebaseAppDistribution,

  /// Installed by a developer: adb, a package installer, Xcode or a simulator.
  developer,

  /// App Store (iOS).
  appStore,

  /// Google Play. Internal and closed testing tracks are indistinguishable
  /// from production on the device (ADR-0006).
  googlePlay,

  /// Another store (e.g. Galaxy Store, AppGallery).
  otherStore,

  /// Not determinable (e.g. macOS, tests).
  unknown;

  /// Maps the raw installer id reported by the native layer.
  static InstallSource fromInstallerId(
    String? id, {
    required bool isAndroid,
  }) {
    switch (id) {
      case 'testflight':
        return InstallSource.testFlight;
      case 'app_store':
        return InstallSource.appStore;
      case 'simulator' || 'xcode':
        return InstallSource.developer;
      case 'com.android.vending':
        return InstallSource.googlePlay;
      case 'dev.firebase.appdistribution':
        return InstallSource.firebaseAppDistribution;
      // adb installs report no installer or the shell; package installers mean
      // a sideloaded APK.
      case 'com.android.shell' ||
          'com.google.android.packageinstaller' ||
          'com.android.packageinstaller':
        return InstallSource.developer;
      case null:
        return isAndroid ? InstallSource.developer : InstallSource.unknown;
      default:
        return isAndroid ? InstallSource.otherStore : InstallSource.unknown;
    }
  }
}

/// Access to the SDK's own native layer (ADR-0006). Internal.
///
/// Implementations never throw: on any failure they return the `unknown`
/// values or an empty stream, so callers need no error handling.
@internal
abstract interface class QuoitPlatform {
  /// The active implementation. Replaced with a fake in tests.
  static QuoitPlatform instance = MethodChannelQuoitPlatform();

  /// App identity.
  Future<AppInfo> appInfo();

  /// Device model and OS.
  Future<DeviceDetails> deviceInfo();

  /// How this build was installed.
  Future<InstallSource> installSource();

  /// A private, not-backed-up directory for the offline queue, or `null` if
  /// unavailable (reports then cannot be queued and are not offered).
  Future<String?> supportDirectory();

  /// Whether this device can detect shakes (Android and iOS). When false,
  /// [shakes] must not be listened to.
  bool get supportsShake;

  /// Emits once per detected shake while listened to: [requiredPeaks]
  /// samples above [thresholdG] within half a second. The accelerometer is
  /// only active while there is a listener.
  Stream<void> shakes({double thresholdG = 2.7, int requiredPeaks = 2});

  /// Opens [url] (https only) in the system browser or the app that handles
  /// it, such as a store or a test-distribution app. False if it could not.
  Future<bool> openUrl(Uri url);
}
