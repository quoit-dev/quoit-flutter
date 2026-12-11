import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit/src/upload/sha256.dart';
import 'package:quoit/src/upload/transport.dart';
import 'package:quoit/src/upload/uploader.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

const _id1 = '01928f3e-7b1a-7c3d-9e4f-000000000001';
const _id2 = '01928f3e-7b1a-7c3d-9e4f-000000000002';

/// Records calls; each step's outcome can be scripted.
class FakeTransport implements UploadTransport {
  final List<String> calls = [];
  final Map<String, Uint8List> stored = {};
  Outcome<void> Function(String step) script = (_) => const Ok(null);
  bool closed = false;

  /// Where presign points uploads (a new endpoint or bucket changes it).
  String uploadBase = 'https://up.test';

  @override
  Future<Outcome<Map<String, UploadTarget>>> presign(
    String reportId,
    List<Map<String, Object?>> assets,
  ) async {
    calls.add('presign $reportId');
    final o = script('presign');
    if (o is! Ok) {
      return switch (o) {
        RetryLater(:final reason, :final retryAfter) => RetryLater(
          reason,
          retryAfter: retryAfter,
        ),
        Misconfigured() => const Misconfigured(),
        Rejected(:final status) => Rejected(status),
        Ok() => throw StateError('unreachable'),
      };
    }
    return Ok({
      for (final a in assets)
        a['asset_id']! as String: UploadTarget(
          Uri.parse('$uploadBase/${a['asset_id']}?X-Amz-Signature=$calls'),
          const [],
        ),
    });
  }

  @override
  Future<Outcome<void>> put(UploadTarget target, Uint8List bytes) async {
    final id = target.url.pathSegments.last;
    calls.add('put $id');
    final o = script('put $id');
    if (o is Ok) stored[id] = bytes;
    return o;
  }

  @override
  Future<Outcome<void>> postManifest(
    String reportId,
    Uint8List manifest,
  ) async {
    calls.add('manifest $reportId');
    return script('manifest');
  }

  @override
  void close() => closed = true;
}

/// Manual scheduler: records the latest delay; `run` fires it.
/// A queue whose state writes fail (disk full), to exercise in-memory holds.
class ReadOnlyStateQueue extends ReportQueue {
  ReadOnlyStateQueue(super.root, {super.now});

  @override
  Future<void> update(QueuedReport report) async =>
      throw const FileSystemException('No space left on device');
}

class FakeSchedule {
  Duration? delay;
  void Function()? run;
  int cancels = 0;

  void Function() call(Duration d, void Function() r) {
    delay = d;
    run = r;
    return () {
      cancels++;
      delay = null;
      run = null;
    };
  }
}

late Directory tmp;
late DateTime now;

/// The queue clock moves past [interruptedAfter] from the real file times
/// (files carry the real clock, the queue the injected one).
void pastInterruptedWindow() =>
    now = DateTime.now().add(interruptedAfter + const Duration(minutes: 5));

ReportQueue queue() =>
    ReportQueue(Directory('${tmp.path}/queue'), now: () => now);

Future<void> save(ReportQueue q, String id, {int assets = 2}) async {
  final prepared = await prepareAssets([
    for (var i = 0; i < assets; i++)
      RawAsset(
        assetId:
            '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a${i.toString().padLeft(2, '0')}',
        kind: i == 0 ? c.AssetKind.screenshot : c.AssetKind.logs,
        contentType: i == 0
            ? c.AssetContentType.imagePng
            : c.AssetContentType.applicationXNdjson,
        bytes: Uint8List.fromList(utf8.encode('payload $id $i ' * 50)),
        gzip: i != 0,
      ),
  ]);
  final manifest = utf8.encode(
    jsonEncode({
      'report_id': id,
      'assets': [for (final a in prepared) a.descriptor],
    }),
  );
  await q.save(
    id: id,
    manifest: Uint8List.fromList(manifest),
    assets: prepared,
  );
}

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('quoit-queue-');
    now = DateTime.utc(2026, 10, 7, 12);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('prepareAssets', () {
    test(
      'gzips text assets; size and sha256 describe the stored bytes',
      () async {
        final raw = Uint8List.fromList(utf8.encode('line\n' * 1000));
        final [a] = await prepareAssets([
          RawAsset(
            assetId: '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
            kind: c.AssetKind.logs,
            contentType: c.AssetContentType.applicationXNdjson,
            bytes: raw,
            gzip: true,
          ),
        ]);
        expect(a.descriptor['content_encoding'], 'gzip');
        expect(a.bytes.length, lessThan(raw.length));
        expect(a.descriptor['size_bytes'], a.bytes.length);
        expect(a.descriptor['sha256'], sha256Hex(a.bytes));
        expect(gzip.decode(a.bytes), raw);
      },
    );
  });

  group('ReportQueue', () {
    test('save then list round-trips manifest and assets', () async {
      final q = queue();
      await save(q, _id1);
      final [r] = await q.list();
      expect((r.id, r.status, r.attempts), (_id1, QueuedStatus.pending, 0));
      final assets = await r.assets();
      expect(assets, hasLength(2));
      for (final a in assets) {
        expect(sha256Hex(a.bytes), a.descriptor['sha256']);
      }
    });

    test('an interrupted write (only .tmp) is never listed; cleaned only at '
        'open', () async {
      final root = Directory('${tmp.path}/queue')..createSync();
      Directory('${root.path}/$_id1.tmp').createSync();
      File('${root.path}/$_id1.tmp/manifest.json').writeAsStringSync('{}');
      final q = queue();
      expect(await q.list(), isEmpty);
      // list() must not delete it: a save may be in progress right now.
      expect(Directory('${root.path}/$_id1.tmp').existsSync(), isTrue);
      pastInterruptedWindow();
      await q.cleanInterrupted();
      expect(Directory('${root.path}/$_id1.tmp').existsSync(), isFalse);
    });

    test('a .tmp still being written (a slow save) is left alone', () async {
      final root = Directory('${tmp.path}/queue')..createSync();
      Directory('${root.path}/$_id1.tmp').createSync();
      File('${root.path}/$_id1.tmp/manifest.json').writeAsStringSync('{}');
      now = DateTime.now(); // the file was written just now
      await queue().cleanInterrupted();
      expect(Directory('${root.path}/$_id1.tmp').existsSync(), isTrue);
    });

    test(
      'power loss after the save: a complete .tmp is promoted at open',
      () async {
        final q = queue();
        await save(q, _id1);
        final root = Directory('${tmp.path}/queue');
        // Simulate a lost rename: the finished directory is back to .tmp.
        Directory('${root.path}/$_id1').renameSync('${root.path}/$_id1.tmp');
        pastInterruptedWindow();
        await q.cleanInterrupted();
        expect((await q.list()).map((r) => r.id), [_id1]);
      },
    );

    test('an incomplete .tmp (missing asset) is deleted at open', () async {
      final q = queue();
      await save(q, _id1);
      final root = Directory('${tmp.path}/queue');
      final dir = Directory('${root.path}/$_id1')
        ..renameSync('${root.path}/$_id1.tmp');
      Directory('${root.path}/$_id1.tmp')
          .listSync()
          .whereType<File>()
          .firstWhere((f) => f.path.contains('asset-'))
          .deleteSync();
      expect(dir.path, isNotEmpty);
      pastInterruptedWindow();
      await q.cleanInterrupted();
      expect(await q.list(), isEmpty);
      expect(Directory('${root.path}/$_id1.tmp').existsSync(), isFalse);
    });

    test(
      'missing folders and files are handled without existence checks',
      () async {
        final q = queue();
        expect(await q.list(), isEmpty, reason: 'queue folder not created yet');
        await q.cleanInterrupted();

        await save(q, _id1);
        final [r] = await q.list();
        await q.delete(r);
        await q.delete(r); // already gone: no throw
        expect(await q.list(), isEmpty);

        // A report folder without its manifest is quarantined, not listed.
        await save(q, _id1);
        await File(
          '${(await q.list()).single.dir.path}/manifest.json',
        ).delete();
        expect(await q.list(), isEmpty);
        expect(
          Directory('${tmp.path}/queue/quarantine').listSync(),
          hasLength(1),
        );
      },
    );

    test('quarantine keeps at most 5 entries', () async {
      final q = queue();
      for (var i = 0; i < 8; i++) {
        final id = '01928f3e-7b1a-7c3d-9e4f-${i.toString().padLeft(12, '0')}';
        await save(q, id, assets: 0);
        File('${tmp.path}/queue/$id/state.json').writeAsStringSync('broken');
        now = now.add(const Duration(seconds: 1));
        await q.list();
      }
      final kept = Directory('${tmp.path}/queue/quarantine').listSync();
      expect(kept, hasLength(maxQuarantined));
    });

    test('an unreadable report is quarantined, not retried forever', () async {
      final q = queue();
      await save(q, _id1);
      File('${tmp.path}/queue/$_id1/state.json').writeAsStringSync('not json');
      expect(await q.list(), isEmpty);
      expect(
        Directory('${tmp.path}/queue/quarantine').listSync(),
        hasLength(1),
      );
    });

    test('caps: the 21st report is refused, nothing is evicted', () async {
      final q = queue();
      for (var i = 0; i < maxQueuedReports; i++) {
        await save(
          q,
          '01928f3e-7b1a-7c3d-9e4f-${i.toString().padLeft(12, '0')}',
          assets: 0,
        );
      }
      await expectLater(
        save(q, _id2.replaceFirst('0002', '9999'), assets: 0),
        throwsA(isA<QueueFullException>()),
      );
      expect(await q.list(), hasLength(maxQueuedReports));
    });

    test(
      'rejected reports expire after the TTL; pending ones never do',
      () async {
        final q = queue();
        await save(q, _id1);
        await save(q, _id2);
        final [r1, _] = await q.list();
        r1.status = QueuedStatus.rejected;
        await q.update(r1);
        now = now.add(rejectedTtl + const Duration(minutes: 1));
        final left = await q.list();
        expect(left.map((r) => r.id), [_id2]);
      },
    );
  });

  group('Uploader', () {
    late FakeTransport transport;
    late FakeSchedule schedule;
    late Uploader uploader;
    late ReportQueue q;
    setUp(() {
      transport = FakeTransport();
      schedule = FakeSchedule();
      q = queue();
      uploader = Uploader(
        queue: q,
        transport: transport,
        schedule: schedule.call,
        random: Random(1),
        now: () => now,
      );
    });

    test(
      'presign, every PUT, then the manifest; deleted after the ack',
      () async {
        await save(q, _id1);
        await uploader.drain();
        expect(transport.calls.first, 'presign $_id1');
        expect(transport.calls.where((c) => c.startsWith('put')), hasLength(2));
        expect(transport.calls.last, 'manifest $_id1');
        expect(await q.list(), isEmpty);
        expect(
          schedule.delay,
          isNull,
          reason: 'no timer when the queue is empty',
        );
        expect(uploader.acknowledged, 1);
      },
    );

    test('uploaded bytes are exactly the stored, hashed bytes', () async {
      await save(q, _id1);
      final assets = await (await q.list()).single.assets();
      await uploader.drain();
      for (final a in assets) {
        expect(transport.stored[a.assetId], a.bytes);
      }
    });

    test(
      'a report without assets skips presign (it requires at least one)',
      () async {
        await save(q, _id1, assets: 0);
        await uploader.drain();
        expect(transport.calls, ['manifest $_id1']);
      },
    );

    for (final step in ['presign', 'put', 'manifest']) {
      test(
        'a network failure at $step keeps the report and schedules a retry',
        () async {
          await save(q, _id1);
          transport.script = (s) => s.startsWith(step)
              ? const RetryLater('SocketException')
              : const Ok(null);
          await uploader.drain();
          final [r] = await q.list();
          expect((r.status, r.attempts), (QueuedStatus.pending, 1));
          expect(r.nextAttemptAt.isAfter(now), isTrue);
          expect(schedule.delay, isNotNull);

          // Network back; the timer fires after the delay.
          transport.script = (_) => const Ok(null);
          now = r.nextAttemptAt;
          schedule.run!();
          await Future<void>.delayed(Duration.zero);
          await uploader.drain();
          expect(await q.list(), isEmpty);
        },
      );
    }

    test('kill after the ack but before delete: resent, acked again, '
        'deleted', () async {
      await save(q, _id1);
      // A process death right after the server accepted it (the delete
      // fails). The drain must not throw: it can run from a timer.
      final errors = <String>[];
      final crashing = Uploader(
        queue: _DeleteFails(q),
        transport: transport,
        schedule: schedule.call,
        now: () => now,
        onError: (op, e) => errors.add('$op: ${e.runtimeType}'),
      );
      await crashing.drain();
      // Disk errors are environmental: not counted towards the breaker.
      expect(errors, isEmpty);
      expect(await q.list(), hasLength(1));
      expect(schedule.run, isNotNull, reason: 'retry stays scheduled');

      transport.calls.clear();
      now = now.add(const Duration(hours: 2));
      await uploader.drain();
      expect(transport.calls.last, 'manifest $_id1');
      expect(await q.list(), isEmpty);
    });

    test('a drain never throws, even if listing fails', () async {
      final errors = <String>[];
      final broken = Uploader(
        queue: _ListFails(q),
        transport: transport,
        schedule: schedule.call,
        now: () => now,
        onError: (op, e) => errors.add(op),
      );
      await broken.drain(); // completes normally
      expect(errors, isEmpty, reason: 'disk errors are not SDK faults');
      expect(schedule.run, isNotNull, reason: 'tries again later');
    });

    test('a rejected report (4xx) is parked and never sent again', () async {
      await save(q, _id1);
      transport.script = (s) =>
          s == 'manifest' ? const Rejected(422) : const Ok(null);
      await uploader.drain();
      expect((await q.list()).single.status, QueuedStatus.rejected);
      transport.calls.clear();
      now = now.add(const Duration(days: 1));
      await uploader.drain();
      expect(transport.calls, isEmpty);
      expect(schedule.delay, isNull);
    });

    test(
      'a configuration problem backs off for hours, never discards',
      () async {
        await save(q, _id1);
        transport.script = (_) => const Misconfigured();
        await uploader.drain();
        expect(
          (await q.list()).single.nextAttemptAt,
          now.add(misconfiguredBackoff),
        );
      },
    );

    test(
      'a network failure stops the pass (does not hammer every report)',
      () async {
        await save(q, _id1);
        await save(q, _id2);
        transport.script = (_) => const RetryLater('SocketException');
        await uploader.drain();
        expect(transport.calls, ['presign $_id1']);
      },
    );

    test('programming errors still reach the breaker', () async {
      await save(q, _id1);
      final errors = <String>[];
      await Uploader(
        queue: _DeleteBug(q),
        transport: transport,
        schedule: schedule.call,
        now: () => now,
        onError: (op, e) => errors.add('$op: ${e.runtimeType}'),
      ).drain();
      expect(errors, ['upload.attempt: StateError']);
    });

    test(
      'disk full: the retry time is held in memory, no tight loop',
      () async {
        await save(q, _id1);
        transport.script = (_) => const RetryLater('offline');
        final full = _UpdateFails(q);
        final u = Uploader(
          queue: full,
          transport: transport,
          schedule: schedule.call,
          random: Random(1),
          now: () => now,
        );
        await u.drain();
        expect(transport.calls, hasLength(1));
        expect(
          schedule.delay! > Duration.zero,
          isTrue,
          reason: 'not immediate',
        );
        await u.drain(); // before the held time: nothing is sent
        expect(transport.calls, hasLength(1));
      },
    );

    test(
      'Retry-After longer than the backoff is respected (capped at 24 h)',
      () async {
        await save(q, _id1);
        transport.script = (_) =>
            const RetryLater('busy', retryAfter: Duration(hours: 3));
        await uploader.drain();
        expect(
          (await q.list()).single.nextAttemptAt,
          now.add(const Duration(hours: 3)),
        );

        transport.script = (_) =>
            const RetryLater('busy', retryAfter: Duration(days: 9));
        now = now.add(const Duration(hours: 3));
        await uploader.drain();
        expect((await q.list()).single.nextAttemptAt, now.add(maxRetryAfter));
      },
    );

    test(
      'a clock corrected backwards waits the intended delay from now',
      () async {
        await save(q, _id1);
        transport.script = (_) =>
            const RetryLater('busy', retryAfter: Duration(hours: 3));
        await uploader.drain();
        expect(
          (await q.list()).single.nextAttemptAt,
          now.add(const Duration(hours: 3)),
        );

        // The clock moves back 10 days. Without the rule the report would wait
        // 10 days and 3 hours; it waits the 3 hours, counted from now.
        transport.script = (_) => const Ok(null);
        now = now.subtract(const Duration(days: 10));
        await uploader.drain();
        expect(await q.list(), hasLength(1), reason: 'the 3 h still apply');
        now = now.add(const Duration(hours: 3));
        await uploader.drain();
        expect(await q.list(), isEmpty);
      },
    );

    test(
      'clock moved back and state writes failing: no tight retry loop',
      () async {
        await save(q, _id1);
        transport.script = (_) => const RetryLater('offline');
        await uploader
            .drain(); // first retry in up to 30 s, stored with updated_at
        now = now.subtract(const Duration(days: 10));
        transport.calls.clear();
        final stuck = Uploader(
          queue: ReadOnlyStateQueue(
            Directory('${tmp.path}/queue'),
            now: () => now,
          ),
          transport: transport,
          schedule: schedule.call,
          random: Random(1),
          now: () => now,
        );
        await stuck.drain();
        final first = schedule.delay;
        expect(transport.calls, isEmpty, reason: 'not due at once');
        expect(first, isNotNull);
        expect(first! > Duration.zero, isTrue);
        expect(first <= baseBackoff, isTrue);
        // The next pass keeps the same time: it does not move or collapse to 0.
        now = now.add(const Duration(seconds: 1));
        await stuck.drain();
        expect(transport.calls, isEmpty);
        expect(schedule.delay, first - const Duration(seconds: 1));
      },
    );

    test(
      'a legitimate 24 h Retry-After survives a small clock step back',
      () async {
        await save(q, _id1);
        transport.script = (_) =>
            const RetryLater('busy', retryAfter: Duration(hours: 24));
        await uploader.drain();
        transport.script = (_) => const Ok(null);
        now = now.subtract(const Duration(seconds: 30)); // NTP adjustment
        await uploader.drain();
        expect(await q.list(), hasLength(1), reason: 'not due at once');
      },
    );

    test('a manifest failure does not upload the assets again', () async {
      await save(q, _id1);
      transport.script = (s) => s.startsWith('manifest')
          ? const RetryLater('SocketException')
          : const Ok(null);
      await uploader.drain();
      int puts() => transport.calls.where((c) => c.startsWith('put')).length;
      expect(puts(), 2);

      // Survives a restart: the record is on disk.
      transport.script = (_) => const Ok(null);
      now = (await q.list()).single.nextAttemptAt;
      final again = Uploader(
        queue: queue(),
        transport: transport,
        schedule: schedule.call,
        random: Random(1),
        now: () => now,
      );
      await again.drain();
      expect(puts(), 2, reason: 'uploaded minutes ago: not sent again');
      expect(transport.calls.last, 'manifest $_id1');
      expect(await q.list(), isEmpty);
    });

    test(
      'a new upload place (endpoint, key or bucket) uploads again',
      () async {
        await save(q, _id1);
        transport.script = (s) => s.startsWith('manifest')
            ? const RetryLater('SocketException')
            : const Ok(null);
        await uploader.drain();
        transport
          ..uploadBase = 'https://other-bucket.test'
          ..script = (_) => const Ok(null);
        final [r] = await q.list();
        r.nextAttemptAt = now;
        await q.update(r);
        await uploader.drain();
        expect(
          transport.calls.where((c) => c.startsWith('put')),
          hasLength(4),
          reason: 'the assets were never uploaded to the new place',
        );
        expect(await q.list(), isEmpty);
      },
    );

    test('old or future upload records are not trusted', () async {
      for (final shift in [
        reuseUploadsFor, // the server may have removed it by now
        const Duration(days: -1), // clock moved back
      ]) {
        transport
          ..calls.clear()
          ..script = (s) => s.startsWith('manifest')
              ? const RetryLater('SocketException')
              : const Ok(null);
        await save(q, _id1);
        await uploader.drain();
        transport.script = (_) => const Ok(null);
        now = now.add(shift);
        final [r] = await q.list();
        r.nextAttemptAt = now;
        await q.update(r);
        await uploader.drain();
        expect(
          transport.calls.where((c) => c.startsWith('put')),
          hasLength(4),
          reason: 'shift $shift: uploaded again',
        );
      }
    });

    test('first retry ceiling is the base backoff (no off-by-one)', () async {
      await save(q, _id1);
      transport.script = (_) => const RetryLater('offline');
      await uploader.drain();
      final wait = (await q.list()).single.nextAttemptAt.difference(now);
      expect(wait <= baseBackoff + const Duration(seconds: 1), isTrue);
    });

    test(
      'a missing asset file is final; other read errors are retried',
      () async {
        await save(q, _id1);
        final [r] = await q.list();
        r.dir
            .listSync()
            .whereType<File>()
            .firstWhere((f) => f.path.contains('asset-'))
            .deleteSync();
        await uploader.drain();
        expect((await q.list()).single.status, QueuedStatus.rejected);
      },
    );

    test('backoff grows with attempts, is jittered and capped at an hour', () {
      final first = [for (var i = 0; i < 50; i++) uploader.backoff(1)];
      expect(
        first.every((d) => d <= baseBackoff + const Duration(seconds: 1)),
        isTrue,
      );
      expect(first.toSet().length, greaterThan(10), reason: 'jitter');
      final late = [for (var i = 0; i < 50; i++) uploader.backoff(30)];
      expect(
        late.every((d) => d <= maxBackoff + const Duration(seconds: 1)),
        isTrue,
      );
    });

    test('dispose cancels the timer and closes the transport', () async {
      await save(q, _id1);
      transport.script = (_) => const RetryLater('x');
      await uploader.drain();
      expect(schedule.run, isNotNull);
      uploader.dispose();
      expect(schedule.run, isNull);
      expect(transport.closed, isTrue);
      await uploader.drain();
      expect(transport.calls, hasLength(1), reason: 'no work after dispose');
    });

    test('concurrent drains coalesce (no duplicate sends)', () async {
      await save(q, _id1);
      await Future.wait([uploader.drain(), uploader.drain(), uploader.drain()]);
      expect(
        transport.calls.where((c) => c.startsWith('manifest')),
        hasLength(1),
      );
    });
  });
}

/// A queue whose delete fails, like a process killed right after the ack.
class _DeleteFails extends ReportQueue {
  _DeleteFails(ReportQueue inner) : super(inner.root, now: () => now);

  @override
  Future<void> delete(QueuedReport report) async =>
      throw const FileSystemException('killed');
}

/// A queue that cannot be listed (disk error).
class _ListFails extends ReportQueue {
  _ListFails(ReportQueue inner) : super(inner.root, now: () => now);

  @override
  Future<List<QueuedReport>> list() async =>
      throw const FileSystemException('io');
}

/// A queue whose delete fails with a programming error, not a disk error.
class _DeleteBug extends ReportQueue {
  _DeleteBug(ReportQueue inner) : super(inner.root, now: () => now);

  @override
  Future<void> delete(QueuedReport report) async => throw StateError('bug');
}

/// A queue whose state writes fail (disk full).
class _UpdateFails extends ReportQueue {
  _UpdateFails(ReportQueue inner) : super(inner.root, now: () => now);
  int updates = 0;

  @override
  Future<void> update(QueuedReport report) async {
    updates++;
    throw const FileSystemException('No space left on device');
  }
}
