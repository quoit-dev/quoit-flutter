import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/platform/current_platform.dart';
import 'package:quoit/src/sdk_zone.dart';

/// How a request ended, as far as retrying is concerned.
@internal
sealed class Outcome<T> {
  const Outcome();
}

/// Success.
@internal
final class Ok<T> extends Outcome<T> {
  /// Creates a success.
  const Ok(this.value);

  /// Result.
  final T value;
}

/// Network error, timeout, 5xx, 429, a transient upload failure or local I/O:
/// try again later.
@internal
final class RetryLater<T> extends Outcome<T> {
  /// Creates a retryable failure.
  const RetryLater(this.reason, {this.retryAfter});

  /// Error type or status, for diagnostics (never a body).
  final String reason;

  /// The server's `Retry-After`, if it sent one: wait at least this long.
  final Duration? retryAfter;
}

/// The server refuses for a reason the report itself cannot fix: project
/// key not accepted (401/403 on the API), a wrong endpoint (404, 405 and
/// other unexpected codes) or upload URLs it should not have issued. Back off
/// for hours; never discard.
@internal
final class Misconfigured<T> extends Outcome<T> {
  /// Creates a configuration failure.
  const Misconfigured();
}

/// 400, 409, 413 or 422 from the API, or 413 from an upload: the server will
/// never accept this report. (409: its id is already used by another project,
/// ADR-0003.)
@internal
final class Rejected<T> extends Outcome<T> {
  /// Creates a terminal failure.
  const Rejected(this.status);

  /// HTTP status.
  final int status;
}

/// One presigned upload.
@internal
final class UploadTarget {
  /// Creates a target.
  const UploadTarget(this.url, this.headers);

  /// Where to PUT.
  final Uri url;

  /// Headers to send unchanged (part of the signature).
  final List<(String, String)> headers;
}

/// The three calls of the two-phase upload (ARCHITECTURE §4).
@internal
abstract interface class UploadTransport {
  /// Phase 1: one upload URL per asset, by asset id.
  Future<Outcome<Map<String, UploadTarget>>> presign(
    String reportId,
    List<Map<String, Object?>> assets,
  );

  /// Uploads one blob.
  Future<Outcome<void>> put(UploadTarget target, Uint8List bytes);

  /// Phase 2: the manifest. Ok only for a 202 naming [reportId].
  Future<Outcome<void>> postManifest(String reportId, Uint8List manifest);

  /// Releases connections.
  void close();
}

/// Ingest API responses. The retry policy is frozen into every shipped SDK,
/// so it is listed in ARCHITECTURE §4.
Outcome<T> _classifyApi<T>(int status, {Duration? retryAfter}) {
  if (status == 408 || status == 429 || status >= 500) {
    return RetryLater<T>('http_$status', retryAfter: retryAfter);
  }
  if (status == 400 || status == 409 || status == 413 || status == 422) {
    return Rejected<T>(status);
  }
  return Misconfigured<T>();
}

/// Presigned upload responses. 401/403: the URL expired or its signature
/// failed (slow uploads outlive it); 400: storage reports a body cut off by a
/// dropped connection that way. Both are fixed by presigning again; only a
/// body too large (413) is final.
Outcome<T> _classifyUpload<T>(int status, {Duration? retryAfter}) {
  if (status == 400 || status == 401 || status == 403) {
    return RetryLater<T>('upload_$status');
  }
  if (status == 413) return Rejected<T>(status);
  return _classifyApi(status, retryAfter: retryAfter);
}

/// `Retry-After` in seconds or as an HTTP date; null if absent or invalid.
Duration? _retryAfter(HttpHeaders headers, DateTime now) {
  final value = headers.value('retry-after')?.trim();
  if (value == null || value.isEmpty) return null;
  final seconds = int.tryParse(value);
  if (seconds != null) return seconds < 0 ? null : Duration(seconds: seconds);
  try {
    final at = HttpDate.parse(value);
    final delay = at.difference(now);
    return delay.isNegative ? Duration.zero : delay;
  } on Object {
    return null;
  }
}

/// The response was larger than the SDK reads; treated as a retry.
final class _ResponseTooLarge implements Exception {
  const _ResponseTooLarge();
}

/// Ignores the host app's global `HttpOverrides` for the SDK's own client:
/// apps often ship overrides that accept any certificate, and reports must
/// never travel over unverified TLS. (Host proxy settings are therefore not
/// inherited either.)
final class _SdkHttpOverrides extends HttpOverrides {}

/// What happened to a health note: sent, refused for good, or try later.
@internal
enum NoteOutcome {
  /// Accepted.
  sent,

  /// Refused (4xx other than 429): never sent again.
  drop,

  /// No network, 429 or 5xx: kept for a later launch.
  retry,
}

/// [UploadTransport] over `dart:io`.
///
/// Every request carries `x-quoit-sdk`, so the SDK's own traffic can be
/// recognised (and excluded from network capture). Upload URLs must use the
/// endpoint's scheme, so a misbehaving server cannot send screenshots over
/// cleartext, and the endpoint's host or one of [uploadHosts] (threat T18,
/// ADR-0011).
@internal
final class HttpUploadTransport implements UploadTransport {
  /// Creates a transport for [endpoint] authenticating with [projectKey].
  HttpUploadTransport({
    required this.endpoint,
    required this.projectKey,
    required this.sdkVersion,
    this.uploadHosts = const {},
    HttpClient Function()? client,
    this.requestTimeout = const Duration(seconds: 60),
  }) : _newClient = client ?? _sdkClient;

  /// The SDK's own client: created with the platform's default overrides (not
  /// the host's), in the SDK zone, so network capture never wraps it (not
  /// even its connection failures, which happen before any header could mark
  /// the request).
  static HttpClient _sdkClient() => HttpOverrides.runWithHttpOverrides(
    () => runZoned(HttpClient.new, zoneValues: {sdkZoneKey: true}),
    _SdkHttpOverrides(),
  );

  /// Largest API response read (presign answers for 20 assets are ~10 KB).
  static const int maxApiResponseBytes = 64 * 1024;

  /// Largest upload response read (the body is not used).
  static const int maxUploadResponseBytes = 4 * 1024;

  /// Request bodies are written in chunks of this size; [requestTimeout]
  /// applies to each chunk, so slow links make progress instead of timing out
  /// on a large screenshot.
  static const int uploadChunkBytes = 64 * 1024;

  /// Ingest API base URL.
  final Uri endpoint;

  /// Public project key.
  final String projectKey;

  /// Sent as `x-quoit-sdk`.
  final String sdkVersion;

  /// Hosts presigned uploads may use besides the endpoint's (remote config).
  final Set<String> uploadHosts;

  /// Longest wait for any single step to make progress (connect, write a
  /// chunk, response headers, a response chunk).
  final Duration requestTimeout;

  final HttpClient Function() _newClient;
  HttpClient? _client;

  /// Header marking the SDK's own requests.
  static const sdkHeader = 'x-quoit-sdk';

  HttpClient get _http => _client ??= _newClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 15)
    ..userAgent = 'quoit-flutter/$sdkVersion'
    // Explicit: never accept a certificate the platform rejects.
    ..badCertificateCallback = (_, _, _) => false;

  Uri _api(String path) => endpoint.replace(
    path: '${endpoint.path.replaceAll(RegExp(r'/+$'), '')}$path',
  );

  Future<(int, Uint8List, Duration?, String?)> _send(
    String method,
    Uri url,
    Uint8List body, {
    required List<(String, String)> headers,
    required int maxResponseBytes,
  }) async {
    final request = await _http.openUrl(method, url).timeout(requestTimeout);
    // A redirect would resend the key and install id (a device credential,
    // ADR-0014) to whatever host it names, even over http.
    request.followRedirects = false;
    request.headers.set(sdkHeader, sdkVersion);
    for (final (name, value) in headers) {
      request.headers.set(name, value, preserveHeaderCase: true);
    }
    request.contentLength = body.length;
    for (var at = 0; at < body.length; at += uploadChunkBytes) {
      final end = at + uploadChunkBytes < body.length
          ? at + uploadChunkBytes
          : body.length;
      request.add(Uint8List.sublistView(body, at, end));
      await request.flush().timeout(requestTimeout);
    }
    final response = await request.close().timeout(requestTimeout);
    final retryAfter = _retryAfter(response.headers, DateTime.now());
    final etag = response.headers.value('etag');
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(requestTimeout)) {
      builder.add(chunk);
      // A server must not be able to exhaust the host app's memory.
      if (builder.length > maxResponseBytes) throw const _ResponseTooLarge();
    }
    return (response.statusCode, builder.takeBytes(), retryAfter, etag);
  }

  Future<Outcome<T>> _guard<T>(Future<Outcome<T>> Function() body) async {
    try {
      return await body();
    } on Object catch (error) {
      // Socket errors, timeouts, TLS and parse failures: retry later.
      return RetryLater<T>(error.runtimeType.toString());
    }
  }

  List<(String, String)> get _apiHeaders => [
    ('content-type', 'application/json'),
    ('x-quoit-key', projectKey),
  ];

  @override
  Future<Outcome<Map<String, UploadTarget>>> presign(
    String reportId,
    List<Map<String, Object?>> assets,
  ) => _guard(() async {
    final body = utf8.encode(
      jsonEncode({'report_id': reportId, 'assets': assets}),
    );
    final (status, response, retryAfter, _) = await _send(
      'POST',
      _api('/v1/reports:presign'),
      body,
      headers: _apiHeaders,
      maxResponseBytes: maxApiResponseBytes,
    );
    if (status != 200) return _classifyApi(status, retryAfter: retryAfter);
    final parsed = readPresignResponse(jsonDecode(utf8.decode(response)));
    if (parsed.reportId != reportId) {
      return const RetryLater('presign_mismatch');
    }
    final targets = <String, UploadTarget>{};
    for (final (assetId, url, headers) in parsed.uploads) {
      // A server configuration problem, not the report's: never discard.
      if (url.scheme != endpoint.scheme) return const Misconfigured();
      if (url.host != endpoint.host && !uploadHosts.contains(url.host)) {
        return const Misconfigured();
      }
      targets[assetId] = UploadTarget(url, headers);
    }
    return Ok(targets);
  });

  @override
  Future<Outcome<void>> put(UploadTarget target, Uint8List bytes) => _guard(
    () async {
      final (status, _, retryAfter, _) = await _send(
        'PUT',
        target.url,
        bytes,
        headers: target.headers,
        maxResponseBytes: maxUploadResponseBytes,
      );
      if (status >= 200 && status < 300) return const Ok(null);
      return _classifyUpload(status, retryAfter: retryAfter);
    },
  );

  @override
  Future<Outcome<void>> postManifest(String reportId, Uint8List manifest) =>
      _guard(() async {
        final (status, response, retryAfter, _) = await _send(
          'POST',
          _api('/v1/reports'),
          manifest,
          headers: _apiHeaders,
          maxResponseBytes: maxApiResponseBytes,
        );
        if (status != 202) {
          return _classifyApi(status, retryAfter: retryAfter);
        }
        // Only an acknowledgement for this very report may delete it.
        return readAcceptedReportId(jsonDecode(utf8.decode(response))) ==
                reportId
            ? const Ok(null)
            : const RetryLater('ack_mismatch');
      });

  /// Largest config file read (ADR-0011: 16 KB).
  static const int maxConfigBytes = 16 * 1024;

  /// Fetches the project's remote config, revalidating [etag] when given.
  Future<ConfigFetch> fetchConfig(String? etag) async {
    try {
      final (status, body, _, newEtag) = await _send(
        'GET',
        _api('/v1/config/$projectKey'),
        Uint8List(0),
        headers: [
          if (etag != null) ('if-none-match', etag),
          // With x-quoit-sdk: the server's per-version installs baseline
          // (ADR-0015). The platform name only, nothing about the device.
          ('x-quoit-platform', currentPlatform().toJson()),
        ],
        maxResponseBytes: maxConfigBytes,
      );
      if (status == 304) return const ConfigNotModified();
      if (status != 200) return const ConfigUnavailable();
      return ConfigBody(jsonDecode(utf8.decode(body)), newEtag);
    } on Object {
      return const ConfigUnavailable();
    }
  }

  /// Sends the note that the SDK turned itself off (ADR-0015), without the
  /// install id. Never throws.
  Future<NoteOutcome> sendHealthNote(Map<String, Object?> event) async {
    try {
      final (status, _, _, _) = await _send(
        'POST',
        _api('/v1/sdk-health'),
        utf8.encode(jsonEncode(event)),
        headers: _apiHeaders,
        maxResponseBytes: maxUploadResponseBytes,
      );
      if (status >= 200 && status < 300) return NoteOutcome.sent;
      // 429 and 5xx (including a cell that does not take notes yet): later.
      if (status == 429 || status >= 500) return NoteOutcome.retry;
      return NoteOutcome.drop;
    } on Object {
      return NoteOutcome.retry;
    }
  }

  /// Largest verification response read (a description of 5000 characters
  /// and a build link fit in a few KB).
  static const int maxVerificationBytes = 16 * 1024;

  /// Largest original screenshot read for the "Is this fixed?" question
  /// (screenshots the SDK uploads are well under it); a larger one is left
  /// out.
  static const int maxScreenshotBytes = 2 * 1024 * 1024;

  List<(String, String)> _installHeaders(String installId) => [
    ('x-quoit-key', projectKey),
    ('x-quoit-install', installId),
  ];

  /// The fix waiting for [installId]'s answer (ADR-0014), or null: none (204),
  /// or anything unexpected. Never throws; a malformed body is not an SDK
  /// failure, so it never trips the circuit breaker.
  Future<PendingFix?> fetchPendingFix(String installId) async {
    try {
      final (status, body, _, _) = await _send(
        'GET',
        _api('/v1/verification'),
        Uint8List(0),
        headers: _installHeaders(installId),
        maxResponseBytes: maxVerificationBytes,
      );
      if (status != 200) return null;
      return readPendingFix(jsonDecode(utf8.decode(body)));
    } on Object {
      return null;
    }
  }

  /// The original screenshot of the report [attemptId] fixes, or null.
  Future<Uint8List?> fetchFixScreenshot(
    String installId,
    String attemptId,
  ) async {
    try {
      final (status, body, _, _) = await _send(
        'GET',
        _api('/v1/verification/$attemptId/screenshot'),
        Uint8List(0),
        headers: _installHeaders(installId),
        maxResponseBytes: maxScreenshotBytes,
      );
      return status == 200 && body.isNotEmpty ? body : null;
    } on Object {
      return null;
    }
  }

  /// The answer statuses meaning "never": the answer is dropped.
  static const _neverAccepted = {400, 404, 413, 415, 422};

  /// Sends the reporter's answer. Its own policy, not the ingest one: 202 is
  /// done; only what the server says it will never take is dropped (404:
  /// not this install's attempt; 400, 413, 415, 422: a malformed answer).
  /// Everything else keeps it for a later try: a redirect, a 200 login page
  /// or a 407 from a proxy or captive network, 401/403 (a key problem the
  /// team can fix), 408, 429, 5xx and network errors.
  Future<AnswerDelivery> postAnswer(
    String installId,
    String attemptId,
    Map<String, Object?> answer,
  ) async {
    try {
      final (status, _, _, _) = await _send(
        'POST',
        _api('/v1/verification/$attemptId'),
        utf8.encode(jsonEncode(answer)),
        headers: [
          ('content-type', 'application/json'),
          ..._installHeaders(installId),
        ],
        maxResponseBytes: maxVerificationBytes,
      );
      if (status == 202) return AnswerDelivery.sent;
      return _neverAccepted.contains(status)
          ? AnswerDelivery.dropped
          : AnswerDelivery.retry;
    } on Object {
      return AnswerDelivery.retry;
    }
  }

  @override
  void close() {
    _client?.close(force: true);
    _client = null;
  }
}

/// What became of an answer sent to the server.
@internal
enum AnswerDelivery {
  /// Accepted (202).
  sent,

  /// Never acceptable (e.g. not this install's attempt): forget it.
  dropped,

  /// Try again later.
  retry,
}

/// A candidate fix waiting for the reporter's answer: the fields of
/// `VerificationPendingV1` the SDK uses.
@internal
@immutable
final class PendingFix {
  /// Creates a pending fix.
  const PendingFix({
    required this.attemptId,
    required this.reportId,
    required this.delivery,
    required this.description,
    required this.hasScreenshot,
    this.buildUrl,
    this.track,
    this.reportedBuildNumber,
    this.patchNumber,
  });

  /// The fix attempt this answer is about.
  final String attemptId;

  /// The report it fixes.
  final String reportId;

  /// How the fix is delivered: `build_link` or `shorebird` today; other
  /// values may come from newer servers and are skipped.
  final String delivery;

  /// What the reporter wrote.
  final String description;

  /// Whether the original screenshot can be fetched.
  final bool hasScreenshot;

  /// Where to get the new build (`build_link`).
  final Uri? buildUrl;

  /// Shorebird track (`shorebird`).
  final String? track;

  /// The build number the report came from, if known.
  final String? reportedBuildNumber;

  /// The Shorebird patch with the fix (`shorebird`).
  final int? patchNumber;
}

// Minimal readers for the two responses the SDK reads. Not the generated
// parsers: those would add ~10 KB to host apps. They read only what the SDK
// uses and throw FormatException otherwise (a retry). Tests cross-check them
// against the generated parsers on the shared contract fixtures.

T _field<T>(Object? map, String key) {
  if (map is Map<String, Object?>) {
    final v = map[key];
    if (v is T) return v;
  }
  throw FormatException('bad $key');
}

/// Reads a `PresignResponseV1`: report id and (asset id, URL, headers).
@internal
({String reportId, List<(String, Uri, List<(String, String)>)> uploads})
readPresignResponse(Object? json) => (
  reportId: _field<String>(json, 'report_id'),
  uploads: [
    for (final u in _field<List<Object?>>(json, 'uploads'))
      if (_field<String>(u, 'method') == 'PUT')
        (
          _field<String>(u, 'asset_id'),
          Uri.parse(_field<String>(u, 'url')),
          [
            for (final h in _field<List<Object?>>(u, 'required_headers'))
              (_field<String>(h, 'key'), _field<String>(h, 'value')),
          ],
        )
      else
        throw const FormatException('upload method must be PUT'),
  ],
);

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// Reads a `VerificationPendingV1`. Unknown fields are ignored; a missing or
/// mistyped field throws [FormatException].
@internal
PendingFix readPendingFix(Object? json) {
  String? optional(String key) {
    if (json is Map<String, Object?> && json[key] != null) {
      return _field<String>(json, key);
    }
    return null;
  }

  final url = optional('build_url');
  // Used in request paths and on disk: ids only.
  String id(String key) {
    final value = _field<String>(json, key);
    if (!_uuid.hasMatch(value)) throw FormatException('bad $key');
    return value;
  }

  return PendingFix(
    attemptId: id('attempt_id'),
    reportId: id('report_id'),
    delivery: _field<String>(json, 'delivery'),
    description: _field<String>(json, 'description'),
    hasScreenshot: _field<bool>(json, 'has_screenshot'),
    buildUrl: url == null ? null : Uri.parse(url),
    track: optional('track'),
    reportedBuildNumber: optional('reported_build_number'),
    patchNumber: json is Map<String, Object?> && json['patch_number'] != null
        ? _field<int>(json, 'patch_number')
        : null,
  );
}

/// Reads a `ReportAcceptedV1` and returns its report id.
@internal
String readAcceptedReportId(Object? json) {
  if (_field<String>(json, 'status') != 'accepted') {
    throw const FormatException('status must be accepted');
  }
  return _field<String>(json, 'report_id');
}
