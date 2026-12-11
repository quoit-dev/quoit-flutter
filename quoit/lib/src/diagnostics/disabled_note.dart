import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:quoit/src/upload/sha256.dart';
import 'package:quoit/src/upload/transport.dart' show NoteOutcome;
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// The note that the SDK turned itself off after repeated internal failures
/// (ADR-0015): one file in the SDK's private directory, written when the
/// circuit breaker trips and sent after the start-up delay, on this launch
/// or a later one.
///
/// At most one is pending; a newer one replaces it. It belongs to the project
/// key it was written under (stored hashed) and is sent only with that key.
/// It is dropped after [maxAge], when larger than [maxBytes], or when the
/// server refuses it; kept on 429, 5xx and no network. Every method contains
/// its own failures: it also runs after the SDK disabled itself, when the
/// usual guards no longer run anything.
@internal
final class DisabledNoteStore {
  /// Creates a store in [dir] (the SDK's directory).
  DisabledNoteStore(Directory dir, {DateTime Function()? clock})
    : _file = File('${dir.path}/health_pending.json'),
      _now = clock ?? DateTime.now;

  /// How long a note is worth sending.
  static const maxAge = Duration(days: 7);

  /// A note is well under 2 KB; anything larger is not ours and is removed
  /// unread.
  static const int maxBytes = 4 * 1024;

  final File _file;
  final DateTime Function() _now;

  static String _keyHash(String projectKey) =>
      sha256Hex(utf8.encode(projectKey));

  /// Writes [event] for [projectKey], replacing any pending note.
  Future<void> write(
    c.SdkDisabledEventV1 event, {
    required String projectKey,
  }) async {
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'saved_at': _now().toUtc().toIso8601String(),
          'key': _keyHash(projectKey),
          'event': event.toJson(),
        }),
        flush: true,
      );
      await tmp.rename(_file.path);
    } on Object {
      // Best effort: the note is diagnostics, never worth harming the app.
    }
  }

  /// Whether a note for [projectKey] is waiting. A note for another key, an
  /// expired, oversized or unreadable one is removed.
  Future<bool> pendingFor(String projectKey) async =>
      await _read(projectKey) != null;

  /// The pending event for [projectKey], as written (the server validates
  /// it; reading it through the generated parser would cost SDK size).
  Future<Map<String, Object?>?> _read(String projectKey) async {
    try {
      if (!_file.existsSync()) return null;
      if (_file.lengthSync() <= maxBytes) {
        final m = jsonDecode(await _file.readAsString());
        if (m is Map<String, Object?>) {
          final saved = DateTime.tryParse(m['saved_at'] as String? ?? '');
          final age = saved == null ? null : _now().difference(saved);
          final event = m['event'];
          if (age != null &&
              !age.isNegative &&
              age < maxAge &&
              m['key'] == _keyHash(projectKey) &&
              event is Map<String, Object?>) {
            return event;
          }
        }
      }
    } on Object {
      // Falls through to removal.
    }
    await delete();
    return null;
  }

  /// Removes the pending note.
  Future<void> delete() async {
    try {
      if (_file.existsSync()) await _file.delete();
    } on Object {
      // Nothing to do.
    }
  }

  /// Sends the pending note for [projectKey], if any, with [send]. Removes it
  /// unless the server asked to try later, and only if it is still the note
  /// that was sent (a newer one may have been written meanwhile).
  Future<void> sendPending(
    String projectKey,
    Future<NoteOutcome> Function(Map<String, Object?> event) send,
  ) async {
    final event = await _read(projectKey);
    if (event == null) return;
    if (await send(event) == NoteOutcome.retry) return;
    final current = await _read(projectKey);
    if (current != null && current['event_id'] == event['event_id']) {
      await delete();
    }
  }
}
