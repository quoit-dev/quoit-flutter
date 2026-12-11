// Golden fixtures shared with packages/contracts (Zod). Both languages must
// accept every valid fixture and round-trip it unchanged, and reject every
// invalid one. This is the cross-language contract test (non-negotiable 6).
import 'dart:convert';
import 'dart:io';

import 'package:quoit_contracts/quoit_contracts.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

final String _fixtures = contractFixtures();

final _codecs = <String, Map<String, Object?> Function(Object? json)>{
  'ReportManifestV1': (j) => ReportManifestV1.fromJson(j).toJson(),
  'PresignRequestV1': (j) => PresignRequestV1.fromJson(j).toJson(),
  'PresignResponseV1': (j) => PresignResponseV1.fromJson(j).toJson(),
  'Problem': (j) => Problem.fromJson(j).toJson(),
  'AnnotationsDocumentV1': (j) => AnnotationsDocumentV1.fromJson(j).toJson(),
  'ReportAcceptedV1': (j) => ReportAcceptedV1.fromJson(j).toJson(),
  'VerificationPendingV1': (j) => VerificationPendingV1.fromJson(j).toJson(),
  'VerificationAnswerV1': (j) => VerificationAnswerV1.fromJson(j).toJson(),
  'ShorebirdFixesV1': (j) => ShorebirdFixesV1.fromJson(j).toJson(),
  'ShorebirdDeliveredV1': (j) => ShorebirdDeliveredV1.fromJson(j).toJson(),
  'LogEntryV1': (j) => LogEntryV1.fromJson(j).toJson(),
  'NetworkEntryV1': (j) => NetworkEntryV1.fromJson(j).toJson(),
  'SdkConfigV1': (j) => SdkConfigV1.fromJson(j).toJson(),
  'SdkDisabledEventV1': (j) => SdkDisabledEventV1.fromJson(j).toJson(),
};

List<(String, Object?)> _load(String type, String kind) {
  final dir = Directory('$_fixtures/$type/$kind');
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return [
    for (final f in files)
      (f.uri.pathSegments.last, jsonDecode(f.readAsStringSync())),
  ];
}

/// Deep equality where 3 == 3.0, matching JSON number semantics.
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _jsonEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

void main() {
  test('every fixture type has a Dart codec', () {
    final types = Directory(_fixtures)
        .listSync()
        .whereType<Directory>()
        .map((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last)
        .toSet();
    expect(types, _codecs.keys.toSet());
  });

  for (final MapEntry(key: type, value: codec) in _codecs.entries) {
    group(type, () {
      for (final (name, json) in _load(type, 'valid')) {
        test('accepts and round-trips $name', () {
          final out = codec(json);
          expect(
            _jsonEquals(jsonDecode(jsonEncode(out)), json),
            isTrue,
            reason: 'round-trip changed $name',
          );
        });
      }
      for (final (name, json) in _load(type, 'invalid')) {
        test('rejects $name', () {
          expect(() => codec(json), throwsA(isA<ContractViolation>()));
        });
      }
    });
  }

  test('responses ignore unknown fields so the server can add fields', () {
    final (_, json) = _load('PresignResponseV1', 'valid').first;
    final withExtra = {...(json! as Map<String, Object?>), 'added_later': true};
    final out = PresignResponseV1.fromJson(withExtra).toJson();
    expect(_jsonEquals(jsonDecode(jsonEncode(out)), json), isTrue);
  });

  test('violations carry a JSON path but never the offending value', () {
    final (_, json) = _load('ReportManifestV1', 'invalid').firstWhere(
      (e) => e.$1 == 'bad-email.json',
    );
    try {
      ReportManifestV1.fromJson(json);
      fail('expected ContractViolation');
    } on ContractViolation catch (e) {
      expect(e.path, r'$.reporter.email');
      expect(e.toString(), isNot(contains('not-an-email')));
    }
  });

  test('generated limits match the contract', () {
    expect(ContractLimits.maxManifestBytes, 64 * 1024);
    expect(ContractLimits.maxAssetsPerReport, 20);
  });
}
