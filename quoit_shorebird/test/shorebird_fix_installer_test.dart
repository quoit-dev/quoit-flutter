import 'package:flutter_test/flutter_test.dart';
import 'package:quoit_shorebird/quoit_shorebird.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

const _track = 'bugloop-5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69';

void main() {
  test('reads the running and downloaded patches', () async {
    final updater = FakeUpdater(current: 2, next: 3);
    final installer = ShorebirdFixInstaller(updater: updater);
    expect(await installer.runningPatch(), 2);
    expect(await installer.downloadedPatch(), 3);
  });

  test(
    'installs from the report’s own track when a patch is waiting',
    () async {
      final updater = FakeUpdater(status: UpdateStatus.outdated);
      expect(
        await ShorebirdFixInstaller(updater: updater).install(_track),
        isTrue,
      );
      expect(updater.updatedTracks, [_track]);
      expect(updater.checkedTracks, [_track]);
    },
  );

  test('already downloaded: true without downloading again', () async {
    final updater = FakeUpdater(status: UpdateStatus.restartRequired);
    expect(
      await ShorebirdFixInstaller(updater: updater).install(_track),
      isTrue,
    );
    expect(updater.updatedTracks, isEmpty);
  });

  test('nothing to install: false', () async {
    for (final status in [UpdateStatus.upToDate, UpdateStatus.unavailable]) {
      final updater = FakeUpdater(status: status);
      expect(
        await ShorebirdFixInstaller(updater: updater).install(_track),
        isFalse,
      );
    }
  });

  test('never another track (stable, staging, anything else)', () async {
    final updater = FakeUpdater(status: UpdateStatus.outdated);
    final installer = ShorebirdFixInstaller(updater: updater);
    for (final track in ['stable', 'staging', 'bugloop-', 'bugloop-x']) {
      expect(await installer.install(track), isFalse, reason: track);
    }
    expect(updater.checkedTracks, isEmpty);
  });

  test('without the Shorebird engine: nothing is read or installed', () async {
    final updater = FakeUpdater(available: false, current: 1);
    final installer = ShorebirdFixInstaller(updater: updater);
    expect(await installer.runningPatch(), isNull);
    expect(await installer.downloadedPatch(), isNull);
    expect(await installer.install(_track), isFalse);
    expect(updater.checkedTracks, isEmpty);
  });
}

class FakeUpdater implements ShorebirdUpdater {
  FakeUpdater({
    this.available = true,
    this.current,
    this.next,
    this.status = UpdateStatus.upToDate,
  });

  final bool available;
  final int? current;
  final int? next;
  final UpdateStatus status;
  final checkedTracks = <String>[];
  final updatedTracks = <String>[];

  @override
  bool get isAvailable => available;

  @override
  Future<Patch?> readCurrentPatch() async =>
      current == null ? null : Patch(number: current!);

  @override
  Future<Patch?> readNextPatch() async =>
      next == null ? null : Patch(number: next!);

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    checkedTracks.add(track!.value);
    return status;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    updatedTracks.add(track!.value);
  }
}
