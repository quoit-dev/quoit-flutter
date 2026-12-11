import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Chains the SDK in front of `debugPrint`, `FlutterError.onError` and
/// `PlatformDispatcher.onError`, and records `print()` in the zone of
/// `Quoit.runZoned` ([zonePrint]).
///
/// Each hook records into [LogBuffer] and then calls the previous handler
/// with the same arguments, returning its result: host behaviour (crash
/// reporting, error display) is unchanged. The hooks never print or throw.
@internal
final class LogHooks {
  LogHooks._();

  /// The hooks. Replaceable for tests.
  static LogHooks instance = LogHooks._();

  /// A fresh instance. Tests only (via `resetQuoitForTest`).
  static void reset() => instance = LogHooks._();

  bool _installed = false;

  // A hook left in place at uninstall because the host had wrapped it is
  // still in the host's chain: wrapping it again on the next install would
  // make the two call each other forever. Instead it is reused as is.
  bool _printInChain = false;
  bool _flutterErrorInChain = false;
  bool _platformErrorInChain = false;

  DebugPrintCallback? _previousPrint;
  FlutterExceptionHandler? _previousFlutterError;
  ErrorCallback? _previousPlatformError;

  // Zone value marking the print() calls our debugPrint hook causes when it
  // passes a message on (Flutter's default debugPrint ends in print(), also
  // later, from its throttling timer, which runs in the same zone). The hook
  // has already recorded those lines, so zonePrint skips them.
  static final Object _forwarding = Object();

  /// Set by `Quoit.runZoned`: debugPrint then marks what it passes on.
  bool zoned = false;

  late final DebugPrintCallback _print = _onPrint;
  late final FlutterExceptionHandler _flutterError = _onFlutterError;
  late final ErrorCallback _platformError = _onPlatformError;

  /// Whether the hooks are in place.
  bool get installed => _installed;

  /// Installs the hooks (idempotent).
  void install() {
    if (_installed) return;
    _installed = true;
    if (!_printInChain) {
      _previousPrint = debugPrint;
      debugPrint = _print;
    }
    if (!_flutterErrorInChain) {
      _previousFlutterError = FlutterError.onError;
      FlutterError.onError = _flutterError;
    }
    final dispatcher = PlatformDispatcher.instance;
    if (!_platformErrorInChain) {
      _previousPlatformError = dispatcher.onError;
      dispatcher.onError = _platformError;
    }
  }

  /// Restores each previous handler, but only where ours is still installed:
  /// if the host has replaced a hook since, theirs stays (and ours, if still
  /// in their chain, passes straight through because recording is off).
  void uninstall() {
    if (!_installed) return;
    _installed = false;
    _printInChain = !identical(debugPrint, _print);
    if (!_printInChain) debugPrint = _previousPrint ?? debugPrintThrottled;
    _flutterErrorInChain = !identical(FlutterError.onError, _flutterError);
    if (!_flutterErrorInChain) FlutterError.onError = _previousFlutterError;
    final dispatcher = PlatformDispatcher.instance;
    _platformErrorInChain = !identical(dispatcher.onError, _platformError);
    if (!_platformErrorInChain) dispatcher.onError = _previousPlatformError;
  }

  void _record(RawEntry Function() entry) {
    if (!_installed) return;
    try {
      LogBuffer.instance.add(entry());
    } on Object {
      // Recording must never affect the host.
    }
  }

  void _onPrint(String? message, {int? wrapWidth}) {
    if (message != null) _record(() => RawLog(DateTime.now(), message));
    final previous = _previousPrint ?? debugPrintThrottled;
    if (!zoned) return previous(message, wrapWidth: wrapWidth);
    runZoned(
      () => previous(message, wrapWidth: wrapWidth),
      zoneValues: {_forwarding: true},
    );
  }

  /// The `print` handler of `Quoit.runZoned`: records the line, unless our
  /// debugPrint hook already did, then prints it as the parent zone would.
  static void zonePrint(
    Zone self,
    ZoneDelegate parent,
    Zone zone,
    String line,
  ) {
    if (zone[_forwarding] != true) {
      instance._record(() => RawLog(DateTime.now(), line));
    }
    parent.print(zone, line);
  }

  void _onFlutterError(FlutterErrorDetails details) {
    _record(
      () => RawError(
        DateTime.now(),
        source: c.LogSource.flutterError,
        errorType: details.exception.runtimeType.toString(),
        message: _describe(details.exception),
        stack: details.stack?.toString(),
      ),
    );
    _previousFlutterError?.call(details);
  }

  bool _onPlatformError(Object error, StackTrace stack) {
    _record(
      () => RawError(
        DateTime.now(),
        source: c.LogSource.uncaught,
        errorType: error.runtimeType.toString(),
        message: _describe(error),
        stack: stack.toString(),
      ),
    );
    // Never swallow: the host decides (false = let the engine report it).
    return _previousPlatformError?.call(error, stack) ?? false;
  }

  static String _describe(Object error) {
    try {
      return error.toString();
    } on Object {
      return error.runtimeType.toString();
    }
  }
}
