import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/diagnostics/operations.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Process-wide SDK state. Internal.
///
/// Holds the master enabled flag and a small record of internal failures.
/// After [maxFailures] internal errors the SDK disables itself for the rest
/// of the process: a local circuit breaker in front of the remote kill switch.
@internal
final class QuoitRuntime {
  QuoitRuntime._();

  /// The single runtime instance.
  static QuoitRuntime instance = QuoitRuntime._();

  /// Internal failures tolerated before the SDK disables itself.
  static const maxFailures = 5;

  bool _disabled = false;
  bool _disabledByFailures = false;
  final List<String> _failures = [];
  // For the SDK's own health (ADR-0015): counts per operation and error
  // class, in first-seen order, bounded.
  final Map<(String, c.SdkErrorClass), int> _counts = {};
  final List<void Function()> _onDisable = [];

  /// Calls [listener] once when the SDK disables itself, so resources such as
  /// sensors are released immediately rather than on the next event.
  void addDisableListener(void Function() listener) => _onDisable.add(listener);

  /// Removes a listener added with [addDisableListener].
  void removeDisableListener(void Function() listener) =>
      _onDisable.remove(listener);

  /// Whether the SDK has disabled itself or been disabled.
  bool get disabled => _disabled;

  /// Whether the circuit breaker turned the SDK off (repeated internal
  /// failures), as opposed to the app or a kill switch.
  bool get disabledByFailures => _disabledByFailures;

  /// Recent failures as `operation: ErrorType` (no messages: they may hold
  /// user data).
  List<String> get failures => List.unmodifiable(_failures);

  /// Disables the SDK for the rest of the process.
  void disable(String reason) {
    if (_disabled) return;
    _disabled = true;
    developer.log('Quoit disabled: $reason', name: 'quoit');
    for (final listener in List.of(_onDisable)) {
      try {
        listener();
      } on Object {
        // Releasing resources must never reach the host app.
      }
    }
  }

  /// Records a mistake in how the host app set the SDK up (an invalid key,
  /// endpoint or reporter): it counts toward the circuit breaker, but it is
  /// the app's input, not an SDK failure, so it never reaches diagnostics
  /// (ADR-0015).
  void recordMisuse(String operation, Object error) {
    _failures.add('$operation: ${error.runtimeType}');
    if (_failures.length > maxFailures * 2) _failures.removeAt(0);
    developer.log(
      'Quoit set-up error in $operation (${error.runtimeType})',
      name: 'quoit',
      level: 900,
    );
    if (_failures.length >= maxFailures) disable('too many set-up errors');
  }

  /// Records an internal failure; never throws.
  void recordFailure(String operation, Object error) {
    _failures.add('$operation: ${error.runtimeType}');
    if (_failures.length > maxFailures * 2) _failures.removeAt(0);
    developer.log(
      'Quoit internal error in $operation (${error.runtimeType})',
      name: 'quoit',
      level: 900,
    );
    final key = (metricOperation(operation), classifyError(error));
    if (_counts.containsKey(key) ||
        _counts.length < c.ContractLimits.maxSdkFailures) {
      _counts[key] = (_counts[key] ?? 0) + 1;
    }
    if (_failures.length >= maxFailures && !_disabled) {
      _disabledByFailures = true;
      disable('too many internal errors');
    }
  }

  /// This run's failures in the contract's form, most frequent first, or
  /// null when there were none (ADR-0015). Classes and counts only: never
  /// messages, stack traces or type names.
  c.SdkHealthV1? healthSnapshot() {
    if (_counts.isEmpty) return null;
    final entries = _counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return c.SdkHealthV1(
      failures: [
        for (final e in entries.take(c.ContractLimits.maxSdkFailures))
          c.SdkFailure(
            operation: e.key.$1,
            errorClass: e.key.$2,
            count: e.value.clamp(1, c.ContractLimits.maxSdkFailureCount),
          ),
      ],
    );
  }

  /// What kind of error this is, decided with `is` checks: obfuscation-safe,
  /// and never the type's name (it may be the host's).
  @visibleForTesting
  static c.SdkErrorClass classifyError(Object error) => switch (error) {
    // Before IOException: HttpException is one.
    HttpException() => c.SdkErrorClass.http,
    TimeoutException() => c.SdkErrorClass.timeout,
    IOException() => c.SdkErrorClass.io,
    PlatformException() || MissingPluginException() => c.SdkErrorClass.platform,
    FormatException() => c.SdkErrorClass.format,
    // Before ArgumentError: RangeError is one.
    RangeError() => c.SdkErrorClass.range,
    ArgumentError() => c.SdkErrorClass.argument,
    StateError() || ConcurrentModificationError() => c.SdkErrorClass.state,
    TypeError() => c.SdkErrorClass.type,
    UnsupportedError() => c.SdkErrorClass.unsupported,
    _ => c.SdkErrorClass.other,
  };

  /// Fresh state for tests.
  @visibleForTesting
  static void reset() => instance = QuoitRuntime._();
}

/// Runs [body] so that no SDK failure can reach the host app.
///
/// Every SDK entry point goes through here (non-negotiable 1). Returns
/// [fallback] if the SDK is disabled or [body] throws anything, including
/// [Error]s.
@internal
T guard<T>(String operation, T fallback, T Function() body) {
  final runtime = QuoitRuntime.instance;
  if (runtime.disabled) return fallback;
  try {
    return body();
  } on Object catch (error) {
    try {
      runtime.recordFailure(operation, error);
    } on Object {
      // Recording must never be the thing that breaks the host app.
    }
    return fallback;
  }
}

/// Runs [body] even when the SDK is disabled, containing any failure.
///
/// For teardown and resource release (dispose, stopping sensors, closing UI):
/// [guard] skips its body once the SDK is disabled, which would leak them.
@internal
T contain<T>(String operation, T fallback, T Function() body) {
  try {
    return body();
  } on Object catch (error) {
    try {
      QuoitRuntime.instance.recordFailure(operation, error);
    } on Object {
      // See guard().
    }
    return fallback;
  }
}

/// Async variant of [guard]. Also catches errors thrown after the first await.
@internal
Future<T> guardAsync<T>(
  String operation,
  T fallback,
  Future<T> Function() body,
) async {
  final runtime = QuoitRuntime.instance;
  if (runtime.disabled) return fallback;
  try {
    return await body();
  } on Object catch (error) {
    try {
      runtime.recordFailure(operation, error);
    } on Object {
      // See guard().
    }
    return fallback;
  }
}
