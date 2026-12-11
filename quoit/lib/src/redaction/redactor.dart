import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Replacement for redacted values.
@internal
const redacted = '[redacted]';

/// Version of the built-in rules, reported in the manifest.
@internal
const builtInRulesVersion = 'builtin-4';

final _secretHeader = RegExp(
  r'auth|cookie|token|secret|passw|api[-_]?key|key$|session|signature|'
  r'credential|csrf|xsrf|refresh|^x-access|^x-(quoit|bugloop)-install$',
  caseSensitive: false,
);

/// JSON keys and query parameters that look secret.
final _secretKey = RegExp(
  r'passw|^pwd$|^pass$|passcode|passphrase|secret|token|api[-_]?key|apikey|'
  r'^key$|private[-_]?key|access[-_]?key|signature|^sig$|^code$|^otp|otp$|'
  r'[-_]otp[-_]|one[-_]?time|^pin$|[-_]pin$|^pin[-_]|pincode|cvv|cvc|'
  r'card[-_]?number|^pan$|^ssn$|social[-_]?security|^auth$|^auth[-_]|'
  '^authorization|credential|session|cookie|^x-amz-',
  caseSensitive: false,
);

// The lookbehind makes matching linear: without it, a long run of letters
// with no "@" is rescanned from every position (quadratic: one 32 KB body
// took ~11 s). Tested in redactor_test.dart.
final _email = RegExp(
  r'(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);
final _bearer = RegExp(
  r'\b(Bearer|Basic|Token|Digest)\s+[A-Za-z0-9._~+/=-]{8,}',
  caseSensitive: false,
);
// Header and payload are enough: unsigned (alg none) tokens and tokens cut
// before the signature still carry user claims.
final _jwt = RegExp(
  r'\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}(?:\.[A-Za-z0-9_-]*)?',
);

/// A URL inside free text (exception messages print request and image URLs).
/// Trailing punctuation (`.`, `)`, ...) belongs to the sentence, not the URL:
/// left on, it would hide a token segment from the path rule.
final _embeddedUrl = RegExp(
  r'''\b[a-zA-Z][a-zA-Z0-9+.-]{1,15}://[^\s"'<>]*[^\s"'<>.,;:!?)\]}]''',
);

/// A path without scheme or host in free text (`GET /reset/<token>`): not
/// preceded by a word character, `/` or `:` (so not part of a URL).
final _barePath = RegExp(r'''(?<![\w/:])/[^\s"'<>?#]*[^\s"'<>?#.,;:!)\]}]''');

/// `key=value` or `key: value` in free text (log lines, error messages,
/// GraphQL arguments, ';'-separated parameters). Linear: the key is bounded
/// and anchored by a lookbehind, and the value alternatives are disjoint.
final _keyValue = RegExp(
  r'''(?<![\w.-])([A-Za-z_][\w.-]{0,63})(\s*[=:]\s*)("[^"\n]*"?|'[^'\n]*'?|[^\s,;&"'{}\[\]()<>]+)''',
);

/// A cookie header line in free text (`cookie: a=1; b=2`, `Set-Cookie:
/// SID=x; Path=/`), as print-based HTTP loggers write it: everything after
/// the name goes, since every `name=value` pair in it is a session value.
final _cookieLine = RegExp(
  r'(?<![\w.-])((?:set-)?cookie2?)(\s*[=:]\s*)[^\n]*',
  caseSensitive: false,
);

final _cookieWord = RegExp('cookie', caseSensitive: false);

/// An XML element with text content, e.g. `<password>x</password>`. Bounded
/// at every step, so linear.
final _xmlElement = RegExp(
  r'<([A-Za-z_][\w.-]{0,63})((?:\s[^<>]{0,256})?)>([^<]{0,4096})</\1>',
);

/// A `"key": value` pair in JSON text that may be cut off (bodies are capped
/// at 32 KB). Linear: the alternatives inside a string are disjoint, keys are
/// bounded, and an unterminated string value may run to the end.
final _jsonPair = RegExp(
  r'"((?:[^"\\\n]|\\.){1,200})"\s*:\s*("(?:[^"\\]|\\.)*(?:"|$)|[{\[]|[^\s,\]}{\[]+)',
);

final _cardCandidate = RegExp(r'\b(?:\d[ -]?){12,18}\d\b');

/// Applies the built-in and custom rules. Cheap to create; not thread-shared.
///
/// Records what it did ([headersRedacted], [scrubbers]) for the manifest's
/// redaction block, never the data itself.
@internal
final class Redactor {
  /// Creates a redactor with [custom] rules on top of the built-in ones.
  Redactor([this.custom = const QuoitRedaction()])
    : _customHeaders = {for (final h in custom.headers) h.toLowerCase()},
      _customKeys = {for (final k in custom.keys) k.toLowerCase()};

  /// Custom rules.
  final QuoitRedaction custom;
  final Set<String> _customHeaders;
  final Set<String> _customKeys;

  /// Header values replaced so far.
  int headersRedacted = 0;

  /// Scrubbers that changed something so far.
  final Set<c.LogScrubber> scrubbers = {};

  /// Rules version for the manifest.
  String get rulesVersion =>
      custom.isEmpty ? builtInRulesVersion : '$builtInRulesVersion+custom';

  /// Whether the header [name] must be redacted.
  bool isSecretHeader(String name) {
    final lower = name.toLowerCase();
    return _customHeaders.contains(lower) || _secretHeader.hasMatch(lower);
  }

  bool _isSecretKey(String key, {required void Function() onCustom}) {
    if (_customKeys.contains(key.toLowerCase())) {
      onCustom();
      return true;
    }
    return _secretKey.hasMatch(key);
  }

  /// Header value, redacted if the header is secret. Other values get the
  /// text rules, which also redact URLs in them (`Location`, `Referer`,
  /// `Link` can carry OAuth codes and reset tokens).
  String header(String name, String value) {
    if (!isSecretHeader(name)) return text(value);
    headersRedacted++;
    if (_customHeaders.contains(name.toLowerCase())) {
      scrubbers.add(c.LogScrubber.custom);
    }
    return redacted;
  }

  /// Free text (log lines, error messages, stack traces, header values):
  /// embedded URLs are redacted like [url], `key=value` / `key: value` pairs
  /// and JSON pairs with secret-looking keys lose their values, then emails,
  /// card numbers, authorization tokens and JWTs are replaced.
  String text(String input) {
    var s = input;
    if (s.contains('://')) {
      s = s.replaceAllMapped(_embeddedUrl, (m) => _url(m[0]!));
    }
    if (s.contains('/')) {
      s = s.replaceAllMapped(
        _barePath,
        (m) => _pathTokens(m[0]!, authority: false),
      );
    }
    if (s.contains('"')) s = _jsonPairs(s);
    // Tokens first: in "Authorization: Bearer x" the key=value pass would
    // otherwise take "Bearer" as the whole value and leave the token.
    s = _scrub(s);
    if (s.contains(_cookieWord)) {
      s = s.replaceAllMapped(_cookieLine, (m) => '${m[1]}${m[2]}$redacted');
    }
    if (s.contains('=') || s.contains(':')) {
      s = s.replaceAllMapped(_keyValue, (m) {
        final secret = _isSecretKey(
          m[1]!,
          onCustom: () => scrubbers.add(c.LogScrubber.custom),
        );
        return secret ? '${m[1]}${m[2]}$redacted' : m[0]!;
      });
    }
    return s;
  }

  /// The pattern scrubbers alone: emails, card numbers, tokens, JWTs.
  String _scrub(String input) {
    var s = input;
    s = _replace(
      s,
      _bearer,
      c.LogScrubber.bearerToken,
      (m) => '${m[1]} $redacted',
    );
    s = _replace(s, _jwt, c.LogScrubber.bearerToken, (_) => redacted);
    if (s.contains('@')) {
      s = _replace(s, _email, c.LogScrubber.email, (_) => redacted);
    }
    return s.replaceAllMapped(_cardCandidate, (m) {
      final digits = m[0]!.replaceAll(RegExp('[ -]'), '');
      if (digits.length < 13 || digits.length > 19 || !_luhn(digits)) {
        return m[0]!;
      }
      scrubbers.add(c.LogScrubber.cardNumber);
      return redacted;
    });
  }

  String _replace(
    String s,
    RegExp re,
    c.LogScrubber scrubber,
    String Function(Match m) replace,
  ) {
    var changed = false;
    final out = s.replaceAllMapped(re, (m) {
      changed = true;
      return replace(m);
    });
    if (changed) scrubbers.add(scrubber);
    return out;
  }

  /// A captured body: JSON is redacted by key at any depth and its strings
  /// scrubbed; anything else is scrubbed as text.
  String body(String input, {String? contentType}) {
    final looksJson =
        (contentType?.contains('json') ?? false) ||
        input.trimLeft().startsWith('{') ||
        input.trimLeft().startsWith('[');
    if (looksJson) {
      try {
        return jsonEncode(_json(jsonDecode(input)));
      } on FormatException {
        // Truncated (capped at 32 KB) or invalid JSON: redact values by key
        // without parsing, then apply the text rules.
        return text(_jsonPairs(input));
      }
    }
    if (contentType?.contains('x-www-form-urlencoded') ?? false) {
      return _query(input);
    }
    if ((contentType?.contains('xml') ?? false) ||
        input.trimLeft().startsWith('<')) {
      return text(_xml(input));
    }
    return text(input);
  }

  String _xml(String input) => input.replaceAllMapped(_xmlElement, (m) {
    final secret = _isSecretKey(
      m[1]!,
      onCustom: () => scrubbers.add(c.LogScrubber.custom),
    );
    return secret ? '<${m[1]}${m[2]}>$redacted</${m[1]}>' : m[0]!;
  });

  /// Redacts values of secret keys in JSON text that may not parse (cut at
  /// the 32 KB cap, or JSON inside a log line). A secret key whose value is an
  /// object or array cuts the rest of the text: its end cannot be found
  /// reliably, and keeping it would leak the nested values.
  String _jsonPairs(String input) {
    final out = StringBuffer();
    var at = 0;
    for (final m in _jsonPair.allMatches(input)) {
      final secret = _isSecretKey(
        _unescape(m[1]!),
        onCustom: () => scrubbers.add(c.LogScrubber.custom),
      );
      if (!secret) continue;
      out
        ..write(input.substring(at, m.start))
        ..write('"${m[1]}": "$redacted"');
      at = m.end;
      final value = m[2]!;
      if (value == '{' || value == '[') return '$out';
    }
    return '$out${input.substring(at)}';
  }

  /// A JSON key as written may use escapes (`\u0070assword`); match the
  /// decoded name.
  static String _unescape(String key) {
    if (!key.contains(r'\')) return key;
    try {
      final decoded = jsonDecode('"$key"');
      return decoded is String ? decoded : key;
    } on FormatException {
      return key;
    }
  }

  Object? _json(Object? node) {
    if (node is Map) {
      return {
        for (final MapEntry(:key, :value) in node.entries)
          key:
              _isSecretKey(
                '$key',
                onCustom: () => scrubbers.add(c.LogScrubber.custom),
              )
              ? redacted
              : _json(value),
      };
    }
    if (node is List) return [for (final v in node) _json(v)];
    if (node is String) return text(node);
    return node;
  }

  /// [url] with secret-looking query and fragment values redacted (OAuth
  /// implicit flows put tokens in the fragment), and path segments that look
  /// like tokens (password-reset and signed links put them there).
  String url(String url) => _url(url);

  /// Path segments that look like tokens (password-reset links, signed
  /// download links, session ids in matrix parameters). Each segment is
  /// percent-decoded and split on `.`, `;`, `,`, `=`, `:` and similar, so a
  /// token keeps its shape behind an extension (`<token>.pdf`), a signature
  /// (`<id>.<hmac>`) or `;jsessionid=`. A part is token-like when it is:
  /// - 32+ hex characters;
  /// - 32+ base64/base64url characters mixing upper case, lower case and
  ///   digits, or lower case and at least four digits without hyphens;
  /// - 22–31 characters with at least two each of upper case, lower case and
  ///   digits (128-bit base62 and base64url tokens).
  /// UUIDs, numeric ids, hyphenated slugs and ordinary identifiers stay
  /// readable for debugging.
  static final _hexToken = RegExp(r'^[0-9a-fA-F]{32,}$');
  static final _base64Like = RegExp(r'^[A-Za-z0-9_+/\-]+={0,2}$');
  static final _partSeparator = RegExp(r"[.;,=:~!$&'()*@\s]");
  static final _upper = RegExp('[A-Z]');
  static final _lower = RegExp('[a-z]');
  static final _digit = RegExp('[0-9]');
  static final _scheme = RegExp('^[a-zA-Z][a-zA-Z0-9+.-]*://');

  static bool _tokenPart(String part) {
    if (part.length < 22) return false;
    if (_hexToken.hasMatch(part)) return true;
    if (!_base64Like.hasMatch(part)) return false;
    final upper = _upper.allMatches(part).length;
    final lower = _lower.allMatches(part).length;
    final digits = _digit.allMatches(part).length;
    if (part.length >= 32) {
      return (upper > 0 && lower > 0 && digits > 0) ||
          (upper == 0 && digits >= 4 && lower >= 4 && !part.contains('-'));
    }
    return upper >= 2 && lower >= 2 && digits >= 2;
  }

  static bool _tokenSegment(String segment) {
    var decoded = segment;
    try {
      decoded = Uri.decodeComponent(segment);
    } on Object {
      // Malformed percent-encoding: test the segment as it is.
    }
    return decoded.split(_partSeparator).any(_tokenPart);
  }

  /// [path] with token-like segments replaced. With [authority], a leading
  /// `scheme://host` is kept as it is; without (fragments, routes, paths in
  /// log text) every segment is tested.
  String _pathTokens(String path, {bool authority = true}) {
    var start = 0;
    final scheme = authority ? _scheme.firstMatch(path) : null;
    if (scheme != null) {
      final slash = path.indexOf('/', scheme.end);
      if (slash == -1) return path;
      start = slash;
    }
    var changed = false;
    final segments = path.substring(start).split('/').map((segment) {
      if (!_tokenSegment(segment)) return segment;
      changed = true;
      return redacted;
    }).toList();
    if (!changed) return path;
    // A token in a link is a credential: whoever holds the link can use it.
    scrubbers.add(c.LogScrubber.bearerToken);
    return '${path.substring(0, start)}${segments.join('/')}';
  }

  String _url(String url) {
    final hash = url.indexOf('#');
    final beforeFragment = hash == -1 ? url : url.substring(0, hash);
    final fragment = hash == -1 ? null : url.substring(hash + 1);
    final q = beforeFragment.indexOf('?');
    final path = q == -1 ? beforeFragment : beforeFragment.substring(0, q);
    final buffer = StringBuffer(_pathTokens(_scrub(path)));
    if (q != -1) buffer.write('?${_query(beforeFragment.substring(q + 1))}');
    if (fragment != null) buffer.write('#${_fragment(fragment)}');
    return buffer.toString();
  }

  /// OAuth implicit flows put `key=value` pairs in the fragment; Flutter
  /// web's default (hash) URL strategy puts the route there, query included.
  String _fragment(String fragment) {
    final q = fragment.indexOf('?');
    if (q != -1) {
      final route = _pathTokens(
        _scrub(fragment.substring(0, q)),
        authority: false,
      );
      return '$route?${_query(fragment.substring(q + 1))}';
    }
    if (fragment.contains('=')) return _query(fragment);
    return _pathTokens(_scrub(fragment), authority: false);
  }

  String _query(String query) => query
      .split(RegExp('[&;]'))
      .map((pair) {
        final eq = pair.indexOf('=');
        if (eq == -1) return _scrub(pair);
        final key = pair.substring(0, eq);
        String decoded;
        try {
          decoded = Uri.decodeQueryComponent(key);
        } on Object {
          decoded = key;
        }
        final secret = _isSecretKey(
          decoded,
          onCustom: () => scrubbers.add(c.LogScrubber.custom),
        );
        return secret
            ? '$key=$redacted'
            : '$key=${_scrub(pair.substring(eq + 1))}';
      })
      .join('&');
}

bool _luhn(String digits) {
  var sum = 0;
  var alternate = false;
  for (var i = digits.length - 1; i >= 0; i--) {
    var n = digits.codeUnitAt(i) - 48;
    if (alternate) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
    alternate = !alternate;
  }
  return sum % 10 == 0;
}
