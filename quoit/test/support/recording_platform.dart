import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:quoit/src/platform/platform.dart';

/// Fake native layer that records every call, for host-safety and trigger
/// tests.
class RecordingPlatform implements QuoitPlatform {
  RecordingPlatform({
    this.supportsShake = true,
    this.directory,
    this.app = const AppInfo(
      appId: 'test.app',
      version: '1.0.0',
      buildNumber: '1',
    ),
  }) {
    shakeController = StreamController.broadcast(
      onListen: () => _record('shakes.listen'),
      onCancel: () => _record('shakes.cancel'),
    );
  }

  final List<String> calls = [];

  /// Scheduler phase at the time of each call, parallel to [calls].
  final List<SchedulerPhase> phases = [];

  void _record(String call) {
    calls.add(call);
    phases.add(SchedulerBinding.instance.schedulerPhase);
  }

  late final StreamController<void> shakeController;
  InstallSource source = InstallSource.developer;

  /// When set, installSource() waits for it instead of answering at once.
  Completer<InstallSource>? pendingSource;

  @override
  final bool supportsShake;

  /// Whether a shake listener is currently attached.
  bool get listening => shakeController.hasListener;

  /// The private directory returned by [supportDirectory] (null: none).
  String? directory;

  /// What [appInfo] returns.
  AppInfo app;

  /// Links passed to [openUrl].
  final List<Uri> opened = [];

  @override
  Future<AppInfo> appInfo() async {
    _record('appInfo');
    return app;
  }

  @override
  Future<DeviceDetails> deviceInfo() async {
    _record('deviceInfo');
    return const DeviceDetails(model: 'Test Device', osVersion: 'Test OS 1');
  }

  @override
  Future<InstallSource> installSource() async {
    _record('installSource');
    return pendingSource?.future ?? source;
  }

  @override
  Future<String?> supportDirectory() async {
    _record('supportDirectory');
    return directory;
  }

  @override
  Future<bool> openUrl(Uri url) async {
    _record('openUrl');
    opened.add(url);
    return true;
  }

  @override
  Stream<void> shakes({double thresholdG = 2.7, int requiredPeaks = 2}) {
    shakeTunings.add((thresholdG: thresholdG, requiredPeaks: requiredPeaks));
    return shakeController.stream;
  }

  /// The detector settings of each `shakes` call, in order.
  final List<({double thresholdG, int requiredPeaks})> shakeTunings = [];
}
