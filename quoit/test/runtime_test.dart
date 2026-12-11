import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/runtime.dart';

void main() {
  setUp(QuoitRuntime.reset);

  group('guard', () {
    test('returns the body result when nothing fails', () {
      expect(guard('op', 0, () => 42), 42);
    });

    test('contains exceptions and errors, returning the fallback', () {
      expect(guard('op', -1, () => throw StateError('boom')), -1);
      expect(guard('op', -1, () => throw const FormatException('x')), -1);
      expect(
        guard<int>('op', -1, () => throw UnsupportedError('x')),
        -1,
      );
      expect(QuoitRuntime.instance.failures, hasLength(3));
    });

    test('records operation and type only, never the message', () {
      guard('capture', null, () => throw StateError('user@example.com'));
      expect(QuoitRuntime.instance.failures.single, 'capture: StateError');
    });

    test('disables the SDK after repeated failures (circuit breaker)', () {
      for (var i = 0; i < QuoitRuntime.maxFailures; i++) {
        guard('op', null, () => throw Exception('x'));
      }
      expect(QuoitRuntime.instance.disabled, isTrue);
      var ran = false;
      guard('op', null, () => ran = true);
      expect(ran, isFalse, reason: 'disabled SDK must not run any code');
    });
  });

  group('guardAsync', () {
    test('contains errors thrown after an await', () async {
      final result = await guardAsync('op', 'fallback', () async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('late');
      });
      expect(result, 'fallback');
      expect(QuoitRuntime.instance.failures.single, 'op: StateError');
    });
  });
}
