import 'package:meta/meta.dart';
import 'package:quoit/src/options.dart';
import 'package:quoit/src/platform/platform.dart';

/// Whether `QuoitShake.auto` needs the install source to decide. Debug
/// builds decide without any native call.
@internal
bool shakeNeedsInstallSource(QuoitShake mode, {required bool isDebug}) =>
    mode == QuoitShake.auto && !isDebug;

/// Resolves the shake setting (ADR-0005 amendment). [source] is only
/// consulted for `auto` in non-debug builds.
@internal
bool resolveShake(
  QuoitShake mode, {
  required bool isDebug,
  InstallSource source = InstallSource.unknown,
}) {
  switch (mode) {
    case QuoitShake.on:
      return true;
    case QuoitShake.off:
      return false;
    case QuoitShake.auto:
      if (isDebug) return true;
      return switch (source) {
        InstallSource.testFlight ||
        InstallSource.firebaseAppDistribution ||
        InstallSource.developer => true,
        InstallSource.appStore ||
        InstallSource.googlePlay ||
        InstallSource.otherStore ||
        InstallSource.unknown => false,
      };
  }
}

/// Detector settings for a sensitivity (ADR-0005 amendment 2026-11-04): a
/// shake is `requiredPeaks` samples above `thresholdG` within half a second.
/// `normal` keeps the values used since M1.
@internal
ShakeTuning shakeTuning(QuoitShakeSensitivity sensitivity) =>
    switch (sensitivity) {
      QuoitShakeSensitivity.low => (thresholdG: 3.2, requiredPeaks: 3),
      QuoitShakeSensitivity.normal => (thresholdG: 2.7, requiredPeaks: 2),
      QuoitShakeSensitivity.high => (thresholdG: 2.2, requiredPeaks: 2),
    };

/// See [shakeTuning].
@internal
typedef ShakeTuning = ({double thresholdG, int requiredPeaks});
