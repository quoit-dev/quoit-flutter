/// Quoit: in-app bug reporting for Flutter.
///
/// Wrap your app in `Quoit`. The SDK does no work on the app's start-up
/// path, and an SDK failure can never crash the host app.
library;

export 'src/buffers/navigator_observer.dart' show QuoitNavigatorObserver;
export 'src/capture/quoit_mask.dart' show QuoitMask;
export 'src/fix_installer.dart' show QuoitFixInstaller;
export 'src/options.dart' show QuoitOptions, QuoitShake, QuoitShakeSensitivity;
export 'src/quoit_widget.dart' show Quoit;
export 'src/redaction/quoit_redaction.dart' show QuoitRedaction;
export 'src/reporter.dart' show QuoitReporter;
export 'src/theme.dart' show QuoitTheme;
