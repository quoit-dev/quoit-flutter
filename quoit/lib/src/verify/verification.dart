import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:meta/meta.dart';
import 'package:quoit/src/fix_installer.dart';
import 'package:quoit/src/upload/transport.dart';

/// Installs that had a report acknowledged this recently are asked about
/// fixes (ADR-0014 amendment).
@internal
const verificationReportWindow = Duration(days: 60);

/// ...and installs that were offered a fix this recently, so a fix delivered
/// after the report window still gets its answer.
@internal
const verificationSeenWindow = Duration(days: 14);

/// How long the app must have been away before a resume checks for a fix
/// again: "Later" puts a prompt away until the next launch, or until the
/// tester comes back after this long.
@internal
const verificationAwayBeforeRecheck = Duration(minutes: 30);

/// An answer the server has not accepted after this long is dropped, so a
/// stuck answer never keeps the install out of the loop for good. The server
/// takes an answer up to 15 days after delivery, even after it recorded
/// `no_answer` at 7 (ADR-0014 amendment 2026-12-09): an answer given offline
/// still counts. A dropped answer is not remembered as given, so the tester
/// is asked again while the fix is still waiting.
@internal
const verificationAnswerLifetime = Duration(days: 8);

/// The contract's limit for the note (UTF-16 code units).
@internal
const maxVerificationNote = 2000;

/// [note] cut to [maxVerificationNote] code units on a character boundary
/// (after redaction, which can make text longer); null when empty.
@internal
String? limitNote(String? note) {
  final text = note?.trim() ?? '';
  if (text.isEmpty) return null;
  if (text.length <= maxVerificationNote) return text;
  final out = StringBuffer();
  for (final c in text.characters) {
    if (out.length + c.length > maxVerificationNote) break;
    out.write(c);
  }
  return out.toString();
}

/// What to show the tester about a waiting fix.
@internal
sealed class VerificationPrompt {
  const VerificationPrompt(this.fix);

  /// The fix the prompt is about.
  final PendingFix fix;
}

/// The fix is in a new build the tester has not installed yet: offer it.
@internal
final class InstallBuildPrompt extends VerificationPrompt {
  /// Creates the prompt.
  const InstallBuildPrompt(super.fix, this.url);

  /// The build link (https, checked).
  final Uri url;
}

/// The fix is a code push patch not on this device yet: offer to install it.
@internal
final class InstallFixPrompt extends VerificationPrompt {
  /// Creates the prompt.
  const InstallFixPrompt(super.fix, this.track);

  /// The track with the fix.
  final String track;
}

/// The patch is downloaded: the tester restarts the app to run it.
@internal
final class RestartPrompt extends VerificationPrompt {
  /// Creates the prompt.
  const RestartPrompt(super.fix);
}

/// The tester runs the fix: ask "Is this fixed?".
@internal
final class AskFixedPrompt extends VerificationPrompt {
  /// Creates the prompt.
  const AskFixedPrompt(super.fix, this.screenshot);

  /// The report's original screenshot, if it could be fetched.
  final Uint8List? screenshot;
}

/// The reporter's answer, kept on disk until the server accepts it.
@internal
@immutable
final class VerificationAnswer {
  /// Creates an answer. [note] must already be redacted.
  const VerificationAnswer({
    required this.attemptId,
    required this.fixed,
    this.note,
    this.savedAt,
  });

  /// The attempt answered.
  final String attemptId;

  /// Fixed, or still broken.
  final bool fixed;

  /// Optional words from the tester, redacted on the device.
  final String? note;

  /// When it was saved on the device (null: just made).
  final DateTime? savedAt;

  /// The same answer without its note.
  VerificationAnswer withoutNote() =>
      VerificationAnswer(attemptId: attemptId, fixed: fixed, savedAt: savedAt);

  /// The `VerificationAnswerV1` body.
  Map<String, Object?> toBody() => {
    'result': fixed ? 'fixed' : 'still_broken',
    if (note != null && note!.isNotEmpty) 'note': note,
  };
}

/// The calls the verification check makes.
@internal
abstract interface class VerificationApi {
  /// See [HttpUploadTransport.fetchPendingFix].
  Future<PendingFix?> pending(String installId);

  /// See [HttpUploadTransport.fetchFixScreenshot].
  Future<Uint8List?> screenshot(String installId, String attemptId);

  /// See [HttpUploadTransport.postAnswer].
  Future<AnswerDelivery> answer(String installId, VerificationAnswer answer);

  /// Releases connections.
  void close();
}

/// [VerificationApi] over [HttpUploadTransport].
@internal
final class HttpVerificationApi implements VerificationApi {
  /// Creates the API on [transport], which it closes.
  HttpVerificationApi(this.transport);

  /// The underlying transport.
  final HttpUploadTransport transport;

  @override
  Future<PendingFix?> pending(String installId) =>
      transport.fetchPendingFix(installId);

  @override
  Future<Uint8List?> screenshot(String installId, String attemptId) =>
      transport.fetchFixScreenshot(installId, attemptId);

  @override
  Future<AnswerDelivery> answer(String installId, VerificationAnswer answer) =>
      transport.postAnswer(installId, answer.attemptId, answer.toBody());

  @override
  void close() => transport.close();
}

/// The small state the check keeps in the SDK's private directory: when a
/// fix was last offered, which prompts were put away, and an answer not yet
/// accepted by the server. Every read and write is best effort.
@internal
final class VerificationStore {
  /// Creates a store in [dir].
  VerificationStore(Directory dir) : _file = File('${dir.path}/verification');

  final File _file;

  Future<Map<String, Object?>> _read() async {
    try {
      final json = jsonDecode(await _file.readAsString());
      return json is Map<String, Object?> ? json : {};
    } on Object {
      return {};
    }
  }

  Future<void> _write(Map<String, Object?> state) async {
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode(state), flush: true);
      await tmp.rename(_file.path);
    } on Object {
      // Not kept: at worst a prompt or an answer is repeated.
    }
  }

  /// When a fix was last offered to this install.
  Future<DateTime?> lastSeen() async {
    final ms = (await _read())['seen'];
    return ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Records that a fix was offered at [now].
  Future<void> markSeen(DateTime now) async =>
      _write({...await _read(), 'seen': now.millisecondsSinceEpoch});

  /// Whether the prompt [kind] for [attemptId] is put away at [now].
  Future<bool> snoozed(String attemptId, String kind, DateTime now) async {
    final s = (await _read())['snooze'];
    if (s is! Map<String, Object?>) return false;
    final until = s['$attemptId/$kind'];
    return until is int && now.millisecondsSinceEpoch < until;
  }

  /// Puts the prompt [kind] for [attemptId] away until [until]. Only the
  /// latest one is kept: an older attempt is never asked about again.
  Future<void> snooze(String attemptId, String kind, DateTime until) async =>
      _write({
        ...await _read(),
        'snooze': {'$attemptId/$kind': until.millisecondsSinceEpoch},
      });

  /// Whether the tester chose to try the fix for [attemptId] before
  /// answering: the question then waits as a small pill, also after a
  /// restart.
  Future<bool> trying(String attemptId) async =>
      (await _read())['trying'] == attemptId;

  /// Records that the tester is trying the fix for [attemptId] first. Only
  /// the latest attempt is kept.
  Future<void> markTrying(String attemptId) async =>
      _write({...await _read(), 'trying': attemptId});

  /// The answer waiting to be sent, if any.
  Future<VerificationAnswer?> pendingAnswer() async {
    final a = (await _read())['answer'];
    if (a is! Map<String, Object?>) return null;
    final id = a['attempt_id'];
    final fixed = a['fixed'];
    final note = a['note'];
    final saved = a['saved'];
    if (id is! String || fixed is! bool) return null;
    return VerificationAnswer(
      attemptId: id,
      fixed: fixed,
      note: note is String ? note : null,
      savedAt: saved is int ? DateTime.fromMillisecondsSinceEpoch(saved) : null,
    );
  }

  /// Keeps [answer] until [clearAnswer]; it replaces any earlier one.
  Future<void> saveAnswer(VerificationAnswer answer, DateTime now) async =>
      _write({
        ...await _read(),
        'answer': {
          'attempt_id': answer.attemptId,
          'fixed': answer.fixed,
          if (answer.note != null) 'note': answer.note,
          'saved': (answer.savedAt ?? now).millisecondsSinceEpoch,
        },
      });

  /// Attempts answered from this install (the last few): not asked again
  /// while the server catches up.
  Future<Set<String>> answered() async {
    final ids = (await _read())['answered'];
    return {
      if (ids is List<Object?>)
        for (final id in ids)
          if (id is String) id,
    };
  }

  /// Forgets the waiting answer; [answeredId] joins [answered].
  Future<void> clearAnswer({String? answeredId}) async {
    final state = await _read()
      ..remove('answer');
    if (answeredId != null) {
      final ids = [...await answered(), answeredId];
      state['answered'] = ids.sublist(ids.length > 5 ? ids.length - 5 : 0);
    }
    await _write(state);
  }
}

/// Sends the waiting answer, if any. Returns true when nothing is left.
/// With [closeAfterSend], the connection is released as soon as the server
/// has answered, not after the local bookkeeping.
///
/// An answer older than [verificationAnswerLifetime] is dropped unsent. One
/// the server refuses with its note (a note it will not take must never cost
/// the answer itself) is sent once more without it.
@internal
Future<bool> flushAnswer({
  required VerificationStore store,
  required VerificationApi api,
  required String installId,
  bool closeAfterSend = false,
  DateTime? now,
}) async {
  final answer = await store.pendingAnswer();
  if (answer == null) return true;
  final at = now ?? DateTime.now();
  final saved = answer.savedAt;
  if (saved == null || at.difference(saved) > verificationAnswerLifetime) {
    await store.clearAnswer();
    return true;
  }
  var outcome = await api.answer(installId, answer);
  if (outcome == AnswerDelivery.dropped && answer.note != null) {
    outcome = await api.answer(installId, answer.withoutNote());
  }
  if (closeAfterSend) api.close();
  if (outcome == AnswerDelivery.retry) return false;
  await store.clearAnswer(answeredId: answer.attemptId);
  return true;
}

/// Decides what to show about a waiting fix (ADR-0014), or null for nothing.
///
/// Asks the server only if this install had a report acknowledged within
/// [verificationReportWindow] or was offered a fix within
/// [verificationSeenWindow], and has no answer still waiting to be sent.
/// [stillWanted] is asked before each request: false (the kill switch, a
/// config turning verification off) stops the check.
@internal
Future<VerificationPrompt?> checkForFix({
  required VerificationStore store,
  required VerificationApi api,
  required String installId,
  required DateTime? lastReportAt,
  required String buildNumber,
  required bool Function(Uri) canOpen,
  QuoitFixInstaller? installer,
  bool Function()? stillWanted,
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  bool wanted() => stillWanted?.call() ?? true;
  // The kill switch and the config stop the waiting answer's POST too.
  if (!wanted()) return null;
  // An answer not yet accepted comes first; nothing new is asked meanwhile.
  if (!await flushAnswer(
    store: store,
    api: api,
    installId: installId,
    now: at,
  )) {
    return null;
  }
  final seen = await store.lastSeen();
  bool within(DateTime? t, Duration window) =>
      t != null &&
      !t.isAfter(at.add(const Duration(minutes: 5))) &&
      at.difference(t) < window;
  if (!within(lastReportAt, verificationReportWindow) &&
      !within(seen, verificationSeenWindow)) {
    return null;
  }
  if (!wanted()) return null;
  final fix = await api.pending(installId);
  if (fix == null || !wanted()) return null;
  // Code push needs an installer (the quoit_shorebird add-on); newer
  // delivery kinds are skipped. Neither keeps this install checking.
  final patch = fix.patchNumber;
  // Only the fix's own track (`bugloop-<fix id>`, derived by the server),
  // never another one a server bug or a customer's own installer might accept.
  // Keeps the codename: tracks are stored on the server and on Shorebird
  // (ADR-0018 phase C).
  final track = 'bugloop-${fix.attemptId}';
  final shorebird =
      fix.delivery == 'shorebird' &&
      installer != null &&
      patch != null &&
      fix.track == track;
  if (fix.delivery != 'build_link' && !shorebird) return null;
  // Answered already; the server has not caught up yet.
  if ((await store.answered()).contains(fix.attemptId)) return null;
  await store.markSeen(at);
  if (shorebird) {
    // Patch numbers grow per release: a later patch carries the fix too.
    final running = await _quietly(installer.runningPatch);
    if (running == null || running < patch) {
      final downloaded = await _quietly(installer.downloadedPatch);
      if (downloaded != null && downloaded >= patch) return RestartPrompt(fix);
      if (await store.snoozed(fix.attemptId, 'install', at)) return null;
      return InstallFixPrompt(fix, track);
    }
    return _ask(store, api, installId, fix, at, wanted);
  }
  final reported = fix.reportedBuildNumber;
  final url = fix.buildUrl;
  // Still on the build the report came from: offer the new one first.
  if (reported != null && reported == buildNumber) {
    if (url == null || !canOpen(url)) return null;
    if (await store.snoozed(fix.attemptId, 'install', at)) return null;
    return InstallBuildPrompt(fix, url);
  }
  return _ask(store, api, installId, fix, at, wanted);
}

Future<VerificationPrompt?> _ask(
  VerificationStore store,
  VerificationApi api,
  String installId,
  PendingFix fix,
  DateTime at,
  bool Function() wanted,
) async {
  if (await store.snoozed(fix.attemptId, 'ask', at) || !wanted()) return null;
  // Fetched now: the route stops serving it once the answer is applied.
  final screenshot = fix.hasScreenshot
      ? await api.screenshot(installId, fix.attemptId)
      : null;
  return AskFixedPrompt(fix, screenshot);
}

/// The app's installer is someone else's code: a failure means "unknown",
/// never an SDK failure that could trip the circuit breaker.
Future<int?> _quietly(Future<int?> Function() read) async {
  try {
    return await read();
  } on Object {
    return null;
  }
}
