import 'package:flutter/foundation.dart';

/// Hosts that may use plain HTTP: local development only (the Android
/// emulator reaches the host machine at 10.0.2.2).
const _localHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};

/// Parses and checks the ingest endpoint. Returns null if unusable:
/// HTTPS is required, except for local development hosts in debug and
/// profile builds (on a real phone, 10.0.2.2 is an ordinary routable address,
/// so release builds never allow plain HTTP).
@internal
Uri? parseEndpoint(String value, {bool allowLocalHttp = !kReleaseMode}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
  if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) return null;
  if (uri.scheme == 'https') return uri;
  if (allowLocalHttp &&
      uri.scheme == 'http' &&
      _localHosts.contains(uri.host)) {
    return uri;
  }
  return null;
}

/// The contract's email pattern (quoit.v1.schema.json, IdentifiedReporter),
/// so an accepted address is never rejected by the server (cross-checked
/// against the generated parser in tests).
final _email = RegExp(
  r"^(?:[A-Za-z0-9_'+\-]+\.)*[A-Za-z0-9_'+\-]*[A-Za-z0-9_+-]@"
  r'(?:[A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}$',
);

/// Whether an identified reporter fits the contract (`user_id` 1–128,
/// optional `email` up to 254).
@internal
bool validReporter(String userId, String? email) {
  final id = userId.trim();
  if (id.isEmpty || id.length > 128) return false;
  if (email == null) return true;
  return email.length <= 254 && _email.hasMatch(email);
}
