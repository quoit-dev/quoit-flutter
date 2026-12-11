import 'package:flutter/foundation.dart';

/// Prints one `[Quoit]` line explaining why the SDK is not doing anything
/// and how to fix it. Debug builds only: the developer (or the AI tool reading
/// the console) sees it while setting up, testers' builds stay silent.
@internal
void setupHint(String message) {
  if (!kDebugMode) return;
  try {
    debugPrint('[Quoit] $message');
  } on Object {
    // A hint must never affect the host app.
  }
}

/// Why [value] is not a usable endpoint, as a sentence for [setupHint].
@internal
String endpointHint(String value) {
  final uri = Uri.tryParse(value.trim());
  // Scheme and host only: a rejected value may carry credentials or a token
  // (security review S6), and the console is read by tools too.
  final shown = uri != null && uri.hasAuthority && uri.host.isNotEmpty
      ? '"${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}…"'
      : 'of ${value.length} characters';
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
    return 'Off: endpoint $shown is not a URL. Use your ingest URL, for '
        'example https://ingest.example.com.';
  }
  if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) {
    return 'Off: endpoint $shown must not contain a query, fragment or '
        'credentials.';
  }
  if (uri.scheme == 'http') {
    return 'Off: endpoint $shown uses plain http. That is only allowed for '
        'localhost, 127.0.0.1, ::1 and 10.0.2.2 (the Android emulator), in '
        'debug and profile builds. On an Android phone, keep '
        'http://localhost:8787 and run `adb reverse tcp:8787 tcp:8787`; '
        'otherwise use https.';
  }
  return 'Off: endpoint $shown must use https.';
}
