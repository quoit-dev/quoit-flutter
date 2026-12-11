import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/upload/sha256.dart';
import 'package:quoit/src/upload/uuid.dart';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('sha256Hex (FIPS 180-4 vectors)', () {
    test('empty', () {
      expect(
        sha256Hex(Uint8List(0)),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('"abc"', () {
      expect(
        sha256Hex(_b('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('448-bit two-block message', () {
      expect(
        sha256Hex(
          _b('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('896-bit message', () {
      expect(
        sha256Hex(
          _b(
            'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn'
            'hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu',
          ),
        ),
        'cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1',
      );
    });

    test('one million "a"', () {
      expect(
        sha256Hex(Uint8List(1000000)..fillRange(0, 1000000, 0x61)),
        'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
      );
    });

    // Padding boundaries: lengths around one 64-byte block.
    const boundaries = {
      55: '9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318',
      56: 'b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a',
      63: '7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34',
      64: 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
      65: '635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0',
    };
    for (final MapEntry(key: n, value: hex) in boundaries.entries) {
      test('$n bytes of "a"', () {
        expect(sha256Hex(Uint8List(n)..fillRange(0, n, 0x61)), hex);
      });
    }
  });

  group('Uuids', () {
    final v7 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final v4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    test('v7 has the right version, variant and timestamp', () {
      final at = DateTime.utc(2026, 10, 7, 12);
      final id = Uuids(random: Random(1), now: () => at).v7();
      expect(id, matches(v7));
      final ms = int.parse(id.replaceAll('-', '').substring(0, 12), radix: 16);
      expect(ms, at.millisecondsSinceEpoch);
    });

    test('v4 has the right version and variant; ids are unique', () {
      final u = Uuids();
      final ids = {for (var i = 0; i < 1000; i++) u.v4()};
      expect(ids, hasLength(1000));
      expect(ids.every(v4.hasMatch), isTrue);
    });
  });
}
