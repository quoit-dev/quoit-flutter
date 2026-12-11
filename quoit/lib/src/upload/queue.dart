import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:quoit/src/upload/sha256.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Most reports waiting on the device.
@internal
const maxQueuedReports = 20;

/// Most bytes waiting on the device, all reports together.
@internal
const int maxQueuedBytes = 30 * 1024 * 1024;

/// How long a report the server rejected is kept (for support), then deleted.
@internal
const rejectedTtl = Duration(days: 7);

/// Unreadable reports kept for diagnosis (newest first), and for how long.
/// They count towards [maxQueuedBytes], so they can never grow unbounded.
@internal
const maxQuarantined = 5;

/// See [maxQuarantined].
@internal
const quarantineTtl = Duration(days: 7);

/// The queue is full; the new report was not saved.
@internal
final class QueueFullException implements Exception {
  /// Creates the exception.
  const QueueFullException();
}

/// One blob before it is stored: raw bytes plus what the manifest needs.
@internal
final class RawAsset {
  /// Creates a raw asset.
  const RawAsset({
    required this.assetId,
    required this.kind,
    required this.contentType,
    required this.bytes,
    this.gzip = false,
  });

  /// Contract asset id (UUID v4).
  final String assetId;

  /// What the blob is.
  final c.AssetKind kind;

  /// Its media type.
  final c.AssetContentType contentType;

  /// Uncompressed bytes.
  final Uint8List bytes;

  /// Store and upload gzip-compressed (text formats).
  final bool gzip;
}

/// A blob as stored and uploaded, with its contract descriptor.
@internal
final class PreparedAsset {
  /// Creates a prepared asset.
  const PreparedAsset(this.descriptor, this.bytes);

  /// `AssetDescriptor` JSON (asset_id, kind, content_type, content_encoding?,
  /// size_bytes, sha256), describing [bytes].
  final Map<String, Object?> descriptor;

  /// Bytes exactly as uploaded.
  final Uint8List bytes;

  /// Asset id.
  String get assetId => descriptor['asset_id']! as String;
}

/// Compresses and hashes [assets] off the UI isolate: a multi-megabyte
/// screenshot hashed on the UI thread would drop frames.
@internal
Future<List<PreparedAsset>> prepareAssets(List<RawAsset> assets) =>
    Isolate.run(() => [for (final a in assets) _prepare(a)]);

PreparedAsset _prepare(RawAsset a) {
  final bytes = a.gzip
      ? Uint8List.fromList(GZipCodec().encode(a.bytes))
      : a.bytes;
  // Built by the generated contract type, so the descriptor is contract-shaped.
  final descriptor = c.AssetDescriptor(
    assetId: a.assetId,
    kind: a.kind,
    contentType: a.contentType,
    contentEncoding: a.gzip ? c.ContentEncoding.gzip : null,
    sizeBytes: bytes.length,
    sha256: sha256Hex(bytes),
  );
  return PreparedAsset(descriptor.toJson(), bytes);
}

/// Upload status persisted per report.
@internal
enum QueuedStatus {
  /// Waiting to be (re)sent.
  pending,

  /// The server rejected it (4xx validation); never retried.
  rejected,
}

/// One finished asset upload: when, and where to (the upload URL without its
/// signed query). A retry skips the asset only if presign names the same
/// place again: a new endpoint, key or bucket means uploading again.
@internal
typedef UploadRecord = ({DateTime at, String target});

/// A report on disk, as read back.
@internal
final class QueuedReport {
  /// Creates a view of a stored report.
  QueuedReport({
    required this.id,
    required this.dir,
    required this.status,
    required this.attempts,
    required this.nextAttemptAt,
    required this.updatedAt,
    Map<String, UploadRecord>? uploadedAt,
  }) : uploadedAt = uploadedAt ?? {};

  /// Report id (UUID v7; sorts by creation time).
  final String id;

  /// Its directory.
  final Directory dir;

  /// Upload status.
  QueuedStatus status;

  /// Failed attempts so far.
  int attempts;

  /// Earliest time for the next attempt.
  DateTime nextAttemptAt;

  /// Last state change.
  DateTime updatedAt;

  /// When and where each asset was last uploaded (by asset id), so a retry
  /// after a manifest failure does not send the same bytes again.
  final Map<String, UploadRecord> uploadedAt;

  /// The manifest JSON bytes, exactly as they will be sent.
  Future<Uint8List> manifest() =>
      File('${dir.path}/manifest.json').readAsBytes();

  /// Stored assets (descriptor plus bytes), in manifest order.
  Future<List<PreparedAsset>> assets() async {
    final manifest =
        jsonDecode(utf8.decode(await this.manifest())) as Map<String, Object?>;
    final descriptors = (manifest['assets']! as List)
        .cast<Map<String, Object?>>();
    return [
      for (final d in descriptors)
        PreparedAsset(
          d,
          await File('${dir.path}/asset-${d['asset_id']}').readAsBytes(),
        ),
    ];
  }
}

final _idPattern = RegExp(r'^[0-9a-f-]{36}$');

/// How old an unfinished `.tmp` save must be before it counts as interrupted.
@internal
const interruptedAfter = Duration(minutes: 10);

/// Durable on-device queue of finished reports (non-negotiable 2).
///
/// A report is written to `<id>.tmp/`, every file flushed, then the directory
/// is renamed to `<id>/`. The rename is the commit point: only then may the
/// UI say the report is saved. Reports are deleted only after the server
/// acknowledged them. Hashing, compression and writing run off the UI
/// isolate; listing, reading and state updates use asynchronous I/O.
@internal
class ReportQueue {
  /// A queue in [root] (created if needed).
  ReportQueue(this.root, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Queue directory.
  final Directory root;
  final DateTime Function() _now;

  /// Saves a report atomically. Throws [QueueFullException] if the caps would
  /// be exceeded; nothing is written then.
  Future<void> save({
    required String id,
    required Uint8List manifest,
    required List<PreparedAsset> assets,
  }) async {
    if (!_idPattern.hasMatch(id)) throw ArgumentError('bad report id');
    final rootPath = root.path;
    final now = _now().toUtc().toIso8601String();
    final ok = await Isolate.run(
      () => _write(rootPath, id, manifest, assets, now),
    );
    if (!ok) throw const QueueFullException();
  }

  /// Deletes `.tmp` directories left by a write interrupted in an earlier
  /// process (never acknowledged). Runs when the queue is opened. A `.tmp`
  /// changed in the last [interruptedAfter] is left alone: a slow save from a
  /// closed reporter can still be writing it when the queue is reopened (a
  /// config refresh).
  ///
  /// A `.tmp` directory that is complete (manifest, state, and every asset at
  /// its declared size) is promoted instead: after a power loss the rename
  /// can be lost although the tester was already told the report was saved.
  Future<void> cleanInterrupted() async {
    final List<FileSystemEntity> entries;
    try {
      entries = await root.list().toList();
    } on PathNotFoundException {
      return;
    }
    final cutoff = _now().subtract(interruptedAfter);
    for (final entity in entries) {
      if (entity is! Directory || !entity.path.endsWith('.tmp')) continue;
      try {
        // Once per leftover `.tmp`, only when the queue opens.
        if (entity.statSync().modified.isAfter(cutoff)) continue;
      } on Object {
        continue; // Gone meanwhile (its save finished).
      }
      final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final id = name.substring(0, name.length - '.tmp'.length);
      final target = Directory('${root.path}/$id');
      if (_idPattern.hasMatch(id) &&
          // Once per leftover `.tmp`, only when the queue opens.
          !target.existsSync() &&
          await _complete(entity)) {
        try {
          await entity.rename(target.path);
          continue;
        } on Object {
          // Fall through to delete.
        }
      }
      await _tryDelete(entity);
    }
  }

  static Future<bool> _complete(Directory dir) async {
    try {
      final manifest =
          jsonDecode(await File('${dir.path}/manifest.json').readAsString())
              as Map<String, Object?>;
      jsonDecode(await File('${dir.path}/state.json').readAsString());
      for (final a
          in (manifest['assets']! as List).cast<Map<String, Object?>>()) {
        final f = File('${dir.path}/asset-${a['asset_id']}');
        // A missing file throws: incomplete.
        if (await f.length() != a['size_bytes']) return false;
      }
      return true;
    } on Object {
      return false;
    }
  }

  /// Reports on disk, oldest first. Quarantines unreadable reports and
  /// deletes expired rejected ones. Never throws for a single bad entry, and
  /// never touches `.tmp` directories (a save may be in progress).
  ///
  /// Asynchronous I/O throughout: this runs on the UI isolate after the first
  /// frame and on every drain.
  Future<List<QueuedReport>> list() async {
    final List<FileSystemEntity> entries;
    try {
      entries = await root.list().toList();
    } on PathNotFoundException {
      return [];
    }
    final now = _now();
    final out = <QueuedReport>[];
    for (final entity in entries) {
      if (entity is! Directory) continue;
      final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (name.endsWith('.tmp')) continue;
      if (!_idPattern.hasMatch(name)) continue; // quarantine and others
      final report = await _read(entity, name);
      if (report == null) {
        await _quarantine(entity, name);
        continue;
      }
      if (report.status == QueuedStatus.rejected &&
          now.difference(report.updatedAt) > rejectedTtl) {
        await _tryDelete(entity);
        continue;
      }
      out.add(report);
    }
    out.sort((a, b) => a.id.compareTo(b.id));
    return out;
  }

  /// Persists [report]'s status, attempts and next attempt time (atomically).
  Future<void> update(QueuedReport report) async {
    report.updatedAt = _now();
    final tmp = File('${report.dir.path}/state.json.tmp');
    await tmp.writeAsString(_stateJson(report), flush: true);
    await tmp.rename('${report.dir.path}/state.json');
  }

  /// Deletes an acknowledged report.
  Future<void> delete(QueuedReport report) async {
    try {
      await report.dir.delete(recursive: true);
    } on PathNotFoundException {
      // Already gone.
    }
  }

  static String _stateJson(QueuedReport r) => jsonEncode({
    'status': r.status.name,
    'attempts': r.attempts,
    'next_attempt_at': r.nextAttemptAt.toUtc().toIso8601String(),
    'updated_at': r.updatedAt.toUtc().toIso8601String(),
    if (r.uploadedAt.isNotEmpty)
      'uploaded_at': {
        for (final MapEntry(:key, :value) in r.uploadedAt.entries)
          key: {
            'at': value.at.toUtc().toIso8601String(),
            'target': value.target,
          },
      },
  });

  /// Tolerant: a bad or missing entry only means the asset is uploaded again.
  static Map<String, UploadRecord> _uploadedAt(Object? json) {
    if (json is! Map<String, Object?>) return {};
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (value case {
          'at': final String at,
          'target': final String target,
        } when DateTime.tryParse(at) != null)
          key: (at: DateTime.parse(at), target: target),
    };
  }

  Future<QueuedReport?> _read(Directory dir, String id) async {
    try {
      // Throws if the manifest is missing: unreadable, quarantined.
      await File('${dir.path}/manifest.json').length();
      final state =
          jsonDecode(await File('${dir.path}/state.json').readAsString())
              as Map<String, Object?>;
      return QueuedReport(
        id: id,
        dir: dir,
        status: QueuedStatus.values.byName(state['status']! as String),
        attempts: state['attempts']! as int,
        nextAttemptAt: DateTime.parse(state['next_attempt_at']! as String),
        updatedAt: DateTime.parse(state['updated_at']! as String),
        uploadedAt: _uploadedAt(state['uploaded_at']),
      );
    } on Object {
      return null;
    }
  }

  Future<void> _quarantine(Directory dir, String id) async {
    try {
      final q = await Directory('${root.path}/quarantine').create();
      await dir.rename('${q.path}/${_now().millisecondsSinceEpoch}-$id');
      await _pruneQuarantine(q);
    } on Object {
      await _tryDelete(dir);
    }
  }

  /// Keeps the newest [maxQuarantined] entries younger than [quarantineTtl].
  Future<void> _pruneQuarantine(Directory q) async {
    final entries = (await q.list().toList()).whereType<Directory>().toList()
      ..sort((a, b) => b.path.compareTo(a.path)); // names start with a time
    final cutoff = _now().subtract(quarantineTtl).millisecondsSinceEpoch;
    for (final (i, e) in entries.indexed) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final at = int.tryParse(name.split('-').first) ?? 0;
      if (i >= maxQuarantined || at < cutoff) await _tryDelete(e);
    }
  }

  static Future<void> _tryDelete(FileSystemEntity e) async {
    try {
      await e.delete(recursive: true);
    } on Object {
      // Best effort.
    }
  }
}

/// Runs in a background isolate. Returns false if the caps would be exceeded.
bool _write(
  String rootPath,
  String id,
  Uint8List manifest,
  List<PreparedAsset> assets,
  String now,
) {
  final root = Directory(rootPath)..createSync(recursive: true);
  var count = 0;
  var bytes = 0;
  for (final e in root.listSync()) {
    if (e is! Directory || e.path.endsWith('.tmp')) continue;
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (name == 'quarantine') {
      // Counts towards the byte cap, not the report count.
      for (final f in e.listSync(recursive: true).whereType<File>()) {
        bytes += f.lengthSync();
      }
      continue;
    }
    if (!_idPattern.hasMatch(name)) continue;
    count++;
    for (final f in e.listSync().whereType<File>()) {
      bytes += f.lengthSync();
    }
  }
  final incoming =
      manifest.length + assets.fold<int>(0, (s, a) => s + a.bytes.length);
  if (count + 1 > maxQueuedReports || bytes + incoming > maxQueuedBytes) {
    return false;
  }

  final tmp = Directory('$rootPath/$id.tmp');
  if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  tmp.createSync();
  void put(String name, List<int> data) {
    final f = File('${tmp.path}/$name').openSync(mode: FileMode.writeOnly);
    try {
      f
        ..writeFromSync(data)
        ..flushSync();
    } finally {
      f.closeSync();
    }
  }

  for (final a in assets) {
    put('asset-${a.assetId}', a.bytes);
  }
  put('manifest.json', manifest);
  put(
    'state.json',
    utf8.encode(
      jsonEncode({
        'status': 'pending',
        'attempts': 0,
        'next_attempt_at': now,
        'updated_at': now,
      }),
    ),
  );
  // Commit point.
  final target = Directory('$rootPath/$id');
  if (target.existsSync()) target.deleteSync(recursive: true);
  tmp.renameSync(target.path);
  return true;
}
