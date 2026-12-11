import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/report/config.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/report/manifest.dart';
import 'package:quoit/src/upload/outbox.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit/src/version.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Captures what the uploader would send.
class _Capture implements UploadTransport {
  final Map<String, Uint8List> uploads = {};
  final Map<String, Map<String, Object?>> descriptors = {};
  Uint8List? manifest;

  @override
  Future<Outcome<Map<String, UploadTarget>>> presign(
    String reportId,
    List<Map<String, Object?>> assets,
  ) async {
    for (final a in assets) {
      descriptors[a['asset_id']! as String] = a;
    }
    return Ok({
      for (final a in assets)
        a['asset_id']! as String: UploadTarget(
          Uri.parse('https://up.test/${a['asset_id']}'),
          const [],
        ),
    });
  }

  @override
  Future<Outcome<void>> put(UploadTarget t, Uint8List bytes) async {
    uploads[t.url.pathSegments.last] = bytes;
    return const Ok(null);
  }

  @override
  Future<Outcome<void>> postManifest(String id, Uint8List m) async {
    manifest = m;
    return const Ok(null);
  }

  @override
  void close() {}
}

const DeviceFacts _facts = (
  platform: c.Platform.android,
  locale: 'de-DE',
  widthPx: 1080.0,
  heightPx: 2400.0,
  pixelRatio: 2.75,
  buildMode: c.BuildMode.release,
  dartVersion: '3.9.0 (stable) (Tue Sep 2 2025) on "android_arm64"',
);

ReportDraft _draft({
  bool screenshot = true,
  bool shapes = true,
  c.SdkHealthV1? sdkHealth,
}) => ReportDraft(
  description: 'Checkout total is wrong',
  sdkHealth: sdkHealth,
  screenshotPng: screenshot ? Uint8List.fromList(List.filled(5000, 7)) : null,
  shapes: shapes
      ? const [
          c.BoxShape(
            rect: c.NormalizedRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2),
            color: '#E53935FF',
            strokeWidth: 4,
          ),
        ]
      : const [],
  maskedRegions: const [],
  logsNdjson: Uint8List.fromList(
    utf8.encode(
      '{"kind":"log","ts":"2026-10-07T09:15:02.123Z",'
      '"source":"debug_print","message":"hi"}\n',
    ),
  ),
  widgetPath: const ['CheckoutPage', 'Text'],
  currentRoute: '/checkout',
  logScrubbers: const [c.LogScrubber.email],
);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('quoit-outbox-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('config', () {
    test('endpoint: HTTPS, or HTTP for local development only', () {
      expect(parseEndpoint('https://ingest.example.com'), isNotNull);
      expect(parseEndpoint('https://ingest.example.com/base/'), isNotNull);
      for (final local in [
        'http://localhost:8787',
        'http://127.0.0.1:8787',
        'http://10.0.2.2:8787',
      ]) {
        expect(parseEndpoint(local), isNotNull, reason: local);
      }
      for (final bad in [
        'http://ingest.example.com',
        'ingest.example.com',
        'ftp://x.dev',
        'https://x.dev/?a=1',
        'https://user:pw@x.dev',
        '',
      ]) {
        expect(parseEndpoint(bad), isNull, reason: bad);
      }
    });

    test('email rule matches the generated contract parser exactly', () {
      const addresses = [
        'ada@example.com',
        'a.b+tag@sub.example.co',
        "o'brien@example.ie",
        'a..b@example.com',
        '.a@example.com',
        'a.@example.com',
        'a@example',
        'a@-example.com',
        'a@exa_mple.com',
        'user@example.c',
        'üser@example.com',
        'a@b.co',
      ];
      for (final email in addresses) {
        bool parserAccepts;
        try {
          c.IdentifiedReporter.fromJson({
            'kind': 'identified',
            'install_id': '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
            'user_id': 'u',
            'email': email,
          });
          parserAccepts = true;
        } on c.ContractViolation {
          parserAccepts = false;
        }
        expect(validReporter('u', email), parserAccepts, reason: email);
      }
    });

    test('release builds never allow plain HTTP, not even to local hosts', () {
      for (final local in ['http://localhost:8787', 'http://10.0.2.2:8787']) {
        expect(parseEndpoint(local, allowLocalHttp: false), isNull);
      }
      expect(
        parseEndpoint('https://ingest.example.com', allowLocalHttp: false),
        isNotNull,
      );
    });

    test('identified reporter must fit the contract', () {
      expect(validReporter('u-42', 'ada@example.com'), isTrue);
      expect(validReporter('u-42', null), isTrue);
      expect(validReporter('  ', null), isFalse);
      expect(validReporter('x' * 129, null), isFalse);
      expect(validReporter('u', 'not-an-email'), isFalse);
      expect(validReporter('u', 'a..b@example.com'), isFalse);
    });

    test('sdkVersion matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: $sdkVersion\n'));
    });
  });

  group('buildManifest', () {
    test("carries the SDK's own failures when there were any (ADR-0015)", () {
      Map<String, Object?> build(c.SdkHealthV1? health) =>
          jsonDecode(
                utf8.decode(
                  buildManifest(
                    reportId: '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
                    createdAt: DateTime.utc(2026, 11, 8),
                    reporter: (
                      installId: '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
                      userId: null,
                      email: null,
                    ),
                    app: const AppInfo(
                      appId: 'a',
                      version: '1',
                      buildNumber: '1',
                    ),
                    device: const DeviceDetails(model: 'm', osVersion: 'o'),
                    source: InstallSource.unknown,
                    facts: (
                      platform: c.Platform.ios,
                      locale: 'en',
                      widthPx: 100,
                      heightPx: 100,
                      pixelRatio: 2,
                      buildMode: c.BuildMode.release,
                      dartVersion: '3',
                    ),
                    draft: _draft(
                      screenshot: false,
                      shapes: false,
                      sdkHealth: health,
                    ),
                    assets: const [],
                  ),
                ),
              )
              as Map<String, Object?>;
      expect(build(null), isNot(contains('sdk_health')));
      const health = c.SdkHealthV1(
        failures: [
          c.SdkFailure(
            operation: 'config.refresh',
            errorClass: c.SdkErrorClass.io,
            count: 2,
          ),
        ],
      );
      final m = build(health);
      expect(m['sdk_health'], health.toJson());
      expect(
        c.ReportManifestV1.fromJson(m).sdkHealth?.toJson(),
        health.toJson(),
      );
    });

    test('hostile platform and host values still produce a valid manifest', () {
      final bytes = buildManifest(
        reportId: '01928f3e-7b1a-7c3d-9e4f-5a6b7c8d9e0f',
        createdAt: DateTime.utc(2026, 10, 7),
        reporter: (
          installId: '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
          userId: 'u' * 500,
          email: null,
        ),
        app: AppInfo(appId: '', version: 'v' * 100, buildNumber: '😀' * 40),
        device: DeviceDetails(model: '  ', osVersion: 'o' * 400),
        source: InstallSource.unknown,
        facts: (
          platform: c.Platform.macos,
          locale: '',
          widthPx: 0,
          heightPx: double.nan,
          pixelRatio: 20,
          buildMode: c.BuildMode.debug,
          dartVersion: '${'9' * 100} (beta)',
        ),
        draft: _draft(screenshot: false, shapes: false),
        assets: const [],
      );
      final m = c.ReportManifestV1.fromJson(jsonDecode(utf8.decode(bytes)));
      expect(m.build.appId, 'unknown');
      expect(m.build.dartVersion.length, 64);
      expect(m.device.screen.widthPx, 1);
      expect(m.device.screen.pixelRatio, 8);
      expect(m.device.locale, 'und');
      expect(m.build.channel, isNull);
    });
  });

  group('Outbox', () {
    late _Capture transport;
    late Outbox outbox;
    setUp(() async {
      transport = _Capture();
      outbox = await Outbox.open(dir: tmp, transport: transport);
    });
    tearDown(() => outbox.dispose());

    Future<String> enqueue(ReportDraft draft) => outbox.enqueue(
      draft,
      identity: (userId: 'u-42', email: 'ada@example.com'),
      app: const AppInfo(
        appId: 'shop.app',
        version: '2.3.0',
        buildNumber: '230',
      ),
      device: const DeviceDetails(model: 'Pixel 9', osVersion: 'Android 16'),
      source: InstallSource.googlePlay,
      facts: _facts,
    );

    test(
      'a full report: every asset uploaded, manifest valid end to end',
      () async {
        await enqueue(_draft());
        await outbox.uploader.drain();

        final m = c.ReportManifestV1.fromJson(
          jsonDecode(utf8.decode(transport.manifest!)),
        );
        final reporter = m.reporter as c.IdentifiedReporter;
        expect(reporter.installId, outbox.installId);
        expect(reporter.email, 'ada@example.com');
        expect(m.build.channel, 'google_play');
        expect(m.build.dartVersion, '3.9.0');
        expect(m.device.orientation, c.Orientation.portrait);
        expect(m.currentRoute, '/checkout');
        expect(m.redaction.logScrubbers, [c.LogScrubber.email]);
        expect(m.assets.map((a) => a.kind).toSet(), {
          c.AssetKind.screenshot,
          c.AssetKind.annotations,
          c.AssetKind.logs,
        });

        final kinds = {for (final a in m.assets) a.kind: a};
        final annotations = kinds[c.AssetKind.annotations]!;
        expect(m.annotations!.assetId, annotations.assetId);
        expect(
          m.annotations!.canvasAssetId,
          kinds[c.AssetKind.screenshot]!.assetId,
        );
        expect(annotations.contentEncoding, c.ContentEncoding.gzip);
        final doc = c.AnnotationsDocumentV1.fromJson(
          jsonDecode(
            utf8.decode(gzip.decode(transport.uploads[annotations.assetId]!)),
          ),
        );
        expect(doc.shapes, hasLength(1));

        final logs = utf8.decode(
          gzip.decode(transport.uploads[kinds[c.AssetKind.logs]!.assetId]!),
        );
        for (final line in const LineSplitter().convert(logs)) {
          c.LogEntryV1.fromJson(jsonDecode(line));
        }
        expect(
          await ReportQueue(Directory('${tmp.path}/queue')).list(),
          isEmpty,
        );
      },
    );

    test(
      'without a screenshot there is no annotations asset or reference',
      () async {
        await enqueue(_draft(screenshot: false));
        await outbox.uploader.drain();
        final m = c.ReportManifestV1.fromJson(
          jsonDecode(utf8.decode(transport.manifest!)),
        );
        expect(m.annotations, isNull);
        expect(m.assets.map((a) => a.kind), [c.AssetKind.logs]);
      },
    );

    test('whenSent fires once the report is acknowledged, even if that '
        'happened before anyone waited', () async {
      final id = await enqueue(_draft(screenshot: false));
      var sent = 0;
      final stop = outbox.whenSent(id, () => sent++);
      await outbox.uploader.drain();
      expect(sent, 1);
      stop();
      // Already acknowledged: a later wait fires at once.
      var late = 0;
      outbox.whenSent(id, () => late++);
      expect(late, 1);
      // Stopped before the acknowledgement: never fires.
      final other = await enqueue(_draft(screenshot: false));
      var never = 0;
      outbox.whenSent(other, () => never++)();
      await outbox.uploader.drain();
      expect(never, 0);
    });

    test('the install id survives a restart', () async {
      final again = await Outbox.open(dir: tmp, transport: _Capture());
      expect(again.installId, outbox.installId);
      again.dispose();
    });

    test(
      'resume: no timer when the queue is empty, one when a report waits',
      () async {
        await outbox.resumeAfterStartup();
        expect(outbox.uploader.hasTimer, isFalse);

        final waiting = await Outbox.open(dir: tmp, transport: _NeverSent());
        await waiting.enqueue(
          _draft(),
          identity: (userId: null, email: null),
          app: AppInfo.unknown,
          device: DeviceDetails.unknown,
          source: InstallSource.unknown,
          facts: _facts,
        );
        await waiting.uploader.drain();
        waiting.dispose();

        final restarted = await Outbox.open(dir: tmp, transport: _Capture());
        await restarted.resumeAfterStartup();
        expect(restarted.uploader.hasTimer, isTrue);
        restarted.dispose();
        expect(restarted.uploader.hasTimer, isFalse);
      },
    );
  });
}

class _NeverSent extends _Capture {
  @override
  Future<Outcome<Map<String, UploadTarget>>> presign(
    String reportId,
    List<Map<String, Object?>> assets,
  ) async => const RetryLater('offline');
}
