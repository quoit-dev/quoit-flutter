import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/version.dart';
import 'package:quoit_contracts/quoit_contracts.dart' show ContractLimits;

/// The project's remote SDK config (ADR-0011): kill switch, upper bounds for
/// triggers and capture, and the hosts presigned uploads may use.
@internal
@immutable
final class RemoteConfig {
  /// Creates a config.
  const RemoteConfig({
    required this.enabled,
    required this.ttl,
    this.shake = true,
    this.button = true,
    this.logs = true,
    this.network = true,
    this.screenshot = true,
    this.uploadHosts = const {},
    this.verification = false,
    this.diagnostics = true,
    this.blocked = false,
    this.paused = false,
    this.redaction = const QuoitRedaction(),
  });

  /// Reads an `SdkConfigV1` body. Unknown fields are ignored; anything else
  /// wrong throws [FormatException] (the caller keeps its last good config).
  /// A minimal reader, not the generated parser, for size (like the upload
  /// responses); tests cross-check it on the shared contract fixtures.
  factory RemoteConfig.parse(Object? json, {String running = sdkVersion}) {
    final m = _map(json, 'config');
    if (m['schema_version'] != '1') throw const FormatException('version');
    final ttl = m['config_ttl_s'];
    if (ttl is! int || ttl < 300 || ttl > 604800) {
      throw const FormatException('bad config_ttl_s');
    }
    final min = m['min_sdk_version'];
    if (min != null && (min is! String || !_version.hasMatch(min))) {
      throw const FormatException('bad min_sdk_version');
    }
    final hosts = m['upload_hosts'];
    if (hosts is! List<Object?> || hosts.length > 10) {
      throw const FormatException('bad upload_hosts');
    }
    final triggers = _map(m['triggers'], 'triggers');
    final capture = _map(m['capture'], 'capture');
    final blocked = isBlocked(m['disabled_sdk_versions'], running);
    final on = _bool(m, 'enabled');
    final tooOld = min is String && olderThan(running, min);
    return RemoteConfig(
      // A release older than the minimum, or one switched off for everyone
      // (ADR-0015), behaves as if switched off.
      enabled: on && !tooOld && !blocked,
      blocked: blocked,
      // The team switched this app off: its config keeps the shake trigger,
      // an unknown key's does not (ADR-0011 amendment, 2026-12-12).
      paused: !on && !tooOld && !blocked && _bool(triggers, 'shake'),
      ttl: Duration(seconds: ttl),
      shake: _bool(triggers, 'shake'),
      button: _bool(triggers, 'button'),
      logs: _bool(capture, 'logs'),
      network: _bool(capture, 'network'),
      screenshot: _bool(capture, 'screenshot'),
      uploadHosts: {
        for (final h in hosts)
          if (h is String && h.length <= 253 && _host.hasMatch(h))
            h
          else
            throw const FormatException('bad upload host'),
      },
      // Added after v1 shipped: optional, and anything but true means off, so
      // configs published before it keep working (ADR-0002).
      verification: _optionalBool(m, 'verification'),
      // Added after v1 shipped (ADR-0015): missing or true means on, anything
      // else off. Never a reason to refuse the config (and its kill switch).
      diagnostics: m['sdk_diagnostics'] == null || m['sdk_diagnostics'] == true,
      redaction: readRedaction(m['redaction']),
    );
  }

  /// The project's extra redaction names (ADR-0016). Read leniently: a bad
  /// entry is skipped on its own, never the config (and its kill switch).
  @visibleForTesting
  static QuoitRedaction readRedaction(Object? value) {
    if (value is! Map<String, Object?>) return const QuoitRedaction();
    Set<String> names(Object? list) => {
      if (list is List<Object?>)
        for (final n in list.take(ContractLimits.maxRedactionNames))
          if (n is String && _redactionName.hasMatch(n)) n,
    };
    return QuoitRedaction(
      headers: names(value['headers']),
      keys: names(value['keys']),
    );
  }

  /// Whether [running] is in the platform-wide list of SDK versions switched
  /// off (ADR-0015). Anything unreadable is skipped on its own: one bad entry
  /// must never cost the rest of the config (and its kill switch).
  @visibleForTesting
  static bool isBlocked(Object? versions, String running) =>
      versions is List<Object?> &&
      versions
          .take(ContractLimits.maxDisabledSdkVersions)
          .any((v) => v is String && _release.hasMatch(v) && v == running);

  /// Everything allowed (tests and local tools).
  static const allowAll = RemoteConfig(
    enabled: true,
    ttl: Duration(days: 1),
    verification: true,
  );

  /// False: no triggers, no capture, no uploads. Queued reports are kept.
  final bool enabled;

  /// How long this copy may be used before fetching again.
  final Duration ttl;

  /// Upper bounds; the host app's options can only narrow them.
  final bool shake;

  /// See [shake].
  final bool button;

  /// See [shake].
  final bool logs;

  /// See [shake].
  final bool network;

  /// See [shake].
  final bool screenshot;

  /// Hosts presigned upload URLs may point at, besides the endpoint's own.
  final Set<String> uploadHosts;

  /// Whether the SDK may ask the server for a fix waiting on one of this
  /// install's reports (ADR-0014). An upper bound, like [shake].
  final bool verification;

  /// Whether the SDK reports its own failures (ADR-0015): the project's
  /// opt-out.
  final bool diagnostics;

  /// Whether this SDK version is switched off for every project (ADR-0015);
  /// [enabled] is then false.
  final bool blocked;

  /// Whether the app's own team switched it off in the dashboard (not a kill
  /// switch, an unknown key or a too-old release): a shake then only says
  /// reporting is paused.
  final bool paused;

  /// Extra names the project redacts on the device (ADR-0016), added to the
  /// app's own and the built-in rules; they can never remove any.
  final QuoitRedaction redaction;

  static final _redactionName = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');

  static final _host = RegExp(
    r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$',
  );
  static final _version = RegExp(r'^([0-9]{1,5})\.([0-9]{1,5})\.([0-9]{1,5})$');
  static final _release = RegExp(
    r'^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}(-[0-9A-Za-z.-]{1,20})?$',
  );

  static Map<String, Object?> _map(Object? v, String what) =>
      v is Map<String, Object?> ? v : throw FormatException('bad $what');

  /// Missing means false; present, it must be a bool.
  static bool _optionalBool(Map<String, Object?> m, String key) =>
      m[key] != null && _bool(m, key);

  static bool _bool(Map<String, Object?> m, String key) =>
      m[key] is bool ? m[key]! as bool : throw FormatException('bad $key');

  /// Whether [running] is older than [minimum] (both `x.y.z`).
  @visibleForTesting
  static bool olderThan(String running, String minimum) {
    final a = _version.firstMatch(running);
    final b = _version.firstMatch(minimum);
    if (a == null || b == null) return false;
    for (var i = 1; i <= 3; i++) {
      final d = int.parse(a[i]!) - int.parse(b[i]!);
      if (d != 0) return d < 0;
    }
    return false;
  }
}

/// Result of asking the server for the config.
@internal
sealed class ConfigFetch {
  const ConfigFetch();
}

/// A new body, with its ETag.
@internal
final class ConfigBody extends ConfigFetch {
  /// Creates a result.
  const ConfigBody(this.json, this.etag);

  /// Decoded JSON.
  final Object? json;

  /// The response's ETag, if any.
  final String? etag;
}

/// 304: the cached copy is current.
@internal
final class ConfigNotModified extends ConfigFetch {
  /// Creates a result.
  const ConfigNotModified();
}

/// Network error or unexpected status: keep what we have.
@internal
final class ConfigUnavailable extends ConfigFetch {
  /// Creates a result.
  const ConfigUnavailable();
}

/// Loads, caches and refreshes the remote config. The cache file lives in
/// the SDK's private directory, so a kill survives restarts and works offline.
@internal
final class ConfigController {
  /// Creates a controller storing its copy in [dir].
  ConfigController({
    required Directory dir,
    required this.fetch,
    DateTime Function()? clock,
  }) : _file = File('${dir.path}/config.json'),
       _now = clock ?? DateTime.now;

  final File _file;
  final DateTime Function() _now;

  /// Asks the server, passing the cached copy's ETag (null on a first fetch).
  final Future<ConfigFetch> Function(String? etag) fetch;

  /// The config in force, or null before the first one (the SDK is inert).
  RemoteConfig? current;
  Object? _json;
  String? _etag;
  DateTime? _fetchedAt;

  /// Whether a fetch is due. A fetch time in the future (clock moved back)
  /// counts as due, so a wrong clock cannot pin an old config.
  bool get stale {
    final at = _fetchedAt;
    final config = current;
    if (at == null || config == null) return true;
    final age = _now().difference(at);
    return age.isNegative || age >= config.ttl;
  }

  /// Reads the cached copy, if any and still readable.
  Future<RemoteConfig?> loadCached() async {
    try {
      final saved = jsonDecode(await _file.readAsString());
      if (saved is! Map<String, Object?>) return null;
      final at = saved['fetched_at'];
      final etag = saved['etag'];
      current = RemoteConfig.parse(saved['body']);
      _json = saved['body'];
      _etag = etag is String ? etag : null;
      _fetchedAt = at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null;
    } on Object {
      // Missing or corrupt: as if never fetched.
    }
    return current;
  }

  /// Fetches if [stale]. Returns true when [current] changed.
  Future<bool> refresh() async {
    if (!stale) return false;
    final result = await fetch(current == null ? null : _etag);
    switch (result) {
      case ConfigBody(:final json, :final etag):
        final RemoteConfig parsed;
        try {
          parsed = RemoteConfig.parse(json);
        } on FormatException {
          return false; // keep the last good config
        }
        current = parsed;
        _json = json;
        _etag = etag;
        _fetchedAt = _now();
        await _save();
        return true;
      case ConfigNotModified():
        _fetchedAt = _now();
        await _save();
        return false;
      case ConfigUnavailable():
        return false;
    }
  }

  Future<void> _save() async {
    try {
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'etag': _etag,
          'fetched_at': _fetchedAt?.millisecondsSinceEpoch,
          'body': _json,
        }),
        flush: true,
      );
      await tmp.rename(_file.path);
    } on Object {
      // Not persisted: the next start fetches again.
    }
  }
}
