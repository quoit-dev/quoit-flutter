import 'package:quoit/quoit.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Installs Quoit fixes with Shorebird code push: each report has its own
/// track (`bugloop-<fix id>`), so only the reporter's device downloads the
/// candidate fix. It runs after the app restarts.
///
/// In builds without the Shorebird engine (`flutter run`, `flutter build`),
/// nothing is installed and no fix is offered as a patch.
final class ShorebirdFixInstaller implements QuoitFixInstaller {
  /// Creates the installer. [updater] is for tests.
  ShorebirdFixInstaller({ShorebirdUpdater? updater})
    : _updater = updater ?? ShorebirdUpdater();

  final ShorebirdUpdater _updater;

  @override
  Future<int?> runningPatch() async {
    if (!_updater.isAvailable) return null;
    return (await _updater.readCurrentPatch())?.number;
  }

  @override
  Future<int?> downloadedPatch() async {
    if (!_updater.isAvailable) return null;
    return (await _updater.readNextPatch())?.number;
  }

  @override
  Future<bool> install(String track) async {
    if (!_updater.isAvailable) return false;
    // Only Quoit's own per-report tracks: never stable, beta or staging.
    if (!_trackPattern.hasMatch(track)) return false;
    final updateTrack = UpdateTrack(track);
    final status = await _updater.checkForUpdate(track: updateTrack);
    switch (status) {
      case UpdateStatus.outdated:
        await _updater.update(track: updateTrack);
        return true;
      case UpdateStatus.restartRequired:
        return true;
      case UpdateStatus.upToDate:
      case UpdateStatus.unavailable:
        return false;
    }
  }

  static final _trackPattern = RegExp(
    r'^bugloop-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
}
