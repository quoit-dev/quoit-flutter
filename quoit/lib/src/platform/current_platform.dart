import 'package:flutter/foundation.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// The platform in the contract's terms, the same everywhere the SDK names it
/// (reports, health notes, the config fetch header).
@internal
c.Platform currentPlatform() => switch (defaultTargetPlatform) {
  _ when kIsWeb => c.Platform.web,
  TargetPlatform.android => c.Platform.android,
  TargetPlatform.iOS => c.Platform.ios,
  TargetPlatform.macOS => c.Platform.macos,
  TargetPlatform.windows => c.Platform.windows,
  TargetPlatform.linux || TargetPlatform.fuchsia => c.Platform.linux,
};
