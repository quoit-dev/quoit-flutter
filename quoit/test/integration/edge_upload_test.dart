// End-to-end upload against a running edge (`pnpm dev:edge`):
//   QUOIT_EDGE_URL=http://localhost:8787 flutter test test/integration
// Skipped otherwise. Uses the real HTTP transport, queue and uploader; the
// dev upload sink verifies size, content type and SHA-256 of every upload.
@Tags(['edge'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/upload/outbox.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

final String? _edge = Platform.environment['QUOIT_EDGE_URL'];
const _key = 'pk_dev_acmeshop00000000';

ReportDraft _draft() => ReportDraft(
  description: 'End-to-end: checkout total is wrong',
  screenshotPng: Uint8List.fromList(List.generate(200000, (i) => i % 251)),
  shapes: const [
    c.ArrowShape(
      from: c.NormalizedPoint(x: 0.1, y: 0.1),
      to: c.NormalizedPoint(x: 0.5, y: 0.6),
      color: '#E53935FF',
      strokeWidth: 4,
    ),
  ],
  maskedRegions: const [
    c.MaskedRegion(
      rect: c.NormalizedRect(x: 0.2, y: 0.3, width: 0.4, height: 0.05),
      reason: c.MaskReason.obscureText,
    ),
  ],
  logsNdjson: Uint8List.fromList(
    utf8.encode(
      '{"kind":"log","ts":"2026-10-07T09:15:02.123456Z",'
      '"source":"debug_print","message":"user [redacted] opened checkout"}\n',
    ),
  ),
  currentRoute: '/checkout',
);

Future<void> _enqueue(Outbox o) => o.enqueue(
  _draft(),
  identity: (userId: null, email: null),
  app: const AppInfo(
    appId: 'dev.quoit.e2e',
    version: '1.0.0',
    buildNumber: '1',
  ),
  device: const DeviceDetails(model: 'Test Rig', osVersion: 'macOS 26'),
  source: InstallSource.developer,
  facts: (
    platform: c.Platform.macos,
    locale: 'en-US',
    widthPx: 1600,
    heightPx: 1200,
    pixelRatio: 2,
    buildMode: c.BuildMode.debug,
    dartVersion: Platform.version,
  ),
);

Future<Map<String, Object?>?> _stored(String reportId) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse('$_edge/_dev/reports/$reportId'));
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    return res.statusCode == 200
        ? jsonDecode(body) as Map<String, Object?>
        : null;
  } finally {
    client.close();
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('quoit-e2e-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test(
    'a report travels presign, PUT, manifest and arrives intact',
    () async {
      final outbox = await Outbox.open(
        dir: tmp,
        transport: Outbox.httpTransport(Uri.parse(_edge!), _key),
      );
      addTearDown(outbox.dispose);
      await _enqueue(outbox);
      final queue = ReportQueue(Directory('${tmp.path}/queue'));
      final id = (await queue.list()).single.id;

      await outbox.uploader.drain();

      expect(await queue.list(), isEmpty, reason: 'deleted only after the 202');
      final stored = (await _stored(id))!;
      final manifest = c.ReportManifestV1.fromJson(stored['manifest']);
      expect(manifest.reportId, id);
      expect(manifest.content.description, startsWith('End-to-end'));
      final uploads = (stored['uploads']! as List).cast<Map<String, Object?>>();
      expect(uploads, hasLength(manifest.assets.length));
      for (final a in manifest.assets) {
        final u = uploads.singleWhere(
          (u) => (u['key']! as String).endsWith(a.assetId),
        );
        expect(u['sha256'], a.sha256, reason: 'sink hashed the same bytes');
        expect(u['size'], a.sizeBytes);
      }
    },
    skip: _edge == null ? 'set QUOIT_EDGE_URL to run' : false,
  );

  test(
    'edge down, then up: the report waits on disk, then arrives',
    () async {
      // Nothing listens on port 9: every attempt fails like being offline.
      final offline = await Outbox.open(
        dir: tmp,
        transport: Outbox.httpTransport(Uri.parse('http://localhost:9'), _key),
      );
      await _enqueue(offline);
      await offline.uploader.drain();
      offline.dispose();
      final queue = ReportQueue(Directory('${tmp.path}/queue'));
      final [waiting] = await queue.list();
      expect(waiting.attempts, 1);

      // "Restart" with the edge reachable; the retry time is in the future, so
      // force it due, as the backoff timer would.
      waiting.nextAttemptAt = DateTime.now();
      await queue.update(waiting);
      final online = await Outbox.open(
        dir: tmp,
        transport: Outbox.httpTransport(Uri.parse(_edge!), _key),
      );
      addTearDown(online.dispose);
      await online.uploader.drain();

      expect(await queue.list(), isEmpty);
      expect(await _stored(waiting.id), isNotNull);
      expect(online.installId, offline.installId);
    },
    skip: _edge == null ? 'set QUOIT_EDGE_URL to run' : false,
  );
}
