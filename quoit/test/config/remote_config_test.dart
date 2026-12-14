import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/fixtures.dart';

final _fixtures = '${contractFixtures()}/SdkConfigV1';

List<(String, Object?)> _load(String kind) => [
  for (final f
      in Directory('$_fixtures/$kind').listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
    (f.uri.pathSegments.last, jsonDecode(f.readAsStringSync())),
];

/// The full fixture without its minimum version (it is newer than this SDK).
Map<String, Object?> _valid() =>
    (jsonDecode(File('$_fixtures/valid/full.json').readAsStringSync())
          as Map<String, Object?>)
      ..remove('min_sdk_version');

void main() {
  group('RemoteConfig.parse agrees with the generated parser', () {
    for (final (name, json) in _load('valid')) {
      test('accepts $name', () {
        final generated = c.SdkConfigV1.fromJson(json);
        final ours = RemoteConfig.parse(json, running: '9.9.9');
        expect(ours.enabled, generated.enabled);
        expect(ours.ttl, Duration(seconds: generated.configTtlS));
        expect(ours.uploadHosts, generated.uploadHosts.toSet());
        expect(ours.shake, generated.triggers.shake);
        expect(ours.network, generated.capture.network);
        expect(ours.diagnostics, generated.sdkDiagnostics ?? true);
        expect(
          ours.blocked,
          generated.disabledSdkVersions?.contains('9.9.9') ?? false,
        );
        expect(
          ours.redaction.keys,
          generated.redaction?.keys.toSet() ?? <String>{},
        );
        expect(
          ours.redaction.headers,
          generated.redaction?.headers.toSet() ?? <String>{},
        );
      });
    }
    // Deliberately lenient where a bad entry must not cost the whole config
    // and its kill switch (ADR-0015): the entry is skipped instead.
    const skippedNotRejected = {
      'disabled-version-not-semver.json',
      'redaction-pattern.json',
      'redaction-too-many.json',
    };
    for (final (name, json) in _load('invalid')) {
      test('rejects $name', () {
        expect(
          () => c.SdkConfigV1.fromJson(json),
          throwsA(isA<c.ContractViolation>()),
        );
        if (skippedNotRejected.contains(name)) {
          expect(RemoteConfig.parse(json, running: '9.9.9').enabled, isTrue);
        } else {
          expect(() => RemoteConfig.parse(json), throwsFormatException);
        }
      });
    }
  });

  group("paused by the app's team (ADR-0011 amendment)", () {
    Map<String, Object?> off({bool shake = true}) => _valid()
      ..['enabled'] = false
      ..['triggers'] = {'shake': shake, 'button': true};

    test('is paused: switched off, shake trigger kept', () {
      final config = RemoteConfig.parse(off(), running: '9.9.9');
      expect(config.enabled, isFalse);
      expect(config.paused, isTrue);
    });

    test('an unknown key (no triggers) is not paused', () {
      expect(
        RemoteConfig.parse(off(shake: false), running: '9.9.9').paused,
        isFalse,
      );
    });

    test('a release switched off for everyone is not paused', () {
      final json = off()..['disabled_sdk_versions'] = ['9.9.9'];
      final config = RemoteConfig.parse(json, running: '9.9.9');
      expect(config.blocked, isTrue);
      expect(config.paused, isFalse);
    });

    test('a release older than the minimum is not paused', () {
      final json = off()..['min_sdk_version'] = '10.0.0';
      expect(RemoteConfig.parse(json, running: '9.9.9').paused, isFalse);
    });

    test('an enabled app is not paused', () {
      expect(RemoteConfig.parse(_valid(), running: '9.9.9').paused, isFalse);
    });
  });

  group('SDK self-diagnostics settings (ADR-0015)', () {
    test('diagnostics are on unless the project opts out', () {
      expect(RemoteConfig.parse(_valid()).diagnostics, isTrue);
      final off = {..._valid(), 'sdk_diagnostics': false};
      expect(RemoteConfig.parse(off).diagnostics, isFalse);
      // Anything but true is off, and never costs the config (and its kill
      // switch).
      final odd = RemoteConfig.parse({..._valid(), 'sdk_diagnostics': 'no'});
      expect((odd.enabled, odd.diagnostics), (true, false));
    });

    test('a version switched off for everyone behaves as switched off', () {
      final json = {
        ..._valid(),
        'disabled_sdk_versions': ['0.4.0', '1.0.0-beta.1'],
      };
      final blocked = RemoteConfig.parse(json, running: '0.4.0');
      expect((blocked.enabled, blocked.blocked), (false, true));
      final beta = RemoteConfig.parse(json, running: '1.0.0-beta.1');
      expect(beta.enabled, isFalse);
      final other = RemoteConfig.parse(json, running: '0.4.1');
      expect((other.enabled, other.blocked), (true, false));
    });

    test('bad block entries are skipped one by one, never the config', () {
      final json = {
        ..._valid(),
        'disabled_sdk_versions': [42, 'latest', null, '0.4.0'],
      };
      expect(RemoteConfig.parse(json, running: '0.4.0').blocked, isTrue);
      final notAList = {..._valid(), 'disabled_sdk_versions': 'all'};
      expect(RemoteConfig.parse(notAList, running: '0.4.0').enabled, isTrue);
    });
  });

  group('remote redaction names (ADR-0016)', () {
    test('reads the names, none when absent', () {
      expect(RemoteConfig.parse(_valid()).redaction.isEmpty, isTrue);
      final config = RemoteConfig.parse({
        ..._valid(),
        'redaction': const {
          'headers': ['X-Tenant-Secret'],
          'keys': ['iban', 'user.ssn'],
        },
      });
      expect(config.redaction.headers, {'X-Tenant-Secret'});
      expect(config.redaction.keys, {'iban', 'user.ssn'});
    });

    test(
      'skips bad names one by one, and keeps at most 50, never the config',
      () {
        final config = RemoteConfig.parse({
          ..._valid(),
          'redaction': {
            'headers': 'all',
            'keys': [
              '(.*)+',
              42,
              null,
              'iban',
              for (var i = 0; i < 60; i++) 'k$i',
            ],
          },
        });
        expect(config.enabled, isTrue);
        expect(config.redaction.headers, isEmpty);
        expect(config.redaction.keys, contains('iban'));
        expect(config.redaction.keys, isNot(contains('(.*)+')));
        expect(config.redaction.keys.length, lessThanOrEqualTo(50));
        final odd = RemoteConfig.parse({
          ..._valid(),
          'redaction': 'everything',
        });
        expect((odd.enabled, odd.redaction.isEmpty), (true, true));
      },
    );
  });

  test('ignores fields a newer server adds', () {
    final config = RemoteConfig.parse({..._valid(), 'sampling': 0.5});
    expect(config.enabled, isTrue);
  });

  test('a release older than min_sdk_version behaves as switched off', () {
    final json = {..._valid(), 'min_sdk_version': '1.2.0'};
    expect(RemoteConfig.parse(json, running: '1.1.9').enabled, isFalse);
    expect(RemoteConfig.parse(json, running: '1.2.0').enabled, isTrue);
    expect(RemoteConfig.parse(json, running: '1.10.0').enabled, isTrue);
  });

  test('olderThan compares numerically', () {
    expect(RemoteConfig.olderThan('0.9.0', '0.10.0'), isTrue);
    expect(RemoteConfig.olderThan('1.0.0', '1.0.0'), isFalse);
    expect(RemoteConfig.olderThan('2.0.0', '1.99.99'), isFalse);
  });

  group('ConfigController', () {
    late Directory dir;
    late DateTime now;
    late List<String?> etagsSent;
    late ConfigFetch Function() next;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('quoit_config_');
      now = DateTime.utc(2026, 10, 9, 12);
      etagsSent = [];
      next = () => ConfigBody(_valid(), '"v1"');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    ConfigController controller() => ConfigController(
      dir: dir,
      clock: () => now,
      fetch: (etag) async {
        etagsSent.add(etag);
        return next();
      },
    );

    test('nothing cached: inert until the first fetch', () async {
      final ctl = controller();
      expect(await ctl.loadCached(), isNull);
      expect(ctl.stale, isTrue);
      expect(await ctl.refresh(), isTrue);
      expect(ctl.current?.enabled, isTrue);
      expect(etagsSent, [null]);
    });

    test('the copy survives a restart and is used offline', () async {
      await controller().refresh();
      next = ConfigUnavailable.new;
      final restarted = controller();
      expect((await restarted.loadCached())?.enabled, isTrue);
      expect(restarted.stale, isFalse);
    });

    test('revalidates with the ETag once the TTL has passed', () async {
      final ctl = controller();
      await ctl.refresh();
      now = now.add(const Duration(days: 1));
      expect(ctl.stale, isTrue);
      next = ConfigNotModified.new;
      expect(await ctl.refresh(), isFalse);
      expect(etagsSent, [null, '"v1"']);
      expect(ctl.stale, isFalse, reason: '304 renews the copy');
    });

    test('a kill switch replaces the cached config', () async {
      final ctl = controller();
      await ctl.refresh();
      now = now.add(const Duration(days: 1));
      next = () => ConfigBody({..._valid(), 'enabled': false}, '"v2"');
      expect(await ctl.refresh(), isTrue);
      expect(ctl.current?.enabled, isFalse);
      final restarted = controller();
      expect((await restarted.loadCached())?.enabled, isFalse);
    });

    test('an invalid or missing response keeps the last good config', () async {
      final ctl = controller();
      await ctl.refresh();
      now = now.add(const Duration(days: 1));
      next = () => const ConfigBody({'schema_version': '1'}, '"bad"');
      expect(await ctl.refresh(), isFalse);
      expect(ctl.current?.enabled, isTrue);
      next = ConfigUnavailable.new;
      expect(await ctl.refresh(), isFalse);
      expect(ctl.current?.enabled, isTrue);
    });

    test('a clock moved back makes the copy due, not pinned', () async {
      final ctl = controller();
      await ctl.refresh();
      now = now.subtract(const Duration(hours: 1));
      expect(ctl.stale, isTrue);
    });

    test('a corrupt cache file counts as nothing cached', () async {
      File('${dir.path}/config.json').writeAsStringSync('{not json');
      expect(await controller().loadCached(), isNull);
    });
  });
}
