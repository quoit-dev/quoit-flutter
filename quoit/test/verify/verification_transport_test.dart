import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/fixtures.dart';

/// The verification calls (ADR-0014) over real loopback HTTP.
void main() {
  const install = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
  const attempt = '5b0f3f2e-6c1a-4d2b-9a3e-1f2d3c4b5a69';
  late HttpServer server;
  late int status;
  late List<int> response;
  late List<HttpRequest> seen;
  late List<String> bodies;

  setUp(() async {
    status = 200;
    response = [];
    seen = [];
    bodies = [];
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((req) async {
        seen.add(req);
        bodies.add(await utf8.decodeStream(req));
        req.response
          ..statusCode = status
          ..add(response);
        await req.response.close();
      });
  });
  tearDown(() => server.close(force: true));

  HttpUploadTransport transport() => HttpUploadTransport(
    endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
    projectKey: 'pk_dev_acmeshop00000000',
    sdkVersion: '0.0.1',
  );

  Object? fixture(String type, String kind, String name) => jsonDecode(
    File(
      '${contractFixtures()}/$type/$kind/$name.json',
    ).readAsStringSync(),
  );

  test('asks with the key and install id; reads a pending fix', () async {
    response = utf8.encode(
      jsonEncode(fixture('VerificationPendingV1', 'valid', 'build-link')),
    );
    final t = transport();
    addTearDown(t.close);
    final fix = await t.fetchPendingFix(install);
    expect(fix?.delivery, 'build_link');
    expect(fix?.buildUrl?.scheme, 'https');
    expect(seen.single.uri.path, '/v1/verification');
    expect(seen.single.headers.value('x-quoit-install'), install);
    expect(
      seen.single.headers.value('x-quoit-key'),
      'pk_dev_acmeshop00000000',
    );
  });

  test(
    '204, errors, malformed and oversized bodies are all "nothing"',
    () async {
      final t = transport();
      addTearDown(t.close);
      status = 204;
      expect(await t.fetchPendingFix(install), isNull);
      status = 500;
      expect(await t.fetchPendingFix(install), isNull);
      status = 200;
      response = utf8.encode('{"attempt_id": 1}');
      expect(await t.fetchPendingFix(install), isNull);
      response = List.filled(HttpUploadTransport.maxVerificationBytes + 1, 32);
      expect(await t.fetchPendingFix(install), isNull);
    },
  );

  test('screenshot bytes, or null', () async {
    final t = transport();
    addTearDown(t.close);
    response = [1, 2, 3];
    expect(await t.fetchFixScreenshot(install, attempt), [1, 2, 3]);
    expect(seen.last.uri.path, '/v1/verification/$attempt/screenshot');
    status = 404;
    expect(await t.fetchFixScreenshot(install, attempt), isNull);
  });

  test(
    'answers: 202 sent; only refusals dropped; proxies, redirects, 429, '
    '5xx, 401 retried',
    () async {
      final t = transport();
      addTearDown(t.close);
      Future<AnswerDelivery> post(int s) {
        status = s;
        return t.postAnswer(install, attempt, {'result': 'fixed'});
      }

      expect(await post(202), AnswerDelivery.sent);
      expect(jsonDecode(bodies.last), {'result': 'fixed'});
      expect(seen.last.method, 'POST');
      for (final s in [400, 404, 413, 415, 422]) {
        expect(await post(s), AnswerDelivery.dropped, reason: '$s');
      }
      // A captive network or TLS-inspecting proxy must never cost the answer.
      for (final s in [200, 204, 302, 307, 401, 403, 407, 408, 409, 410]) {
        expect(await post(s), AnswerDelivery.retry, reason: '$s');
      }
      for (final s in [429, 500, 503]) {
        expect(await post(s), AnswerDelivery.retry, reason: '$s');
      }
    },
  );

  test('a network failure keeps the answer', () async {
    final t = transport();
    addTearDown(t.close);
    await server.close(force: true);
    expect(
      await t.postAnswer(install, attempt, {'result': 'fixed'}),
      AnswerDelivery.retry,
    );
  });

  group('readPendingFix agrees with the generated parser', () {
    for (final name in ['build-link', 'shorebird']) {
      test('valid $name', () {
        final json = fixture('VerificationPendingV1', 'valid', name);
        final g = c.VerificationPendingV1.fromJson(json);
        final m = readPendingFix(json);
        expect(m.attemptId, g.attemptId);
        expect(m.reportId, g.reportId);
        expect(m.delivery, g.delivery.wire);
        expect(m.buildUrl?.toString(), g.buildUrl);
        expect(m.track, g.track);
        expect(m.description, g.description);
        expect(m.hasScreenshot, g.hasScreenshot);
        expect(m.reportedBuildNumber, g.reportedBuildNumber);
        expect(m.patchNumber, g.patchNumber);
      });
    }

    test('a missing required field is refused by both', () {
      final json = {
        ...fixture('VerificationPendingV1', 'valid', 'build-link')!
            as Map<String, Object?>,
      }..remove('description');
      expect(
        () => c.VerificationPendingV1.fromJson(json),
        throwsA(isA<c.ContractViolation>()),
      );
      expect(() => readPendingFix(json), throwsFormatException);
    });
  });
}
