import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/fixtures.dart';

/// Real HTTP against a loopback server: status classes, exact headers.
void main() {
  late HttpServer server;
  late int status;
  late Object? body;
  String? retryAfter;
  var hugeResponse = false;
  final seen = <HttpRequest>[];
  final seenBodies = <List<int>>[];

  setUp(() async {
    for (final list in [seen, seenBodies]) {
      list.clear();
    }
    status = 200;
    body = null;
    retryAfter = null;
    hugeResponse = false;
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((req) async {
        seen.add(req);
        seenBodies.add(await req.fold<List<int>>([], (a, b) => a..addAll(b)));
        req.response.statusCode = status;
        if (retryAfter != null) {
          req.response.headers.set('retry-after', retryAfter!);
        }
        if (hugeResponse) req.response.add(List.filled(200 * 1024, 120));
        if (body != null) {
          req.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(body));
        }
        await req.response.close();
      });
  });
  tearDown(() => server.close(force: true));

  HttpUploadTransport transport() => HttpUploadTransport(
    endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
    projectKey: 'pk_dev_acmeshop00000000',
    sdkVersion: '0.0.1',
  );
  UploadTarget target(int port) => UploadTarget(
    Uri.parse('http://127.0.0.1:$port/up/a'),
    const [('content-type', 'image/png')],
  );
  final bytes = Uint8List.fromList(List.filled(1234, 9));

  group('API status classes', () {
    final cases = <int, Type>{
      400: Rejected<void>,
      413: Rejected<void>,
      422: Rejected<void>,
      409: Rejected<void>, // id used by another project (ADR-0003)
      401: Misconfigured<void>,
      403: Misconfigured<void>,
      404: Misconfigured<void>, // wrong endpoint path: never discard reports
      405: Misconfigured<void>,
      408: RetryLater<void>,
      429: RetryLater<void>,
      500: RetryLater<void>,
      503: RetryLater<void>,
    };
    for (final MapEntry(key: code, value: type) in cases.entries) {
      test('manifest $code -> $type', () async {
        status = code;
        final t = transport();
        addTearDown(t.close);
        final o = await t.postManifest('r', Uint8List(2));
        expect(o.runtimeType, type);
      });
    }
  });

  group('presigned upload status classes', () {
    test('PUT 413 is final', () async {
      status = 413;
      final t = transport();
      addTearDown(t.close);
      expect(await t.put(target(server.port), bytes), isA<Rejected<void>>());
    });

    for (final code in [400, 401, 403]) {
      test(
        'PUT $code -> retry (expired or bad signature: presign again)',
        () async {
          status = code;
          final t = transport();
          addTearDown(t.close);
          expect(
            await t.put(target(server.port), bytes),
            isA<RetryLater<void>>(),
          );
        },
      );
    }
  });

  test('PUT sends the signed headers and exact length', () async {
    final t = transport();
    addTearDown(t.close);
    expect(await t.put(target(server.port), bytes), isA<Ok<void>>());
    final req = seen.single;
    expect(req.method, 'PUT');
    expect(req.headers.value('content-type'), 'image/png');
    expect(req.headers.contentLength, 1234);
    expect(req.headers.value(HttpUploadTransport.sdkHeader), '0.0.1');
    expect(seenBodies.single, bytes);
  });

  test(
    'manifest: only a 202 naming this report is an acknowledgement',
    () async {
      status = 202;
      body = {
        'report_id': '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
        'status': 'accepted',
      };
      final t = transport();
      addTearDown(t.close);
      expect(
        await t.postManifest(
          '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
          Uint8List(2),
        ),
        isA<Ok<void>>(),
      );
      expect(
        await t.postManifest(
          '01928f3e-7b1a-7c3d-9e4f-000000000000',
          Uint8List(2),
        ),
        isA<RetryLater<void>>(),
      );
      expect(
        seen.first.headers.value('x-quoit-key'),
        'pk_dev_acmeshop00000000',
      );
    },
  );

  test('presign: upload URLs with another scheme are refused', () async {
    body = {
      'report_id': '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
      'uploads': [
        {
          'asset_id': '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
          'method': 'PUT',
          'url': 'https://elsewhere.example/up',
          'required_headers': <Object>[],
          'expires_at': '2026-10-07T12:00:00Z',
        },
      ],
    };
    final t = transport();
    addTearDown(t.close);
    final o = await t.presign('01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f', const []);
    // A server configuration problem: never discard the report.
    expect(o, isA<Misconfigured<Map<String, UploadTarget>>>());
  });

  test('connection refused is a retry, never an exception', () async {
    final port = server.port;
    await server.close(force: true);
    final t = HttpUploadTransport(
      endpoint: Uri.parse('http://127.0.0.1:$port'),
      projectKey: 'k',
      sdkVersion: '0',
    );
    addTearDown(t.close);
    expect(await t.postManifest('r', Uint8List(1)), isA<RetryLater<void>>());
  });

  group('minimal response readers agree with the generated parsers', () {
    Object? fixture(String type, String kind, String name) => jsonDecode(
      File(
        '${contractFixtures()}/$type/$kind/$name.json',
      ).readAsStringSync(),
    );

    test('PresignResponseV1 valid fixture', () {
      final json = fixture('PresignResponseV1', 'valid', 'one-upload');
      final generated = c.PresignResponseV1.fromJson(json);
      final minimal = readPresignResponse(json);
      expect(minimal.reportId, generated.reportId);
      expect(minimal.uploads, hasLength(generated.uploads.length));
      for (var i = 0; i < generated.uploads.length; i++) {
        final (id, url, headers) = minimal.uploads[i];
        final g = generated.uploads[i];
        expect((id, url.toString()), (g.assetId, g.url));
        expect(headers, [for (final h in g.requiredHeaders) (h.key, h.value)]);
      }
    });

    test('PresignResponseV1 with a non-PUT method is refused by both', () {
      final json = fixture('PresignResponseV1', 'invalid', 'wrong-method');
      expect(
        () => c.PresignResponseV1.fromJson(json),
        throwsA(isA<c.ContractViolation>()),
      );
      expect(() => readPresignResponse(json), throwsFormatException);
    });

    test('ReportAcceptedV1 valid and invalid fixtures', () {
      final ok = fixture('ReportAcceptedV1', 'valid', 'accepted');
      expect(
        readAcceptedReportId(ok),
        c.ReportAcceptedV1.fromJson(ok).reportId,
      );
      final bad = fixture('ReportAcceptedV1', 'invalid', 'wrong-status');
      expect(
        () => c.ReportAcceptedV1.fromJson(bad),
        throwsA(isA<c.ContractViolation>()),
      );
      expect(() => readAcceptedReportId(bad), throwsFormatException);
    });
  });

  test('Retry-After (seconds) is passed on with the retry', () async {
    status = 503;
    retryAfter = '120';
    final t = transport();
    addTearDown(t.close);
    final o = await t.postManifest('r', Uint8List(2));
    expect((o as RetryLater<void>).retryAfter, const Duration(seconds: 120));
  });

  test('an oversized response is not read into memory (retry)', () async {
    status = 202;
    hugeResponse = true;
    final t = transport();
    addTearDown(t.close);
    final o = await t.postManifest('r', Uint8List(2));
    expect(o, isA<RetryLater<void>>());
  });

  test('a large body is uploaded in chunks, exactly', () async {
    final big = Uint8List.fromList(List.generate(300 * 1024, (i) => i % 251));
    final t = transport();
    addTearDown(t.close);
    expect(await t.put(target(server.port), big), isA<Ok<void>>());
    expect(seenBodies.single, big);
  });

  test(
    "the host's overrides (e.g. accept-any-certificate) are not used",
    () async {
      var hostCreated = 0;
      await HttpOverrides.runZoned(
        () async {
          final t = transport();
          addTearDown(t.close);
          await t.put(target(server.port), bytes);
        },
        createHttpClient: (c) {
          hostCreated++;
          return HttpClient(context: c);
        },
      );
      expect(hostCreated, 0);
    },
  );
}
