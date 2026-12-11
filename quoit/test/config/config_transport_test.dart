import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/platform/current_platform.dart';
import 'package:quoit/src/upload/transport.dart';

/// The config request and the upload-host allowlist over real loopback HTTP.
void main() {
  late HttpServer server;
  late int status;
  late Object? body;
  late List<HttpRequest> seen;
  var huge = false;

  setUp(() async {
    status = 200;
    body = {'schema_version': '1'};
    seen = [];
    huge = false;
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((req) async {
        seen.add(req);
        req.response
          ..statusCode = status
          ..headers.set('etag', '"v9"');
        if (huge) req.response.add(List.filled(20 * 1024, 32));
        if (status == 200 && !huge) req.response.write(jsonEncode(body));
        await req.response.close();
      });
  });
  tearDown(() => server.close(force: true));

  HttpUploadTransport transport({Set<String> hosts = const {}}) =>
      HttpUploadTransport(
        endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
        projectKey: 'pk_dev_acmeshop00000000',
        sdkVersion: '0.0.1',
        uploadHosts: hosts,
      );

  test('GET /v1/config/{key}, marked as SDK traffic, with the ETag', () async {
    final t = transport();
    addTearDown(t.close);
    final result = await t.fetchConfig(null);
    expect(result, isA<ConfigBody>());
    expect((result as ConfigBody).etag, '"v9"');
    expect(seen.single.uri.path, '/v1/config/pk_dev_acmeshop00000000');
    expect(seen.single.headers.value('x-quoit-sdk'), isNotNull);
    // The per-version installs baseline (ADR-0015): the platform name only.
    expect(
      seen.single.headers.value('x-quoit-platform'),
      currentPlatform().toJson(),
    );
    expect(seen.single.headers.value('x-quoit-install'), isNull);
    expect(seen.single.headers.value('if-none-match'), isNull);
  });

  test('revalidates with If-None-Match; 304 means not modified', () async {
    status = 304;
    final t = transport();
    addTearDown(t.close);
    expect(await t.fetchConfig('"v9"'), isA<ConfigNotModified>());
    expect(seen.single.headers.value('if-none-match'), '"v9"');
  });

  test(
    'errors, oversized bodies and refused connections are "unavailable"',
    () async {
      status = 500;
      final t = transport();
      addTearDown(t.close);
      expect(await t.fetchConfig(null), isA<ConfigUnavailable>());
      status = 200;
      huge = true;
      expect(await t.fetchConfig(null), isA<ConfigUnavailable>());
      await server.close(force: true);
      expect(await t.fetchConfig(null), isA<ConfigUnavailable>());
    },
  );

  group('presign upload hosts (threat T18)', () {
    Map<String, Object?> presignTo(String url) => {
      'report_id': '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
      'uploads': [
        {
          'asset_id': '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
          'method': 'PUT',
          'url': url,
          'required_headers': <Object>[],
          'expires_at': '2026-10-07T12:00:00Z',
        },
      ],
    };

    test(
      'a host that is neither the endpoint nor allowed is refused',
      () async {
        body = presignTo('http://uploads.attacker.example/up');
        final t = transport();
        addTearDown(t.close);
        final o = await t.presign(
          '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
          const [],
        );
        expect(o, isA<Misconfigured<Map<String, UploadTarget>>>());
      },
    );

    test('an allowed host is accepted', () async {
      body = presignTo('http://uploads.example/up');
      final t = transport(hosts: {'uploads.example'});
      addTearDown(t.close);
      final o = await t.presign(
        '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
        const [],
      );
      expect(o, isA<Ok<Map<String, UploadTarget>>>());
    });

    test("the endpoint's own host is always accepted", () async {
      body = presignTo('http://127.0.0.1:${server.port}/_dev/uploads/x');
      final t = transport();
      addTearDown(t.close);
      final o = await t.presign(
        '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
        const [],
      );
      expect(o, isA<Ok<Map<String, UploadTarget>>>());
    });
  });
}
