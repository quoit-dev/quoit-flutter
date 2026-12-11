import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/runtime.dart';

/// [QuoitPlatform] over the `dev.quoit/*` channels.
@internal
final class MethodChannelQuoitPlatform implements QuoitPlatform {
  /// Creates the channel implementation. Constructing it sends nothing.
  MethodChannelQuoitPlatform({
    MethodChannel methods = const MethodChannel('dev.quoit/platform'),
    this.timeout = const Duration(seconds: 2),
    bool? isAndroid,
    bool? supportsShake,
  }) : _methods = methods,
       _isAndroid = isAndroid ?? _platformIsAndroid(),
       supportsShake = supportsShake ?? _platformHasAccelerometer();

  final MethodChannel _methods;
  final bool _isAndroid;

  static const _shakeChannel = 'dev.quoit/shake';

  @override
  final bool supportsShake;

  static bool _platformHasAccelerometer() {
    try {
      return Platform.isAndroid || Platform.isIOS;
    } on Object {
      return false;
    }
  }

  /// A hung native call must never block a report.
  final Duration timeout;

  static bool _platformIsAndroid() {
    try {
      return Platform.isAndroid;
    } on Object {
      return false; // e.g. web
    }
  }

  /// Invokes [method]; returns null on any failure (missing plugin, error,
  /// wrong type, timeout). Failures are recorded by type only.
  Future<T?> _call<T>(
    String method, {
    bool withTimeout = true,
    Object? arguments,
  }) async {
    try {
      final call = _methods.invokeMethod<Object?>(method, arguments);
      final value = await (withTimeout ? call.timeout(timeout) : call);
      return value is T ? value : null;
    } on MissingPluginException {
      return null; // unsupported platform or plain widget tests: not a failure
    } on TimeoutException {
      // Not an SDK fault, and common in host apps' widget tests, where the
      // fake clock outruns real channel replies: must not trip the breaker.
      return null;
    } on Object catch (error) {
      QuoitRuntime.instance.recordFailure('platform.$method', error);
      return null;
    }
  }

  static String? _string(Map<Object?, Object?> map, String key) {
    final value = map[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  @override
  Future<AppInfo> appInfo() async {
    final map = await _call<Map<Object?, Object?>>('appInfo');
    if (map == null) return AppInfo.unknown;
    return AppInfo(
      appId: _string(map, 'appId') ?? AppInfo.unknown.appId,
      version: _string(map, 'version') ?? AppInfo.unknown.version,
      buildNumber: _string(map, 'buildNumber') ?? AppInfo.unknown.buildNumber,
    );
  }

  @override
  Future<DeviceDetails> deviceInfo() async {
    final map = await _call<Map<Object?, Object?>>('deviceInfo');
    if (map == null) return DeviceDetails.unknown;
    return DeviceDetails(
      model: _string(map, 'model') ?? DeviceDetails.unknown.model,
      osVersion: _string(map, 'osVersion') ?? DeviceDetails.unknown.osVersion,
    );
  }

  @override
  Future<InstallSource> installSource() async {
    // A null result is meaningful (no installer), so distinguish failure by
    // calling directly instead of through the null-returning helper.
    try {
      final id = await _methods
          .invokeMethod<Object?>('installerId')
          .timeout(timeout);
      return InstallSource.fromInstallerId(
        id is String ? id : null,
        isAndroid: _isAndroid,
      );
    } on MissingPluginException {
      return InstallSource.unknown;
    } on TimeoutException {
      return InstallSource.unknown; // see _call
    } on Object catch (error) {
      QuoitRuntime.instance.recordFailure('platform.installerId', error);
      return InstallSource.unknown;
    }
  }

  /// No timeout: it runs right after the first frame, and a pending timeout
  /// timer would fail host apps' own widget tests ("pending timers"). It only
  /// returns a path; if it ever hung, only uploads would wait, never the UI.
  @override
  Future<String?> supportDirectory() =>
      _call<String>('supportDirectory', withTimeout: false);

  @override
  Future<bool> openUrl(Uri url) async {
    // Checked natively too: only https links ever leave the SDK.
    if (!isOpenableUrl(url)) return false;
    final opened = await _call<bool>(
      'openUrl',
      arguments: {'url': url.toString()},
    );
    return opened ?? false;
  }

  /// Shake events over the `dev.quoit/shake` event-channel protocol.
  ///
  /// Not `EventChannel.receiveBroadcastStream`: it sends a failed `listen`
  /// (including a missing plugin) to `FlutterError.reportError`, which would
  /// reach the host app's crash reporting. Here every failure is contained.
  @override
  Stream<void> shakes({double thresholdG = 2.7, int requiredPeaks = 2}) {
    final messenger = ServicesBinding.instance.defaultBinaryMessenger;
    const control = MethodChannel(_shakeChannel);
    final args = <String, Object>{
      'thresholdG': thresholdG,
      'requiredPeaks': requiredPeaks,
    };
    late final StreamController<void> controller;

    Future<void> invoke(String method) async {
      try {
        await control.invokeMethod<void>(method, args).timeout(timeout);
      } on MissingPluginException {
        // No native layer on this platform: the stream stays silent.
      } on Object catch (error) {
        QuoitRuntime.instance.recordFailure('platform.shake.$method', error);
      }
    }

    controller = StreamController<void>.broadcast(
      onListen: () {
        messenger.setMessageHandler(_shakeChannel, (data) async {
          if (data == null) {
            unawaited(controller.close());
            return null;
          }
          try {
            control.codec.decodeEnvelope(data);
            controller.add(null);
          } on Object catch (error) {
            QuoitRuntime.instance.recordFailure('platform.shake', error);
          }
          return null;
        });
        unawaited(invoke('listen'));
      },
      onCancel: () {
        messenger.setMessageHandler(_shakeChannel, null);
        unawaited(invoke('cancel'));
      },
    );
    return controller.stream;
  }
}

/// Whether the SDK may open [url]: https with a host, at most 500 characters
/// (the contract's limit for build links), no user info and no whitespace.
@internal
bool isOpenableUrl(Uri url) {
  final text = url.toString();
  return url.scheme == 'https' &&
      url.host.isNotEmpty &&
      url.userInfo.isEmpty &&
      text.length <= 500 &&
      !RegExp(r'\s').hasMatch(text);
}
