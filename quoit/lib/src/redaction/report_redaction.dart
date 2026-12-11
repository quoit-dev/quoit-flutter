import 'dart:convert';
import 'dart:isolate';

import 'package:meta/meta.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/buffers/network_buffer.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// A report's captured data after on-device redaction.
@internal
typedef RedactedCapture = ({
  List<String> logs,
  List<String> network,
  String? route,
  String rulesVersion,
  int headersRedacted,
  List<c.LogScrubber> scrubbers,
});

/// Redacts and encodes frozen logs, network exchanges and the current route
/// (NDJSON lines), off the UI isolate.
@internal
Future<RedactedCapture> redactForReport({
  required List<RawEntry> logs,
  required List<RawExchange> network,
  required String? route,
  required QuoitRedaction rules,
}) => Isolate.run(() {
  final r = Redactor(rules);
  final redactedRoute = route == null ? null : r.url(route);
  return (
    logs: [for (final e in logs) jsonEncode(e.toContract(r).toJson())],
    network: [for (final e in network) jsonEncode(e.toContract(r).toJson())],
    route: redactedRoute,
    rulesVersion: r.rulesVersion,
    headersRedacted: r.headersRedacted,
    scrubbers: r.scrubbers.toList(),
  );
});
