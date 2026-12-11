import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/buffers/network_buffer.dart';
import 'package:quoit/src/buffers/network_capture.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

void main() {
  late HttpServer server;
  late Uri base;
  final received = <String>[];

  final paths = <String>[];

  setUp(() async {
    received.clear();
    paths.clear();
    NetworkCapture.reset();
    QuoitRuntime.reset();
    NetworkBuffer.instance
      ..clear()
      ..recording = true;
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((req) async {
        received.add(await utf8.decodeStream(req));
        paths.add(req.uri.toString());
        final res = req.response;
        switch (req.uri.path) {
          case '/json':
            res
              ..headers.contentType = ContentType.json
              ..headers.set('set-cookie', 'sid=abc123')
              ..write('{"token":"s3cr3t","total":42}');
          case '/big':
            res
              ..headers.contentType = ContentType.text
              ..write('x' * 100000);
          case '/png':
            res
              ..headers.contentType = ContentType('image', 'png')
              ..add(List.filled(5000, 1));
          default:
            res.statusCode = 404;
        }
        await res.close();
      });
    base = Uri.parse('http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    NetworkCapture.instance.uninstall();
    HttpOverrides.global = null;
    await server.close(force: true);
  });

  Future<(int, String)> post(
    String path,
    String body, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(
        base.replace(path: path, query: 'page=2&token=abc'),
      );
      headers.forEach(req.headers.set);
      req.headers.contentType = ContentType.json;
      req.write(body);
      final res = await req.close();
      return (res.statusCode, await utf8.decodeStream(res));
    } finally {
      client.close();
    }
  }

  test('a member dart:io adds later fails clearly instead of breaking the '
      'host build', () async {
    NetworkCapture.instance.install();
    final client = HttpClient();
    try {
      final req = await client.getUrl(base.replace(path: '/json'));
      final res = await req.close();
      await res.drain<void>();
      // Stand-ins for members a future Dart release might add: the wrappers
      // compile without them (their own noSuchMethod) and fail with a message.
      for (final target in <Object>[client, req, res]) {
        expect(
          () => (target as dynamic).memberAddedInAFutureDart(),
          throwsA(
            isA<UnsupportedError>().having(
              (e) => e.message,
              'message',
              contains('captureNetwork'),
            ),
          ),
          reason: target.runtimeType.toString(),
        );
      }
      expect(client.runtimeType.toString(), contains('Capturing'));
      // Capture is off afterwards and the failure was recorded.
      expect(NetworkCapture.instance.installed, isFalse);
      expect(
        QuoitRuntime.instance.failures,
        contains(startsWith('network.unsupported_member')),
      );
    } finally {
      client.close();
    }
  });

  test('records a full exchange without changing it', () async {
    NetworkCapture.instance.install();
    final (status, body) = await post(
      '/json',
      '{"password":"hunter2","sku":"A-1"}',
      headers: {'authorization': 'Bearer abcdefghijkl'},
    );
    // The host sees exactly what the server sent and the server got exactly
    // what the host wrote.
    expect((status, body), (200, '{"token":"s3cr3t","total":42}'));
    expect(received.single, '{"password":"hunter2","sku":"A-1"}');

    final e = NetworkBuffer.instance.freeze().single;
    expect((e.method, e.status, e.url.path), ('POST', 200, '/json'));
    expect(e.duration, isNotNull);

    final redactor = Redactor();
    final entry = e.toContract(redactor);
    final json = jsonEncode(entry.toJson());
    // authorization (request) and set-cookie (response), counted for the
    // manifest's redaction block.
    expect(redactor.headersRedacted, 2);
    c.NetworkEntryV1.fromJson(jsonDecode(json)); // contract-valid
    for (final secret in [
      'hunter2',
      's3cr3t',
      'abcdefghijkl',
      'abc123',
      'token=abc',
    ]) {
      expect(json, isNot(contains(secret)), reason: secret);
    }
    expect(entry.request.body, contains('"sku":"A-1"'));
    expect(entry.response!.body, contains('"total":42'));
    expect(entry.url, contains('page=2'));
  });

  test('bodies are capped at the contract limit; size is kept', () async {
    NetworkCapture.instance.install();
    final client = HttpClient();
    final res = await (await client.getUrl(base.replace(path: '/big'))).close();
    expect(
      (await utf8.decodeStream(res)).length,
      100000,
      reason: 'host unaffected',
    );
    client.close();
    final entry = NetworkBuffer.instance.freeze().single.toContract(Redactor());
    expect(entry.response!.body!.length, c.ContractLimits.maxBody);
    expect(entry.response!.bodySize, 100000);
  });

  test('binary bodies: size only', () async {
    NetworkCapture.instance.install();
    final client = HttpClient();
    final res = await (await client.getUrl(base.replace(path: '/png'))).close();
    await res.drain<void>();
    client.close();
    final entry = NetworkBuffer.instance.freeze().single.toContract(Redactor());
    expect(entry.response!.body, isNull);
    expect(entry.response!.bodySize, 5000);
  });

  test("the SDK's own requests are never recorded", () async {
    NetworkCapture.instance.install();
    await post('/json', '{}', headers: {sdkTrafficHeader: '0.0.1'});
    expect(NetworkBuffer.instance.length, 0);
  });

  test(
    'failures are recorded and the original error still reaches the app',
    () async {
      NetworkCapture.instance.install();
      final port = server.port;
      await server.close(force: true);
      final client = HttpClient();
      await expectLater(
        () async => (await client.getUrl(
          Uri.parse('http://127.0.0.1:$port/x'),
        )).close(),
        throwsA(isA<SocketException>()),
      );
      client.close();
      expect(
        NetworkBuffer.instance.freeze().single.errorType,
        'SocketException',
      );
    },
  );

  test('chains to existing overrides and restores them on uninstall', () async {
    final host = _CountingOverrides();
    HttpOverrides.global = host;
    NetworkCapture.instance.install();
    await post('/json', '{}');
    expect(
      host.created,
      1,
      reason: "the host's override still creates clients",
    );
    expect(NetworkBuffer.instance.length, 1);

    NetworkCapture.instance.uninstall();
    expect(identical(HttpOverrides.current, host), isTrue);
  });

  test(
    'a later host override is kept on uninstall; ours stops recording',
    () async {
      NetworkCapture.instance.install();
      final client = HttpClient(); // created while installed
      final later = _CountingOverrides();
      HttpOverrides.global = later;
      NetworkCapture.instance.uninstall();
      expect(identical(HttpOverrides.current, later), isTrue);
      final res = await (await client.getUrl(
        base.replace(path: '/json'),
      )).close();
      await res.drain<void>();
      client.close();
      expect(NetworkBuffer.instance.length, 0);
    },
  );

  test("the SDK's own failed uploads are never recorded", () async {
    NetworkCapture.instance.install();
    final port = server.port;
    await server.close(force: true);
    final transport = HttpUploadTransport(
      endpoint: Uri.parse('http://127.0.0.1:$port'),
      projectKey: 'pk_dev_acmeshop00000000',
      sdkVersion: '0.0.1',
    );
    final outcome = await transport.postManifest('r', Uint8List(2));
    transport.close();
    expect(outcome, isA<RetryLater<void>>());
    expect(NetworkBuffer.instance.length, 0);
  });

  test(
    'host-style methods keep the request exactly as dart:io opens it',
    () async {
      NetworkCapture.instance.install();
      final client = HttpClient();
      final res = await (await client.get(
        '127.0.0.1',
        server.port,
        '/json?x=1',
      )).close();
      await res.drain<void>();
      client.close();
      expect(paths.single, '/json?x=1');
      final e = NetworkBuffer.instance.freeze().single;
      expect((e.url.path, e.url.query), ('/json', 'x=1'));
    },
  );

  test('writeAll iterates the host iterable once', () async {
    NetworkCapture.instance.install();
    var produced = 0;
    Iterable<String> parts() sync* {
      produced++;
      yield 'a';
      yield 'b';
    }

    final client = HttpClient();
    final req = await client.postUrl(base.replace(path: '/json'));
    req.writeAll(parts(), ',');
    await (await req.close()).drain<void>();
    client.close();
    expect(produced, 1);
    expect(received.single, 'a,b');
  });

  test('the buffer keeps the last 100 exchanges', () {
    for (var i = 0; i < 150; i++) {
      NetworkBuffer.instance.add(
        RawExchange(DateTime(2026), 'GET', Uri.parse('https://x.dev/$i')),
      );
    }
    final kept = NetworkBuffer.instance.freeze();
    expect(kept, hasLength(maxNetworkEntries));
    expect(kept.first.url.path, '/50');
  });
}

class _CountingOverrides extends HttpOverrides {
  int created = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    return super.createHttpClient(context);
  }
}
