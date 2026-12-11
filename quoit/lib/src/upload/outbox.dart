import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/report/manifest.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit/src/upload/uploader.dart';
import 'package:quoit/src/upload/uuid.dart';
import 'package:quoit/src/version.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Delay before pending reports are sent after the app starts.
@internal
const startupUploadDelay = Duration(seconds: 10);

/// Turns finished drafts into durable queued reports and sends them.
@internal
final class Outbox {
  Outbox._(
    this._queue,
    this._uploader,
    this.installId,
    this._uuids,
    this._dir,
  ) {
    _uploader.onAcknowledged = (id) {
      _recordAcknowledged();
      _recentlySent.add(id);
      if (_recentlySent.length > 20) _recentlySent.remove(_recentlySent.first);
      _whenSent.remove(id)?.call();
    };
  }

  /// Callbacks waiting for a report to be acknowledged, by report id.
  final Map<String, void Function()> _whenSent = {};

  /// The last few acknowledged ids: an upload can finish before anyone waits.
  final Set<String> _recentlySent = <String>{};

  /// Calls [onSent] once the server acknowledges [reportId] (at most once;
  /// at once if it already was). Returns a function that stops waiting.
  void Function() whenSent(String reportId, void Function() onSent) {
    if (_recentlySent.contains(reportId)) {
      onSent();
      return () {};
    }
    _whenSent[reportId] = onSent;
    return () => _whenSent.remove(reportId);
  }

  /// Opens the outbox in [dir] (the SDK's private, not-backed-up directory).
  static Future<Outbox> open({
    required Directory dir,
    required UploadTransport transport,
    Uuids? uuids,
    Schedule? schedule,
    ErrorSink? onError,
  }) async {
    final ids = uuids ?? Uuids();
    final queue = ReportQueue(Directory('${dir.path}/queue'));
    await queue.cleanInterrupted();
    final uploader = Uploader(
      queue: queue,
      transport: transport,
      schedule: schedule,
      onError: onError,
    );
    return Outbox._(queue, uploader, await _installId(dir, ids), ids, dir);
  }

  /// Creates [HttpUploadTransport] for [endpoint].
  static HttpUploadTransport httpTransport(
    Uri endpoint,
    String projectKey, {
    Set<String> uploadHosts = const {},
  }) => HttpUploadTransport(
    endpoint: endpoint,
    projectKey: projectKey,
    sdkVersion: sdkVersion,
    uploadHosts: uploadHosts,
  );

  final ReportQueue _queue;
  final Uploader _uploader;
  final Uuids _uuids;
  final Directory _dir;

  /// The SDK's private directory this outbox lives in.
  Directory get dir => _dir;

  File get _lastSentFile => File('${_dir.path}/last_report_sent');

  /// Remembers when this install last had a report acknowledged: the SDK
  /// asks whether a fix works only on installs that reported recently
  /// (ADR-0014). Best effort.
  void _recordAcknowledged() {
    _lastSentFile
        .writeAsString('${DateTime.now().millisecondsSinceEpoch}', flush: true)
        .then((_) {}, onError: (Object _) {})
        .ignore();
  }

  /// When this install last had a report acknowledged, or null if never (or
  /// unreadable).
  Future<DateTime?> lastAcknowledgedAt() async {
    try {
      final ms = int.tryParse((await _lastSentFile.readAsString()).trim());
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } on Object {
      return null;
    }
  }

  /// Random per-install id (persisted), the guest reporter's identity.
  final String installId;

  /// The uploader (tests).
  @visibleForTesting
  Uploader get uploader => _uploader;

  static final _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static Future<String> _installId(Directory dir, Uuids ids) async {
    final file = File('${dir.path}/install_id');
    try {
      final existing = (await file.readAsString()).trim();
      if (_uuidPattern.hasMatch(existing)) return existing;
    } on Object {
      // Missing or unreadable: create one.
    }
    final id = ids.v4();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(id, flush: true);
    await tmp.rename(file.path);
    return id;
  }

  /// Saves [draft] durably, then starts sending it. Returns the report id once
  /// the report is safely on disk (it may not be uploaded yet). Throws
  /// [QueueFullException] or [ManifestTooLargeException]; nothing is saved
  /// then.
  Future<String> enqueue(
    ReportDraft draft, {
    required ({String? userId, String? email}) identity,
    required AppInfo app,
    required DeviceDetails device,
    required InstallSource source,
    required DeviceFacts facts,
    DateTime? now,
  }) async {
    final reportId = _uuids.v7();
    final screenshotId = draft.screenshotPng == null ? null : _uuids.v4();
    final annotationsId = screenshotId != null && draft.shapes.isNotEmpty
        ? _uuids.v4()
        : null;
    final raw = <RawAsset>[
      if (screenshotId != null)
        RawAsset(
          assetId: screenshotId,
          kind: c.AssetKind.screenshot,
          contentType: c.AssetContentType.imagePng,
          bytes: draft.screenshotPng!,
        ),
      if (annotationsId != null)
        RawAsset(
          assetId: annotationsId,
          kind: c.AssetKind.annotations,
          contentType: c.AssetContentType.applicationJson,
          gzip: true,
          bytes: Uint8List.fromList(
            utf8.encode(
              jsonEncode(
                c.AnnotationsDocumentV1(
                  canvasAssetId: screenshotId!,
                  shapes: draft.shapes,
                ).toJson(),
              ),
            ),
          ),
        ),
      if (draft.logsNdjson != null)
        RawAsset(
          assetId: _uuids.v4(),
          kind: c.AssetKind.logs,
          contentType: c.AssetContentType.applicationXNdjson,
          gzip: true,
          bytes: draft.logsNdjson!,
        ),
      if (draft.networkNdjson != null)
        RawAsset(
          assetId: _uuids.v4(),
          kind: c.AssetKind.network,
          contentType: c.AssetContentType.applicationXNdjson,
          gzip: true,
          bytes: draft.networkNdjson!,
        ),
    ];
    final prepared = await prepareAssets(raw);
    final manifest = buildManifest(
      reportId: reportId,
      createdAt: now ?? DateTime.now(),
      reporter: (
        installId: installId,
        userId: identity.userId,
        email: identity.email,
      ),
      app: app,
      device: device,
      source: source,
      facts: facts,
      draft: draft,
      assets: prepared,
      screenshotAssetId: screenshotId,
      annotationsAssetId: annotationsId,
    );
    await _queue.save(id: reportId, manifest: manifest, assets: prepared);
    // Fire and forget: the report is safe on disk; failures are retried.
    _uploader.drain().ignore();
    return reportId;
  }

  /// Sends pending reports after [startupUploadDelay] if there are any.
  /// Creates no timer and no network connection when the queue is empty.
  Future<void> resumeAfterStartup() async {
    final reports = await _queue.list();
    if (reports.any((r) => r.status == QueuedStatus.pending)) {
      _uploader.drainAfter(startupUploadDelay);
    }
  }

  /// Sends due reports now (e.g. when the app returns to the foreground).
  void drainNow() => _uploader.drain().ignore();

  /// Cancels timers and closes connections. Queued reports stay on disk.
  void dispose() => _uploader.dispose();
}
