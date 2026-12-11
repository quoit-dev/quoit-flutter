import 'dart:math';

import 'package:meta/meta.dart';

/// UUID generation (RFC 9562) without dependencies.
@internal
final class Uuids {
  /// Creates a generator. [random] must be cryptographically secure in
  /// production; tests may pass a seeded one.
  Uuids({Random? random, DateTime Function()? now})
    : _random = random ?? Random.secure(),
      _now = now ?? DateTime.now;

  final Random _random;
  final DateTime Function() _now;

  /// Time-ordered v7: 48-bit Unix milliseconds, then random bits.
  String v7() {
    final ms = _now().millisecondsSinceEpoch;
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    for (var i = 0; i < 6; i++) {
      b[i] = (ms >> (8 * (5 - i))) & 0xFF;
    }
    b[6] = 0x70 | (b[6] & 0x0F);
    b[8] = 0x80 | (b[8] & 0x3F);
    return _format(b);
  }

  /// Random v4.
  String v4() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = 0x40 | (b[6] & 0x0F);
    b[8] = 0x80 | (b[8] & 0x3F);
    return _format(b);
  }

  static String _format(List<int> b) {
    final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }
}
