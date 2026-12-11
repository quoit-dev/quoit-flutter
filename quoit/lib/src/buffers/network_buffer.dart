import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Most requests kept.
@internal
const maxNetworkEntries = 100;

/// Most bytes kept, all entries together (bodies dominate).
@internal
const int maxNetworkBytes = 1024 * 1024;

/// Text-like content types whose bodies are kept (others: size only).
bool _isText(String? contentType) {
  if (contentType == null) return false;
  final t = contentType.toLowerCase();
  return t.startsWith('text/') ||
      t.contains('json') ||
      t.contains('xml') ||
      t.contains('x-www-form-urlencoded') ||
      t.contains('graphql');
}

/// One half of an exchange, recorded as bytes arrive. Bodies are capped at
/// the contract limit while recording, so memory stays bounded.
@internal
final class RawHttpMessage {
  /// Header name/value pairs as seen on the wire.
  final List<(String, String)> headers = [];

  /// Content type, if any.
  String? contentType;

  final BytesBuilder _body = BytesBuilder(copy: false);

  /// Total body bytes seen (may exceed what is kept).
  int bodySize = 0;

  /// Bytes kept so far.
  int get keptBytes => _body.length;

  /// Records body bytes; keeps at most the contract's body limit.
  void addBody(List<int> data) {
    bodySize += data.length;
    final room = c.ContractLimits.maxBody - _body.length;
    if (room <= 0) return;
    _body.add(data.length <= room ? data : data.sublist(0, room));
  }

  /// Redacted contract form.
  c.HttpMessage toContract(Redactor r) {
    String? body;
    if (_body.isNotEmpty && _isText(contentType)) {
      // Lenient decoding: a body cut mid-character must not fail.
      final text = utf8.decode(_body.toBytes(), allowMalformed: true);
      body = _cut(r.body(text, contentType: contentType));
    }
    return c.HttpMessage(
      headers: [
        for (final (name, value) in headers.take(64))
          c.HttpHeader(
            name: _cutTo(name.isEmpty ? '-' : name, 128),
            value: _cutTo(r.header(name, value), 1024),
          ),
      ],
      contentType: contentType == null || contentType!.isEmpty
          ? null
          : _cutTo(contentType!, 255),
      body: body,
      bodySize: bodySize == 0 ? null : bodySize,
    );
  }
}

String _nonEmpty(String s) => s.isEmpty ? 'unknown' : s;

String _cut(String s) => _cutTo(s, c.ContractLimits.maxBody);

String _cutTo(String s, int max) {
  if (s.length <= max) return s;
  var end = max;
  final unit = s.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return s.substring(0, end);
}

/// A request and its response, completed as they progress.
@internal
final class RawExchange {
  /// Starts an exchange.
  RawExchange(this.time, this.method, this.url);

  /// When the request was opened (device clock).
  final DateTime time;

  /// HTTP method.
  final String method;

  /// Full URL (redacted at send time).
  final Uri url;

  /// Request half.
  final RawHttpMessage request = RawHttpMessage();

  /// Response half, once headers arrived.
  RawHttpMessage? response;

  /// HTTP status, once known.
  int? status;

  /// Time to response headers.
  Duration? duration;

  /// Error type if the request failed.
  String? errorType;

  /// Approximate memory cost.
  int get bytes =>
      256 +
      url.toString().length * 2 +
      request.keptBytes +
      (response?.keptBytes ?? 0);

  /// Redacted contract form.
  c.NetworkEntryV1 toContract(Redactor r) {
    final s = status;
    return c.NetworkEntryV1(
      ts: time.toUtc().toIso8601String(),
      method: _cutTo(method.isEmpty ? 'GET' : method.toUpperCase(), 16),
      url: _cutTo(_nonEmpty(r.url(url.toString())), 2048),
      status: s != null && s >= 100 && s <= 599 ? s : null,
      durationMs: duration?.inMilliseconds.clamp(0, 86400000),
      request: request.toContract(r),
      response: response?.toContract(r),
      errorType: errorType == null ? null : _cutTo(errorType!, 256),
    );
  }
}

/// Ring buffer of recent HTTP exchanges, bounded by count and bytes.
@internal
final class NetworkBuffer {
  NetworkBuffer._();

  /// The buffer.
  static final NetworkBuffer instance = NetworkBuffer._();

  final ListQueue<RawExchange> _entries = ListQueue();

  /// Whether exchanges are recorded.
  bool recording = false;

  /// Starts recording [e] (it keeps filling in as the exchange progresses).
  void add(RawExchange e) {
    if (!recording) return;
    _entries.addLast(e);
    trim();
  }

  /// Evicts the oldest entries beyond the limits. Called as bodies grow.
  void trim() {
    var total = _entries.fold<int>(0, (s, e) => s + e.bytes);
    while (_entries.length > maxNetworkEntries ||
        (total > maxNetworkBytes && _entries.length > 1)) {
      total -= _entries.removeFirst().bytes;
    }
  }

  /// A copy of the current entries, oldest first.
  List<RawExchange> freeze() => List.of(_entries);

  /// Number of entries.
  int get length => _entries.length;

  /// Empties the buffer.
  void clear() => _entries.clear();
}
