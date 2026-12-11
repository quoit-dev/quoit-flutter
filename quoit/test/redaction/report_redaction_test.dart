import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/buffers/network_buffer.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit/src/redaction/report_redaction.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

void main() {
  test('the background isolate redacts exactly like the direct path', () async {
    const rules = QuoitRedaction(keys: {'iban'});
    final logs = <RawEntry>[
      RawLog(DateTime.utc(2026), 'login password=hunter2 for ada@example.com'),
      RawNavigation(DateTime.utc(2026), c.NavigationAction.push, '/a', null),
    ];
    final network = [
      RawExchange(
          DateTime.utc(2026),
          'POST',
          Uri.parse('https://x.dev/p?token=t'),
        )
        ..request.headers.add(('authorization', 'Bearer abcdefghijkl'))
        ..request.contentType = 'application/json'
        ..request.addBody(utf8.encode('{"iban":"DE89","sku":"A"}'))
        ..status = 200,
    ];

    final viaIsolate = await redactForReport(
      logs: logs,
      network: network,
      route: '/cb#access_token=x',
      rules: rules,
    );

    final direct = Redactor(rules);
    expect(viaIsolate.logs, [
      for (final e in logs) jsonEncode(e.toContract(direct).toJson()),
    ]);
    expect(viaIsolate.network, [
      for (final e in network) jsonEncode(e.toContract(direct).toJson()),
    ]);
    expect(viaIsolate.route, direct.url('/cb#access_token=x'));
    expect(viaIsolate.headersRedacted, direct.headersRedacted);
    expect(viaIsolate.scrubbers.toSet(), direct.scrubbers);
    expect(viaIsolate.rulesVersion, 'builtin-4+custom');
    final all = '${viaIsolate.logs.join()}${viaIsolate.network.join()}';
    for (final secret in [
      'hunter2',
      'ada@example.com',
      'abcdefghijkl',
      'DE89',
    ]) {
      expect(all, isNot(contains(secret)), reason: secret);
    }
  });
}
