import 'dart:collection';

import 'package:meta/meta.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Most entries kept.
@internal
const maxLogEntries = 500;

/// Most bytes kept (approximate: two per UTF-16 unit plus overhead).
@internal
const int maxLogBytes = 256 * 1024;

/// A captured entry, not yet redacted. Truncated at write time.
@internal
sealed class RawEntry {
  RawEntry(this.time);

  /// When it happened (device clock).
  final DateTime time;

  /// Approximate memory cost.
  int get bytes;

  /// Redacted contract form.
  c.LogEntryV1 toContract(Redactor redactor);

  String get _ts => time.toUtc().toIso8601String();
}

/// debugPrint and print() output.
@internal
final class RawLog extends RawEntry {
  /// Creates an entry; [message] is truncated.
  RawLog(super.time, String message)
    : message = _cut(message, c.ContractLimits.maxLogMessage);

  /// Message.
  final String message;

  @override
  int get bytes => 64 + message.length * 2;

  @override
  c.LogEntryV1 toContract(Redactor redactor) => c.LogLineV1(
    ts: _ts,
    source: c.LogSource.debugPrint,
    message: _cut(redactor.text(message), c.ContractLimits.maxLogMessage),
  );
}

/// A framework error or an uncaught error.
@internal
final class RawError extends RawEntry {
  /// Creates an entry; fields are truncated.
  RawError(
    super.time, {
    required this.source,
    required String errorType,
    required String message,
    String? stack,
  }) : errorType = _cut(errorType.isEmpty ? 'Object' : errorType, 256),
       message = _cut(message, c.ContractLimits.maxLogMessage),
       stack = stack == null ? null : _cut(stack, c.ContractLimits.maxStack);

  /// Where it was caught.
  final c.LogSource source;

  /// Runtime type name.
  final String errorType;

  /// Error message.
  final String message;

  /// Stack trace, if any.
  final String? stack;

  @override
  int get bytes => 96 + (message.length + (stack?.length ?? 0)) * 2;

  @override
  c.LogEntryV1 toContract(Redactor redactor) => c.ErrorLineV1(
    ts: _ts,
    source: source,
    errorType: errorType,
    message: _cut(redactor.text(message), c.ContractLimits.maxLogMessage),
    stack: stack == null
        ? null
        : _cut(redactor.text(stack!), c.ContractLimits.maxStack),
  );
}

/// A route change. Route names only, never arguments.
@internal
final class RawNavigation extends RawEntry {
  /// Creates an entry.
  RawNavigation(super.time, this.action, String? route, String? previous)
    : route = _name(route),
      previous = _name(previous);

  /// What happened.
  final c.NavigationAction action;

  /// Route name after the change.
  final String? route;

  /// Route name before the change.
  final String? previous;

  static String? _name(String? n) =>
      n == null || n.isEmpty ? null : _cut(n, 512);

  @override
  int get bytes => 64 + ((route?.length ?? 0) + (previous?.length ?? 0)) * 2;

  @override
  c.LogEntryV1 toContract(Redactor redactor) {
    String? clean(String? n) => n == null ? null : _nonEmpty(redactor.url(n));
    return c.NavigationLineV1(
      ts: _ts,
      action: action,
      route: clean(route),
      previousRoute: clean(previous),
    );
  }
}

/// A tap in the host app (ADR-0008 amendment 2026-11-04).
@internal
final class RawTap extends RawEntry {
  /// Creates an entry; names and [label] are truncated.
  RawTap(super.time, {required String target, String? screen, String? label})
    : target = _cut(target, 128),
      screen = screen == null ? null : _cut(screen, 128),
      // Cut loosely here and to the contract limit after redaction: cut
      // first, an email or card number would no longer be recognised.
      label = label == null ? null : _cut(label, 512);

  /// Widget type tapped.
  final String target;

  /// The app's screen widget.
  final String? screen;

  /// The tapped widget's label, not yet redacted.
  final String? label;

  @override
  int get bytes =>
      64 + (target.length + (screen?.length ?? 0) + (label?.length ?? 0)) * 2;

  @override
  c.LogEntryV1 toContract(Redactor redactor) {
    final l = label;
    final clean = l == null
        ? null
        : redactor.text(l).replaceAll(_controlOrFormat, '').trim();
    return c.TapLineV1(
      ts: _ts,
      target: target,
      screen: screen,
      label: clean == null || clean.isEmpty
          ? null
          : _cut(clean, c.ContractLimits.maxTapLabel),
    );
  }
}

/// Control and format characters (bidi overrides, zero-width): never in a
/// label, so a label cannot reorder or hide text where it is shown.
final RegExp _controlOrFormat = RegExp(
  '[\u0000-\u001F\u007F-\u009F\u00AD\u061C\u200B-\u200F'
  '\u202A-\u202E\u2060-\u2069\uFEFF]',
);

String? _nonEmpty(String s) => s.isEmpty ? null : _cut(s, 512);

/// [s] cut to [max] UTF-16 units without splitting a surrogate pair.
String _cut(String s, int max) {
  if (s.length <= max) return s;
  var end = max;
  final unit = s.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--; // high surrogate at the edge
  return s.substring(0, end);
}

/// Process-wide ring buffer of logs, errors and navigation, bounded by count
/// and bytes. Appends are O(1); redaction happens when it is frozen.
@internal
final class LogBuffer {
  LogBuffer._();

  /// The buffer.
  static final LogBuffer instance = LogBuffer._();

  final ListQueue<RawEntry> _entries = ListQueue();
  int _bytes = 0;

  /// Whether entries are recorded (false while the SDK is inactive).
  bool recording = false;

  /// Name of the route on screen, kept by `QuoitNavigatorObserver` even
  /// while not recording (the first route is pushed before recording starts).
  /// Unnamed routes (dialogs, sheets, menus) leave it unchanged. Stays in
  /// memory unless a report is made.
  String? currentRoute;

  /// Appends [entry] if recording, evicting the oldest beyond the limits.
  void add(RawEntry entry) {
    if (!recording) return;
    _entries.addLast(entry);
    _bytes += entry.bytes;
    while (_entries.length > maxLogEntries ||
        (_bytes > maxLogBytes && _entries.length > 1)) {
      _bytes -= _entries.removeFirst().bytes;
    }
  }

  /// A copy of the current entries, oldest first.
  List<RawEntry> freeze() => List.of(_entries);

  /// Current memory estimate.
  int get bytes => _bytes;

  /// Number of entries.
  int get length => _entries.length;

  /// Empties the buffer.
  void clear() {
    _entries.clear();
    _bytes = 0;
  }
}

/// Most taps kept: enough to retrace the last steps.
@internal
const maxTaps = 30;

/// The last [maxTaps] taps, kept apart from [LogBuffer] so a chatty app's log
/// output cannot push them out. Merged with the logs, by time, in a report.
@internal
final class TapBuffer {
  TapBuffer._();

  /// The buffer.
  static final TapBuffer instance = TapBuffer._();

  final ListQueue<RawTap> _taps = ListQueue();

  /// Whether taps are recorded (with the logs).
  bool recording = false;

  /// Appends [tap] if recording, dropping the oldest beyond [maxTaps].
  void add(RawTap tap) {
    if (!recording) return;
    _taps.addLast(tap);
    while (_taps.length > maxTaps) {
      _taps.removeFirst();
    }
  }

  /// A copy of the taps, oldest first.
  List<RawTap> freeze() => List.of(_taps);

  /// Number of taps.
  int get length => _taps.length;

  /// Empties the buffer.
  void clear() => _taps.clear();
}

/// [logs] and [taps] (each oldest first) as one list ordered by time.
@internal
List<RawEntry> mergeByTime(List<RawEntry> logs, List<RawTap> taps) {
  if (taps.isEmpty) return logs;
  final out = <RawEntry>[];
  var i = 0;
  var j = 0;
  while (i < logs.length || j < taps.length) {
    if (j >= taps.length ||
        (i < logs.length && !logs[i].time.isAfter(taps[j].time))) {
      out.add(logs[i++]);
    } else {
      out.add(taps[j++]);
    }
  }
  return out;
}
