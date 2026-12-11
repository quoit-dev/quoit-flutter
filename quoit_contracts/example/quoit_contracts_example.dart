// Parses a Quoit SDK config strictly: unknown or invalid values are refused
// with the path of the offending field.
// ignore_for_file: avoid_print
import 'dart:convert';

import 'package:quoit_contracts/quoit_contracts.dart';

/// Parses a valid config, then shows how an invalid one is refused.
void main() {
  const valid = '''
{
  "schema_version": "1",
  "enabled": true,
  "config_ttl_s": 300,
  "triggers": { "shake": true, "button": true },
  "capture": { "logs": true, "network": false, "screenshot": true },
  "upload_hosts": ["uploads.example.com"]
}''';
  final config = SdkConfigV1.fromJson(jsonDecode(valid));
  print('enabled: ${config.enabled}, refresh every ${config.configTtlS} s');

  try {
    SdkConfigV1.fromJson(jsonDecode(valid.replaceFirst('300', '"soon"')));
  } on ContractViolation catch (e) {
    print('refused: $e');
  }
}
