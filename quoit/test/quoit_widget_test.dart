import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/setup_hint.dart';

const _validKey = 'pk_test_abcdefghijklmnop';

void main() {
  setUp(QuoitRuntime.reset);

  testWidgets('renders the host app unchanged', (tester) async {
    await tester.pumpWidget(
      const Quoit(
        projectKey: _validKey,
        endpoint: 'http://localhost:8787',
        child: Text('host', textDirection: TextDirection.ltr),
      ),
    );
    expect(find.text('host'), findsOneWidget);
  });

  testWidgets('an invalid project key disables quietly, never throws', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Quoit(
        projectKey: 'not-a-key',
        endpoint: 'http://localhost:8787',
        child: Text('host', textDirection: TextDirection.ltr),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('host'), findsOneWidget);
    expect(QuoitRuntime.instance.failures.single, startsWith('config:'));
  });

  group('setup hints in debug builds', () {
    Future<List<String>> printed(WidgetTester tester, Widget app) async {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      try {
        await tester.pumpWidget(app);
      } finally {
        debugPrint = original;
      }
      return lines;
    }

    testWidgets('an invalid key says where to find the right one', (
      tester,
    ) async {
      final lines = await printed(
        tester,
        const Quoit(
          projectKey: 'not-a-key',
          endpoint: 'http://localhost:8787',
          child: SizedBox(),
        ),
      );
      expect(lines.single, startsWith('[Quoit] Off: projectKey'));
      expect(lines.single, contains('dashboard'));
    });

    testWidgets('a LAN address over http explains adb reverse', (
      tester,
    ) async {
      final lines = await printed(
        tester,
        const Quoit(
          projectKey: _validKey,
          endpoint: 'http://192.168.1.20:8787',
          child: SizedBox(),
        ),
      );
      expect(lines.single, contains('adb reverse tcp:8787 tcp:8787'));
    });

    testWidgets('a rejected value is never echoed in full', (tester) async {
      final lines = await printed(
        tester,
        const Quoit(
          projectKey: 'ghp_secretsecretsecretsecret',
          endpoint: 'http://localhost:8787',
          child: SizedBox(),
        ),
      );
      expect(lines.single, isNot(contains('secretsecret')));
      expect(lines.single, contains('ghp_secr'));
      expect(
        endpointHint('http://user:pass@ingest.example/?token=abc'),
        allOf(isNot(contains('pass')), isNot(contains('abc'))),
      );
    });

    test('each unusable endpoint gets its own reason', () {
      expect(endpointHint('ingest'), contains('is not a URL'));
      expect(endpointHint('https://h.example/?k=1'), contains('query'));
      expect(endpointHint('ftp://h.example'), contains('must use https'));
    });
  });

  testWidgets('show() is safe with no Quoit mounted', (tester) async {
    Quoit.show();
    expect(tester.takeException(), isNull);
  });

  testWidgets('show() is safe when disabled by options', (tester) async {
    await tester.pumpWidget(
      const Quoit(
        projectKey: _validKey,
        endpoint: 'http://localhost:8787',
        options: QuoitOptions(enabled: false),
        child: SizedBox(),
      ),
    );
    Quoit.show();
    expect(tester.takeException(), isNull);
    expect(QuoitRuntime.instance.failures, isEmpty);
  });

  test('reporter constructors are const and need no personal data', () {
    const guest = QuoitReporter.guest();
    const identified = QuoitReporter.identified(userId: 'u1');
    expect(guest, isNot(identified));
  });
}
