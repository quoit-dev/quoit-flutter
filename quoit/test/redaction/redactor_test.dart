import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Valid test card numbers (pass Luhn), in different groupings.
const _cards = [
  '4111111111111111',
  '4111 1111 1111 1111',
  '5500-0000-0000-0004',
  '340000000000009',
  '6011000990139424',
];

/// A structurally valid, fake JWT, assembled at runtime so no token-shaped
/// literal sits in the source (secret scanners would flag it).
final String _jwt = [
  ['eyJ', 'hbGciOiJIUzI1NiJ9'].join(),
  ['eyJ', 'zdWIiOiIxMjM0NTY3ODkwIn0'].join(),
  'SflKxwRJSMeKKF2QT4fwpM',
].join('.');

String _randomCase(Random r, String s) => String.fromCharCodes(
  s.codeUnits.map(
    (u) => r.nextBool()
        ? String.fromCharCode(u).toUpperCase().codeUnitAt(0)
        : String.fromCharCode(u).toLowerCase().codeUnitAt(0),
  ),
);

void main() {
  group('text scrubbers', () {
    test('emails, cards, bearer tokens and JWTs are removed', () {
      final r = Redactor();
      final out = r.text(
        'user ada@example.com paid with ${_cards[1]}; '
        'Authorization: Bearer abcDEF123456789xyz and $_jwt',
      );
      expect(out, isNot(contains('ada@example.com')));
      expect(out, isNot(contains('1111')));
      expect(out, isNot(contains('abcDEF123456789xyz')));
      expect(out, isNot(contains('eyJ')));
      expect(r.scrubbers, {
        c.LogScrubber.email,
        c.LogScrubber.cardNumber,
        c.LogScrubber.bearerToken,
      });
    });

    test('numbers that fail the Luhn check are kept (no false positives)', () {
      final r = Redactor();
      const text =
          'order 4111111111111112 shipped, tracking 1234 5678 9012 3456';
      expect(r.text(text), text);
      expect(r.scrubbers, isEmpty);
    });

    test('every test card is removed, embedded anywhere', () {
      final random = Random(1);
      for (var i = 0; i < 200; i++) {
        final card = _cards[random.nextInt(_cards.length)];
        final text =
            '${'x' * random.nextInt(20)} $card ${'y' * random.nextInt(20)}';
        final out = Redactor().text(text);
        expect(
          out.replaceAll(RegExp('[ -]'), ''),
          isNot(contains(card.replaceAll(RegExp('[ -]'), ''))),
        );
      }
    });
  });

  group('headers', () {
    test('credential headers are redacted in any letter case', () {
      final random = Random(2);
      const names = [
        'authorization',
        'proxy-authorization',
        'cookie',
        'set-cookie',
        'x-api-key',
        'x-auth-token',
        'x-session-id',
        'x-amz-security-token',
        // The SDK's own identifiers, in either spelling (defence in depth:
        // its own traffic is never captured).
        'x-quoit-key',
        'x-quoit-install',
        'x-bugloop-key',
        'x-bugloop-install',
      ];
      for (var i = 0; i < 200; i++) {
        final name = _randomCase(random, names[random.nextInt(names.length)]);
        final r = Redactor();
        expect(r.header(name, 'secret-value-$i'), redacted, reason: name);
        expect(r.headersRedacted, 1);
      }
    });

    test('ordinary headers keep their values (scrubbed as text)', () {
      final r = Redactor();
      expect(r.header('Content-Type', 'application/json'), 'application/json');
      expect(r.header('Accept-Language', 'en-US'), 'en-US');
      expect(r.headersRedacted, 0);
    });

    test('custom header names are redacted and reported as custom', () {
      final r = Redactor(const QuoitRedaction(headers: {'X-Tenant'}));
      expect(r.header('x-tenant', 'acme'), redacted);
      expect(r.scrubbers, contains(c.LogScrubber.custom));
      expect(r.rulesVersion, 'builtin-4+custom');
    });
  });

  group('JSON bodies', () {
    Object? nest(Random r, String key, String secret, int depth) {
      Object? node = {key: secret, 'visible': 'ok'};
      for (var d = 0; d < depth; d++) {
        node = r.nextBool() ? {'level$d': node} : [node, 'filler'];
      }
      return node;
    }

    test('secret keys are redacted at any depth, any case', () {
      final random = Random(3);
      const keys = [
        'password',
        'newPassword',
        'access_token',
        'refreshToken',
        'apiKey',
        'client_secret',
        'cvv',
        'cardNumber',
        'otp',
      ];
      for (var i = 0; i < 300; i++) {
        final key = _randomCase(random, keys[random.nextInt(keys.length)]);
        final secret = 'S3CRET-$i-${random.nextInt(1 << 30)}';
        final body = jsonEncode(nest(random, key, secret, random.nextInt(8)));
        final out = Redactor().body(body, contentType: 'application/json');
        expect(out, isNot(contains(secret)), reason: '$key in $body');
        expect(out, contains('"visible":"ok"'));
      }
    });

    test('strings inside JSON are scrubbed too', () {
      final out = Redactor().body('{"note":"mail ada@example.com"}');
      expect(out, isNot(contains('ada@example.com')));
    });

    test('custom keys are redacted at any depth', () {
      final r = Redactor(const QuoitRedaction(keys: {'IBAN'}));
      final out = r.body('{"a":[{"iban":"DE89370400440532013000"}]}');
      expect(out, isNot(contains('DE89')));
      expect(r.scrubbers, contains(c.LogScrubber.custom));
    });

    test('truncated JSON falls back to text rules', () {
      final out = Redactor().body(
        '{"password":"x", "email":"ada@example.com"',
        contentType: 'application/json',
      );
      expect(out, isNot(contains('ada@example.com')));
    });

    test('form bodies are redacted by key', () {
      final out = Redactor().body(
        'user=ada&password=hunter2&next=%2Fhome',
        contentType: 'application/x-www-form-urlencoded',
      );
      expect(out, 'user=ada&password=$redacted&next=%2Fhome');
    });
  });

  group('URLs', () {
    test('secret query values are redacted, others kept', () {
      final out = Redactor().url(
        'https://api.example.com/v1/files?page=2&token=abc123&X-Amz-Signature=ffff&sig=1#top',
      );
      expect(
        out,
        'https://api.example.com/v1/files?page=2&token=$redacted'
        '&X-Amz-Signature=$redacted&sig=$redacted#top',
      );
    });

    test('custom keys apply to query parameters', () {
      final out = Redactor(
        const QuoitRedaction(keys: {'tenant'}),
      ).url('https://x.dev/?Tenant=acme&q=1');
      expect(out, 'https://x.dev/?Tenant=$redacted&q=1');
    });

    test('token-like path segments are redacted; ids and slugs kept', () {
      const hex =
          '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
      const b64 = 'Zm9vYmFyX3NlY3JldF90b2tlbl9BQkNERUYxMjM0NTY3ODkw';
      final r = Redactor();
      expect(
        r.url('https://api.example.com/reset/$hex/confirm?step=2'),
        'https://api.example.com/reset/$redacted/confirm?step=2',
      );
      expect(
        r.url('https://cdn.example.com/files/$b64'),
        'https://cdn.example.com/files/$redacted',
      );
      expect(r.scrubbers, contains(c.LogScrubber.bearerToken));
      // In free text (logs) too, through embedded URLs.
      expect(
        Redactor().text('GET https://x.dev/s/$b64 failed'),
        'GET https://x.dev/s/$redacted failed',
      );
      // Kept: UUIDs, numeric ids, lowercase slugs, short segments, the host.
      for (final keep in [
        'https://x.dev/orders/01928f3e-7b1a-7c3d-9e4f-000000000001',
        'https://x.dev/users/1844674407370955161', // int64-sized id
        'https://x.dev/blog/2026-10-14-how-we-made-our-checkout-flow-faster',
        'https://x.dev/v1/items/A1b2C3',
        'https://9f86d081884c7d659a2feaa0c55ad015.example.com/',
        '/relative/path/only',
      ]) {
        expect(Redactor().url(keep), keep);
      }
    });

    test('path tokens: the forms reset and signed links really take', () {
      const b64 = 'Zm9vYmFyX3NlY3JldF90b2tlbl9BQkNERUYxMjM0NTY3ODkw';
      const hex =
          '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
      final std = Uri.encodeComponent(
        'aGVsbG8+d29ybGQ/dG9rZW4xMjM0NTY3ODkwQUJDREVG==',
      );
      final cases = {
        // Flutter web's hash routes, with and without a query.
        'https://app.example.com/#/reset/$b64':
            'https://app.example.com/#/reset/$redacted',
        'https://app.example.com/#/reset/$b64?step=2&token=x':
            'https://app.example.com/#/reset/$redacted?step=2&token=$redacted',
        // Percent-encoded standard base64 (+, /, = padding).
        'https://x.dev/files/$std': 'https://x.dev/files/$redacted',
        // Extensions and signatures.
        'https://x.dev/dl/$b64.pdf': 'https://x.dev/dl/$redacted',
        'https://x.dev/i/invoice42.$hex': 'https://x.dev/i/$redacted',
        // Matrix parameters.
        'https://x.dev/app;jsessionid=0123456789ABCDEF0123456789ABCDEF/home':
            'https://x.dev/$redacted/home',
        // Lower case with digits, and 128-bit base62 (22 characters).
        'https://x.dev/r/k3j9x8q2w7e5r1t6y4u0i9o8p7a6s5d4':
            'https://x.dev/r/$redacted',
        'https://x.dev/r/4fKq9ZtR2mXw8LpB3nVs1Y': 'https://x.dev/r/$redacted',
        // A route (no scheme) that contains a URL later.
        '/reset/$b64/next/https://x.dev/':
            '/reset/$redacted/next/https://x.dev/',
      };
      for (final MapEntry(key: input, value: expected) in cases.entries) {
        expect(Redactor().url(input), expected, reason: input);
      }

      // Free text: trailing punctuation, and paths without a host.
      expect(
        Redactor().text('see https://x.dev/reset/$b64. Then retry'),
        'see https://x.dev/reset/$redacted. Then retry',
      );
      expect(
        Redactor().text('GET /reset/$b64 failed (/dl/$b64.pdf)'),
        'GET /reset/$redacted failed (/dl/$redacted)',
      );
    });

    test('path tokens: ordinary paths and identifiers stay readable', () {
      for (final keep in [
        'https://x.dev/api/getUserPrefsForAccount2FA',
        'https://x.dev/v2/products/blue-shirt-xl-2026/reviews',
        'https://x.dev/o/01928F3E-7B1A-7C3D-9E4F-000000000001',
        'https://x.dev/docs/#section-2',
        '/home/settings/profile',
        '#/orders/1844674407370955161',
      ]) {
        expect(Redactor().url(keep), keep);
      }
      expect(
        Redactor().text('Navigated to /home and fetched /api/v1/items?page=2'),
        'Navigated to /home and fetched /api/v1/items?page=2',
      );
    });

    test('emails in paths are scrubbed', () {
      expect(
        Redactor().url('https://x.dev/users/ada@example.com'),
        isNot(contains('ada@')),
      );
    });
  });

  group('coverage of common secret names', () {
    for (final key in [
      'pwd',
      'pass',
      'passcode',
      'passphrase',
      'access_key',
      'accessKey',
      'accessKeyId',
      'one_time_code',
      'pin',
      'user_pin',
    ]) {
      test('JSON key "$key" is redacted', () {
        final out = Redactor().body('{"$key":"S3CRET"}');
        expect(out, isNot(contains('S3CRET')));
      });
    }

    for (final header in ['x-functions-key', 'ocp-apim-subscription-key']) {
      test('header "$header" is redacted', () {
        expect(Redactor().header(header, 'S3CRET'), redacted);
      });
    }

    test('innocent keys are kept', () {
      const body =
          '{"author":"ada","className":"Cart","footprint":3,"spin":1,'
          '"session_count":2}';
      final out = Redactor().body(body);
      for (final kept in ['ada', 'Cart', '"footprint":3', '"spin":1']) {
        expect(out, contains(kept));
      }
    });
  });

  group('JSON cut off at the 32 KB cap', () {
    test('secret values are redacted by key without parsing', () {
      // An opaque token early, a password cut mid-string at the cap, and an
      // array of ordinary records in between.
      final records = List.generate(400, (i) => '{"id":$i,"name":"item $i"}');
      // Assembled at runtime: secret scanners flag token-shaped literals.
      final token = ['opaque', 'test', 'value'].join('-');
      final full =
          '{"access_token":"$token",'
          '"items":[${records.join(',')}],'
          '"password":"hunter2-is-a-very-long-secret-value"}';
      final cut = full.substring(0, full.indexOf('hunter2') + 7);
      final out = Redactor().body(cut, contentType: 'application/json');
      expect(out, isNot(contains(token)));
      expect(out, isNot(contains('hunter2')));
      expect(out, contains('"name":"item 3"'), reason: 'ordinary data kept');
    });

    test('custom keys and scalar values too', () {
      final r = Redactor(const QuoitRedaction(keys: {'iban'}));
      final out = r.body(
        '{"iban":"DE89370400440532013000","pin":1234,"list":[1,2',
        contentType: 'application/json',
      );
      expect(out, isNot(contains('DE89')));
      expect(out, isNot(contains('1234')));
    });
  });

  group('performance on the largest bodies (32 KB)', () {
    final inputs = {
      'truncated JSON': '{"a":"${'x' * 32760}',
      'many short pairs': '{${List.filled(3000, '"k":"v"').join(',')}',
      'letters, no @': 'x' * 32768,
      'letters with a late @': '${'x' * 32760}@a.dev',
      'digits': '1' * 32768,
      'digit groups': '1234 ' * 6553,
      'word characters and dots': 'a.b_c-' * 5461,
    };
    for (final MapEntry(key: name, value: text) in inputs.entries) {
      test('$name: linear time', () {
        final watch = Stopwatch()..start();
        Redactor().body(text, contentType: 'text/plain');
        expect(watch.elapsedMilliseconds, lessThan(200));
      });
    }

    test('emails are still found after the change', () {
      final out = Redactor().text('a@b.co, x.y+z@sub.example.com and @handle');
      expect(out, '$redacted, $redacted and @handle');
    });
  });

  group('M1 security review: free text and URLs', () {
    // Test values assembled at runtime: secret scanners flag literals.
    final opaque = ['opaque', 'token', 'value', '42'].join('-');

    final leaks = <String, String>{
      'key=value pairs': 'login failed password=hunter2 api_key=$opaque',
      'JSON inside a log line':
          'response {"refresh_token":"$opaque","password":"hunter2"}',
      'URL in an exception message':
          'HttpException: Connection closed, uri = '
          'https://api.example.com/x?access_token=$opaque',
      'image URL token (Firebase Storage style)':
          'NetworkImageLoadException: HTTP request failed, statusCode: 403, '
          'https://firebasestorage.example.com/o/a.png?alt=media&token=$opaque',
      'DRF-style authorization': 'Authorization: Token $opaque',
      'token in a URL fragment':
          'myapp://callback?state=1#access_token=$opaque&refresh_token=x$opaque',
      'fragment without a query': 'myapp://cb#refresh_token=$opaque',
      'GraphQL argument': 'mutation { login(password: "hunter2") }',
      'semicolon parameters': 'https://x.dev/p;session=$opaque;v=1',
    };
    for (final MapEntry(key: name, value: input) in leaks.entries) {
      test(name, () {
        final out = Redactor().text(input);
        expect(out, isNot(contains(opaque)), reason: out);
        expect(out, isNot(contains('hunter2')), reason: out);
      });
    }

    test('URL-valued headers lose their secret parameters', () {
      final r = Redactor();
      expect(
        r.header('Location', 'https://app.dev/cb?code=AUTHCODE123&state=s'),
        'https://app.dev/cb?code=$redacted&state=s',
      );
      expect(
        r.header('Referer', 'https://app.dev/reset?token=$opaque'),
        isNot(contains(opaque)),
      );
    });

    test('unsigned and truncated JWTs are removed', () {
      final header = ['eyJ', 'hbGciOiJub25lIn0'].join();
      final payload = ['eyJ', 'zdWIiOiJ1c2VyLTQyIn0'].join();
      for (final token in ['$header.$payload.', '$header.$payload']) {
        expect(Redactor().text('t=$token'), isNot(contains(payload)));
      }
    });

    test('CSRF, refresh and access headers are redacted', () {
      for (final h in [
        'x-csrf-token',
        'X-XSRF-TOKEN',
        'x-refresh',
        'x-access',
      ]) {
        expect(Redactor().header(h, opaque), redacted, reason: h);
      }
    });

    test('XML bodies are redacted by element name', () {
      final out = Redactor().body(
        '<login><user>ada</user><password>hunter2</password></login>',
        contentType: 'application/xml',
      );
      expect(out, isNot(contains('hunter2')));
      expect(out, contains('<user>ada</user>'));
    });

    test('a secret key holding an object in cut-off JSON hides the rest', () {
      final out = Redactor().body(
        '{"user":"ada","session": {"id": "abc", "refresh": "$opaque"}, '
        '"x": [1,',
        contentType: 'application/json',
      );
      expect(out, isNot(contains(opaque)));
      expect(out, contains('"user":"ada"'));
    });

    test('escaped JSON keys are matched by their decoded name', () {
      final out = Redactor().body(
        r'{"\u0070assword":"hunter2","list":[1,',
        contentType: 'application/json',
      );
      expect(out, isNot(contains('hunter2')));
    });

    test('ordinary text is left alone', () {
      const text =
          'GET /items?page=2 took 120 ms; status: 200, count=17, '
          'at CartPage.build (package:shop/cart.dart:42:7)';
      expect(Redactor().text(text), text);
    });
  });

  group('new patterns stay linear (32 KB)', () {
    final inputs = {
      'long key-like run': 'a' * 32768,
      'many key=value pairs': List.filled(3000, 'k=v').join(' '),
      'many URLs': List.filled(800, 'https://x.dev/a?b=c').join(' '),
      'unterminated quote after a key': 'password: "${'x' * 32760}',
      'XML-ish without closing tags': '<a>' * 10000,
      'many colons': ':' * 32768,
    };
    for (final MapEntry(key: name, value: text) in inputs.entries) {
      test(name, () {
        final watch = Stopwatch()..start();
        Redactor().text(text);
        Redactor().body(text, contentType: 'application/xml');
        expect(watch.elapsedMilliseconds, lessThan(300));
      });
    }
  });

  group('print-based HTTP loggers (Quoit.runZoned)', () {
    // Dio's LogInterceptor and package:logger write headers with print().
    test('cookie lines lose every value', () {
      final r = Redactor();
      expect(r.text('cookie: sid=abc123; theme=dark'), 'cookie: [redacted]');
      expect(
        r.text('Set-Cookie: SID=xyz; Path=/; HttpOnly'),
        'Set-Cookie: [redacted]',
      );
      expect(r.text('headers: {Cookie: a=1; b=2}'), isNot(contains('a=1')));
    });

    test('a cookie key in key=value text is a secret too', () {
      expect(
        Redactor().text('session_cookie=xyz'),
        'session_cookie=[redacted]',
      );
    });

    test('other lines are untouched', () {
      expect(
        Redactor().text('content-type: application/json'),
        'content-type: application/json',
      );
    });
  });
}
