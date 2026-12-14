import 'package:meta/meta.dart';

/// The SDK's operation names as they appear in diagnostics (ADR-0015): one
/// table, so each metric series has a stable, reviewed name. The keys are
/// the names passed to `guard()`, `contain()` and `recordFailure()`; a test
/// fails when code uses a name missing here. Renaming a value starts a new
/// metric series.
@internal
const sdkOperations = <String, String>{
  // The widget's own lifecycle.
  'init': 'widget.init',
  'update': 'widget.update',
  'lifecycle': 'widget.lifecycle',
  'dispose': 'widget.dispose',
  'disabled': 'widget.disabled',
  // Remote config (ADR-0011).
  'config.start': 'config.start',
  'config.refresh': 'config.refresh',
  'config.apply': 'config.apply',
  // The reporter.
  'show': 'ui.show',
  'open': 'ui.open',
  'close': 'ui.close',
  'privacyPolicy': 'ui.privacy_policy',
  'back': 'ui.back',
  'capture': 'capture.screenshot',
  'screen': 'capture.screen',
  'widgetPath': 'capture.widget_path',
  'tap': 'taps.record',
  // Triggers and capture.
  'shake': 'shake.listen',
  'shake.decide': 'shake.decide',
  'paused.hide': 'ui.paused_hide',
  'network.start': 'network.start',
  'network.unsupported_member': 'network.unsupported_member',
  // Uploads.
  'outbox.open': 'outbox.open',
  'upload.attempt': 'upload.attempt',
  'upload.pass': 'upload.pass',
  'upload.persist': 'upload.persist',
  'upload.record': 'upload.record',
  'upload.ack_listener': 'upload.ack_listener',
  // Verification (ADR-0014) and the SDK's own health (ADR-0015).
  'verification.check': 'verification.check',
  'verification.recheck': 'verification.recheck',
  'verification.try': 'verification.try',
  'verification.expand': 'verification.expand',
  'verification.later': 'verification.later',
  'verification.open': 'verification.open',
  'verification.install': 'verification.install',
  'verification.answer': 'verification.answer',
  'health.check': 'health.check',
  'health.send': 'health.send',
  'health.note': 'health.note',
  // The native layer, by method.
  'platform.appInfo': 'platform.app_info',
  'platform.deviceInfo': 'platform.device_info',
  'platform.supportDirectory': 'platform.support_directory',
  'platform.openUrl': 'platform.open_url',
  'platform.installerId': 'platform.installer_id',
  'platform.shake': 'platform.shake_event',
  'platform.shake.listen': 'platform.shake_listen',
  'platform.shake.cancel': 'platform.shake_cancel',
};

/// The metric name for [operation]; anything unknown is `other`, never the
/// raw text.
@internal
String metricOperation(String operation) => sdkOperations[operation] ?? 'other';
