import 'dart:typed_data';
import 'dart:ui';

import 'package:meta/meta.dart';
import 'package:quoit/src/redaction/redactor.dart' show builtInRulesVersion;
import 'package:quoit_contracts/quoit_contracts.dart';

/// A finished report on the device, before it is queued for upload.
///
/// Everything in it is already redacted: masked regions and the tester's
/// blur areas are burned into [screenshotPng].
@internal
@immutable
final class ReportDraft {
  /// Creates a draft.
  const ReportDraft({
    required this.description,
    required this.shapes,
    required this.maskedRegions,
    this.screenshotPng,
    this.screenshotSize,
    this.widgetPath,
    this.logsNdjson,
    this.networkNdjson,
    this.currentRoute,
    this.screen,
    this.sdkHealth,
    this.networkCapture,
    this.rulesVersion = builtInRulesVersion,
    this.headersRedacted = 0,
    this.logScrubbers = const [],
  });

  /// What the tester wrote (trimmed, 1–5000 characters).
  final String description;

  /// Masked screenshot as PNG, or null if capture failed.
  final Uint8List? screenshotPng;

  /// Logical size of the screenshot.
  final Size? screenshotSize;

  /// Annotations, contract form.
  final List<AnnotationShape> shapes;

  /// What the SDK masked on the device.
  final List<MaskedRegion> maskedRegions;

  /// Widget types under the first box annotation, outermost first.
  final List<String>? widgetPath;

  /// The `logs` asset: redacted `LogEntryV1` lines as UTF-8 NDJSON, or null
  /// if nothing was captured.
  final Uint8List? logsNdjson;

  /// The `network` asset: redacted `NetworkEntryV1` lines as UTF-8 NDJSON,
  /// or null if nothing was captured.
  final Uint8List? networkNdjson;

  /// Route of the last navigation entry (redacted).
  final String? currentRoute;

  /// The app's widget for the screen on top when the report was triggered.
  final String? screen;

  /// The SDK's own failures during this run (ADR-0015), or null.
  final SdkHealthV1? sdkHealth;

  /// Whether network capture was on, so the dashboard can say why a report
  /// has no requests.
  final NetworkCaptureState? networkCapture;

  /// Redaction rules version for the manifest.
  final String rulesVersion;

  /// Header values redacted (manifest redaction block).
  final int headersRedacted;

  /// Text scrubbers that changed something.
  final List<LogScrubber> logScrubbers;
}

/// There is no private storage for the queue on this platform.
@internal
final class StorageUnavailableException implements Exception {
  /// Creates the exception.
  const StorageUnavailableException();
}

/// Receives a finished draft and completes when it is safely handed over.
/// Slice 7 replaces the default with the on-device write-ahead queue.
@internal
typedef ReportSubmitter = Future<void> Function(ReportDraft draft);

/// Keeps the most recent draft in memory only. Nothing is persisted or
/// uploaded, which is why the reporter does not say "sent" while this is the
/// submitter. Only one draft is kept: each holds a full-resolution PNG.
@internal
final class InMemorySubmitter {
  /// The most recent draft (at most one).
  final List<ReportDraft> drafts = [];

  /// The [ReportSubmitter] function.
  Future<void> call(ReportDraft draft) async => drafts
    ..clear()
    ..add(draft);
}
