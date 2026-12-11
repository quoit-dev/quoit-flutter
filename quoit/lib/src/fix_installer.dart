/// Installs fixes delivered to this device for the tester to verify
/// (ADR-0014), such as Shorebird code push patches. The `quoit_shorebird`
/// package provides one; pass it as `Quoit(fixInstaller: ...)`.
///
/// Without an installer, fixes delivered as patches are not offered: the SDK
/// itself never depends on a code push package (ADR-0006). Every method may
/// fail; the SDK treats a failure as "unknown" and never lets it reach the
/// app.
abstract interface class QuoitFixInstaller {
  /// The patch running now, or null (none, or no code push in this build).
  Future<int?> runningPatch();

  /// A patch downloaded and waiting for the app to restart, or null.
  Future<int?> downloadedPatch();

  /// Downloads the newest patch on [track] (each report has its own track,
  /// so only the reporter's device gets the fix). Returns true when a patch
  /// will run after the app restarts.
  Future<bool> install(String track);
}
