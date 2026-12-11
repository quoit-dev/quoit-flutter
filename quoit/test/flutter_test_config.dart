import 'dart:async';

import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/quoit_widget.dart';

/// Runs before every test file in this package. The SDK stays inert until a
/// remote config allows it (ADR-0011); tests that are not about the config
/// start from "everything allowed" without storage or network. Config tests
/// set `debugQuoitRemoteConfig = null` to exercise the real path.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugQuoitRemoteConfig = RemoteConfig.allowAll;
  await testMain();
}
