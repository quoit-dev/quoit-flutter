import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/redaction/redactor.dart' show builtInRulesVersion;
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit/src/version.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// The manifest would exceed the contract's size cap.
@internal
final class ManifestTooLargeException implements Exception {
  /// Creates the exception.
  const ManifestTooLargeException();
}

/// Who reports, after validation.
@internal
typedef ReporterIdentity = ({String installId, String? userId, String? email});

/// Device facts gathered at send time.
@internal
typedef DeviceFacts = ({
  c.Platform platform,
  String locale,
  double widthPx,
  double heightPx,
  double pixelRatio,
  c.BuildMode buildMode,
  String dartVersion,
});

/// A screen dimension in device pixels, within the contract (1–32768).
int _px(double v) => v.isFinite ? v.round().clamp(1, 32768) : 1;

String _text(String? value, int max, String fallback) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return fallback;
  if (v.length <= max) return v;
  var end = max;
  final unit = v.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return v.substring(0, end);
}

/// Distribution channel reported in `build.channel`.
@internal
String? channelOf(InstallSource source) => switch (source) {
  InstallSource.testFlight => 'testflight',
  InstallSource.firebaseAppDistribution => 'firebase_app_distribution',
  InstallSource.developer => 'developer',
  InstallSource.appStore => 'app_store',
  InstallSource.googlePlay => 'google_play',
  InstallSource.otherStore => 'other_store',
  InstallSource.unknown => null,
};

/// Builds the manifest JSON (UTF-8). Every value from the host, the platform
/// or the device is clamped to the contract, because a manifest the server
/// rejects would leave the report stuck. Throws
/// [ManifestTooLargeException] above the 64 KB cap.
@internal
Uint8List buildManifest({
  required String reportId,
  required DateTime createdAt,
  required ReporterIdentity reporter,
  required AppInfo app,
  required DeviceDetails device,
  required InstallSource source,
  required DeviceFacts facts,
  required ReportDraft draft,
  required List<PreparedAsset> assets,
  String? screenshotAssetId,
  String? annotationsAssetId,
}) {
  final userId = reporter.userId;
  final manifest = c.ReportManifestV1(
    reportId: reportId,
    deviceCreatedAt: createdAt.toUtc().toIso8601String(),
    reporter: userId == null
        ? c.GuestReporter(installId: reporter.installId)
        : c.IdentifiedReporter(
            installId: reporter.installId,
            userId: _text(userId, 128, 'unknown'),
            email: reporter.email,
          ),
    build: c.BuildInfo(
      appId: _text(app.appId, 255, 'unknown'),
      appVersion: _text(app.version, 64, '0'),
      buildNumber: _text(app.buildNumber, 32, '0'),
      buildMode: facts.buildMode,
      channel: channelOf(source),
      sdkVersion: sdkVersion,
      dartVersion: _text(facts.dartVersion.split(' ').first, 64, 'unknown'),
    ),
    device: c.DeviceInfo(
      platform: facts.platform,
      osVersion: _text(device.osVersion, 128, 'unknown'),
      model: _text(device.model, 128, 'unknown'),
      locale: _text(facts.locale, 35, 'und'),
      orientation: _px(facts.widthPx) > _px(facts.heightPx)
          ? c.Orientation.landscape
          : c.Orientation.portrait,
      screen: c.ScreenInfo(
        widthPx: _px(facts.widthPx),
        heightPx: _px(facts.heightPx),
        pixelRatio: facts.pixelRatio.isFinite
            ? facts.pixelRatio.clamp(0.5, 8.0)
            : 1.0,
      ),
    ),
    content: c.ReportContent(
      description: draft.description,
      customMetadata: const [],
      formFields: const [],
    ),
    // Filled in below with the prepared descriptors (already built by the
    // generated AssetDescriptor): re-parsing them would pull the generated
    // parsers into host apps (~10 KB) for no benefit.
    assets: const [],
    annotations: annotationsAssetId == null || screenshotAssetId == null
        ? null
        : c.AnnotationsRef(
            assetId: annotationsAssetId,
            canvasAssetId: screenshotAssetId,
            shapeCount: draft.shapes.length,
          ),
    widgetPath: draft.widgetPath,
    currentRoute: draft.currentRoute == null
        ? null
        : _text(draft.currentRoute, c.ContractLimits.maxCurrentRoute, '/'),
    screen: draft.screen == null
        ? null
        : _text(draft.screen, c.ContractLimits.maxScreen, 'unknown'),
    sdkHealth: draft.sdkHealth,
    networkCapture: draft.networkCapture,
    redaction: c.RedactionInfo(
      rulesVersion: _text(draft.rulesVersion, 32, builtInRulesVersion),
      maskedRegions: draft.maskedRegions
          .take(c.ContractLimits.maxMaskedRegions)
          .toList(),
      headersRedacted: draft.headersRedacted.clamp(0, 1000000),
      logScrubbers: draft.logScrubbers
          .toSet()
          .take(c.ContractLimits.maxLogScrubbers)
          .toList(),
    ),
  );
  final json = manifest.toJson()
    ..['assets'] = [for (final a in assets) a.descriptor];
  final bytes = utf8.encode(jsonEncode(json));
  if (bytes.length > c.ContractLimits.maxManifestBytes) {
    throw const ManifestTooLargeException();
  }
  return bytes;
}
