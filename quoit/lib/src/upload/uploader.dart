import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit/src/upload/transport.dart';

/// Schedules a callback; returns a cancel function. Injected for tests.
@internal
typedef Schedule =
    void Function() Function(Duration delay, void Function() run);

void Function() _timerSchedule(Duration delay, void Function() run) =>
    Timer(delay, run).cancel;

/// First retry delay; doubles per attempt, capped at [maxBackoff].
@internal
const baseBackoff = Duration(seconds: 30);

/// Longest delay between attempts.
@internal
const maxBackoff = Duration(hours: 1);

/// Delay after a configuration problem (key not accepted, wrong endpoint).
@internal
const misconfiguredBackoff = Duration(hours: 6);

/// How long an uploaded asset is assumed to still be on the server, so a retry
/// skips it. Well inside the 7 days after which the server removes uploads
/// whose report never arrived (ADR-0003, `incoming/` lifecycle rule).
@internal
const reuseUploadsFor = Duration(hours: 24);

/// Longest wait a server's `Retry-After` can impose.
@internal
const maxRetryAfter = Duration(hours: 24);

/// Environmental failures (disk full, I/O errors) are not SDK faults: they
/// must not count towards the circuit breaker, which would turn the whole SDK
/// off for the process.
bool _environmental(Object error) => error is IOException;

/// Receives internal failures (type only); wired to the circuit breaker.
@internal
typedef ErrorSink = void Function(String operation, Object error);

/// Sends queued reports: presign, upload every asset, then the manifest; a
/// report is deleted only after the server acknowledged it. Every step is
/// idempotent, so each attempt simply starts over.
///
/// One drain runs at a time. Timers exist only while a report is waiting,
/// and [dispose] cancels them.
@internal
final class Uploader {
  /// Creates an uploader.
  Uploader({
    required this.queue,
    required this.transport,
    Schedule? schedule,
    Random? random,
    DateTime Function()? now,
    ErrorSink? onError,
  }) : _onError = onError ?? ((_, _) {}),
       _schedule = schedule ?? _timerSchedule,
       _random = random ?? Random(),
       _now = now ?? DateTime.now;

  /// The queue.
  final ReportQueue queue;

  /// The network.
  final UploadTransport transport;

  final Schedule _schedule;
  final ErrorSink _onError;
  final Random _random;
  final DateTime Function() _now;

  Future<void>? _running;
  bool _again = false;
  bool _disposed = false;

  /// Retry times kept in memory when they could not be persisted (disk
  /// full): without this, a failed state write leaves the stored time in the
  /// past and the uploader would retry in a tight loop.
  final Map<String, DateTime> _holdUntil = {};
  void Function()? _cancelTimer;

  /// Number of reports acknowledged by the server so far.
  int acknowledged = 0;

  /// Called with each report id the server acknowledged (the reporter's
  /// "sent" confirmation). Never allowed to fail an upload pass.
  void Function(String reportId)? onAcknowledged;

  /// Whether a timer is pending.
  bool get hasTimer => _cancelTimer != null;

  /// Full-jitter exponential backoff after [attempts] failures.
  Duration backoff(int attempts) {
    final ceiling = min(
      maxBackoff.inMilliseconds,
      baseBackoff.inMilliseconds * pow(2, min(attempts - 1, 20)).toInt(),
    );
    return Duration(milliseconds: _random.nextInt(max(1, ceiling)) + 1000);
  }

  /// Sends every report that is due. Safe to call often: a call during a
  /// drain schedules one more pass and completes when that pass is done.
  Future<void> drain() {
    if (_disposed) return Future.value();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  /// Never throws: it also runs from timers, where an error would reach the
  /// host app's crash reporting.
  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await _pass();
      } on Object catch (error) {
        _report('upload.pass', error);
        _scheduleAt(_now().add(baseBackoff));
      }
    } while (_again && !_disposed);
  }

  void _report(String operation, Object error) {
    if (!_environmental(error)) _onError(operation, error);
  }

  /// The intended wait of [r]: `updated_at` is written together with
  /// `next_attempt_at`, so their gap (at most [maxRetryAfter]) is it.
  static Duration _waitOf(QueuedReport r) {
    final wait = r.nextAttemptAt.difference(r.updatedAt);
    if (wait.isNegative) return Duration.zero;
    return wait > maxRetryAfter ? maxRetryAfter : wait;
  }

  /// A hold within the longest delay the SDK sets; one left far ahead by a
  /// clock change is ignored.
  DateTime? _validHold(QueuedReport r, DateTime now) {
    final hold = _holdUntil[r.id];
    return hold != null && !hold.isAfter(now.add(maxRetryAfter)) ? hold : null;
  }

  /// `updated_at` in the future means the device clock was corrected
  /// backwards since [r] was scheduled: re-base its retry time on the current
  /// clock, once, keeping the intended wait (or an existing hold).
  Future<void> _rebaseAfterClockChange(QueuedReport r, DateTime now) async {
    final hold = _validHold(r, now);
    r.nextAttemptAt = hold != null && hold.isAfter(now)
        ? hold
        : now.add(_waitOf(r));
    await _persist(r);
  }

  /// When [r] may be tried next: its scheduled time, or a later hold (a state
  /// write failed). Holds apply after the clock rule, so a failed write never
  /// becomes a tight retry loop.
  DateTime _dueAt(QueuedReport r, DateTime now) {
    // Not re-based yet (or its write failed): the hold set by that attempt,
    // else the intended wait from now.
    if (r.updatedAt.isAfter(now)) {
      return _validHold(r, now) ?? now.add(_waitOf(r));
    }
    final due = r.updatedAt.add(_waitOf(r));
    final hold = _validHold(r, now);
    return hold != null && hold.isAfter(due) ? hold : due;
  }

  Future<void> _pass() async {
    _cancel();
    final reports = await queue.list();
    for (final r in reports) {
      if (_disposed) return;
      if (r.status != QueuedStatus.pending) continue;
      final now = _now();
      if (r.updatedAt.isAfter(now)) await _rebaseAfterClockChange(r, now);
      if (_dueAt(r, now).isAfter(now)) continue;
      bool ok;
      try {
        ok = await _attempt(r);
      } on Object catch (error) {
        // A disk or programming error on one report: record it, retry that
        // report later, and stop this pass.
        _report('upload.attempt', error);
        await _deferAfterError(r);
        ok = false;
      }
      // A network failure will hit the next report too: stop this pass.
      if (!ok) break;
    }
    if (_disposed) return;
    final now = _now();
    final waiting = (await queue.list())
        .where((r) => r.status == QueuedStatus.pending)
        .map((r) => _dueAt(r, now));
    if (waiting.isEmpty) return;
    _scheduleAt(waiting.reduce((a, b) => a.isBefore(b) ? a : b));
  }

  void _scheduleAt(DateTime at) {
    if (_disposed) return;
    _cancel();
    final delay = at.difference(_now());
    _cancelTimer = _schedule(delay.isNegative ? Duration.zero : delay, () {
      _cancelTimer = null;
      drain().ignore();
    });
  }

  Future<void> _deferAfterError(QueuedReport r) => _persist(
    r
      ..attempts += 1
      ..nextAttemptAt = _now().add(backoff(r.attempts)),
  );

  /// Saves [r]'s state; if that fails, holds its retry time in memory.
  Future<void> _persist(QueuedReport r) async {
    _holdUntil[r.id] = r.nextAttemptAt;
    try {
      await queue.update(r);
      _holdUntil.remove(r.id);
    } on Object catch (error) {
      _report('upload.persist', error);
    }
  }

  /// Returns false when the network looks unavailable.
  Future<bool> _attempt(QueuedReport report) async {
    final result = await _send(report);
    switch (result) {
      case Ok():
        await queue.delete(report);
        _holdUntil.remove(report.id);
        acknowledged++;
        try {
          onAcknowledged?.call(report.id);
        } on Object catch (error) {
          _report('upload.ack_listener', error);
        }
        return true;
      case Rejected():
        report.status = QueuedStatus.rejected;
        await _persist(report);
        return true;
      case Misconfigured():
        report
          ..attempts += 1
          ..nextAttemptAt = _now().add(misconfiguredBackoff);
        await _persist(report);
        return false;
      case RetryLater(:final retryAfter):
        report.attempts += 1;
        var delay = backoff(report.attempts);
        if (retryAfter != null && retryAfter > delay) {
          delay = retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
        }
        report.nextAttemptAt = _now().add(delay);
        await _persist(report);
        return false;
    }
  }

  Future<Outcome<void>> _send(QueuedReport report) async {
    final List<PreparedAsset> assets;
    try {
      assets = await report.assets();
    } on FormatException {
      // A corrupt manifest: the report can never be sent.
      return const Rejected(0);
    } on PathNotFoundException {
      // A stored file is gone: the report can never be sent intact.
      return const Rejected(0);
    } on IOException catch (error) {
      // Transient (descriptor limit, low memory, I/O error): try again.
      return RetryLater(error.runtimeType.toString());
    }
    if (assets.isNotEmpty) {
      final presigned = await transport.presign(report.id, [
        for (final a in assets) a.descriptor,
      ]);
      final Map<String, UploadTarget> targets;
      switch (presigned) {
        case Ok(:final value):
          targets = value;
        case RetryLater(:final reason, :final retryAfter):
          return RetryLater(reason, retryAfter: retryAfter);
        case Misconfigured():
          return const Misconfigured();
        case Rejected(:final status):
          return Rejected(status);
      }
      for (final a in assets) {
        final now = _now();
        final target = targets[a.assetId];
        if (target == null) return const RetryLater('missing_upload_url');
        final where = _uploadPlace(target.url);
        final done = report.uploadedAt[a.assetId];
        // Skip only a recent upload to the same place. A time in the future
        // means the clock moved back: upload again.
        if (done != null &&
            done.target == where &&
            !done.at.isAfter(now) &&
            now.difference(done.at) < reuseUploadsFor) {
          continue;
        }
        final put = await transport.put(target, a.bytes);
        if (put is! Ok) return put;
        report.uploadedAt[a.assetId] = (at: now, target: where);
        try {
          await queue.update(report);
        } on Object catch (error) {
          // Only an optimisation: at worst the asset is uploaded again.
          _report('upload.record', error);
        }
      }
    }
    return transport.postManifest(report.id, await report.manifest());
  }

  /// Where an upload lands: scheme, host, port and path, without the signed
  /// query (which differs on every presign).
  static String _uploadPlace(Uri url) =>
      '${url.scheme}://${url.authority}${url.path}';

  /// Drains once after [delay] (used at start-up, so uploads never compete
  /// with the app's own start-up work). Replaces any pending timer.
  void drainAfter(Duration delay) {
    if (_disposed) return;
    _cancel();
    _cancelTimer = _schedule(delay, () {
      _cancelTimer = null;
      drain().ignore();
    });
  }

  void _cancel() {
    _cancelTimer?.call();
    _cancelTimer = null;
  }

  /// Stops: cancels the timer and closes connections. A drain in progress
  /// finishes its current request and stops.
  void dispose() {
    _disposed = true;
    _cancel();
    transport.close();
  }
}
