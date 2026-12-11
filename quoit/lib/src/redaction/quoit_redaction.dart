import 'package:flutter/foundation.dart';

/// Extra redaction rules, applied on the device in addition to the built-in
/// ones (credential, cookie and key headers; secret-looking JSON keys and URL
/// query parameters; emails, card numbers, bearer tokens and JWTs in text).
///
/// ```dart
/// QuoitOptions(
///   redaction: QuoitRedaction(
///     headers: {'X-Tenant-Secret'},
///     keys: {'iban', 'dateOfBirth'},
///   ),
/// )
/// ```
@immutable
final class QuoitRedaction {
  /// Creates redaction rules. Names are matched case-insensitively.
  const QuoitRedaction({this.headers = const {}, this.keys = const {}});

  /// Extra HTTP header names whose values are replaced with `[redacted]`.
  final Set<String> headers;

  /// Extra data keys whose values are replaced with `[redacted]`: JSON object
  /// keys at any depth in captured bodies, and URL query parameter names.
  final Set<String> keys;

  /// Whether any custom rule is set.
  bool get isEmpty => headers.isEmpty && keys.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is QuoitRedaction &&
      setEquals(other.headers, headers) &&
      setEquals(other.keys, keys);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(headers),
    Object.hashAllUnordered(keys),
  );
}

/// The app's own rules plus the project's remote ones (ADR-0016): a union,
/// so remote rules can only add redaction.
@internal
QuoitRedaction mergeRedaction(
  QuoitRedaction local,
  QuoitRedaction? remote,
) => remote == null || remote.isEmpty
    ? local
    : QuoitRedaction(
        headers: {...local.headers, ...remote.headers},
        keys: {...local.keys, ...remote.keys},
      );
