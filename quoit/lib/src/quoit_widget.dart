import 'dart:async' as zones show runZoned;
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, Platform;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:quoit/src/annotate/blur.dart';
import 'package:quoit/src/annotate/shapes.dart';
import 'package:quoit/src/annotate/widget_path.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/buffers/log_hooks.dart';
import 'package:quoit/src/buffers/network_buffer.dart';
import 'package:quoit/src/buffers/network_capture.dart';
import 'package:quoit/src/buffers/tap_recorder.dart';
import 'package:quoit/src/capture/capture.dart';
import 'package:quoit/src/capture/host_stack.dart';
import 'package:quoit/src/config/remote_config.dart';
import 'package:quoit/src/diagnostics/disabled_note.dart';
import 'package:quoit/src/fix_installer.dart';
import 'package:quoit/src/options.dart';
import 'package:quoit/src/platform/current_platform.dart';
import 'package:quoit/src/platform/method_channel_platform.dart'
    show isOpenableUrl;
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/redaction/quoit_redaction.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit/src/redaction/report_redaction.dart';
import 'package:quoit/src/report/config.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/report/manifest.dart';
import 'package:quoit/src/reporter.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/setup_hint.dart';
import 'package:quoit/src/triggers/shake_policy.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/reporter.dart';
import 'package:quoit/src/ui/verification_card.dart';
import 'package:quoit/src/upload/outbox.dart';
import 'package:quoit/src/upload/uuid.dart';
import 'package:quoit/src/verify/thumbnail.dart';
import 'package:quoit/src/verify/verification.dart';
import 'package:quoit/src/version.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

final _projectKeyPattern = RegExp(r'^pk_(live|test|dev)_[A-Za-z0-9]{16,64}$');

/// Overrides the build mode used to resolve `QuoitShake.auto`. Tests only:
/// `flutter test` always runs in debug mode.
@visibleForTesting
@internal
bool? debugBuildModeIsDebugOverride;

bool get _isDebug => debugBuildModeIsDebugOverride ?? kDebugMode;

/// Replaces the clock the widget reads for time away from the app. Tests
/// only.
@visibleForTesting
@internal
DateTime Function()? debugQuoitNow;

DateTime _now() => debugQuoitNow?.call() ?? DateTime.now();

/// Replaces the remote config: no storage read, no network (ADR-0011).
/// Tests only; the SDK's own test suite sets it to [RemoteConfig.allowAll].
@visibleForTesting
@internal
RemoteConfig? debugQuoitRemoteConfig;

/// Replaces the on-device queue for finished drafts. Tests only.
@visibleForTesting
@internal
ReportSubmitter? quoitSubmitter;

/// Root widget of the Quoit SDK. Wrap your app with it:
///
/// ```dart
/// void main() => runApp(
///   Quoit(
///     projectKey: 'pk_live_...',
///     endpoint: 'https://ingest.example.com',
///     reporter: const QuoitReporter.guest(),
///     child: const MyApp(),
///   ),
/// );
/// ```
///
/// Guarantees:
/// * no network, timers or platform-channel traffic before the app's first
///   frame; the shake listener (if enabled) starts after it and is paused
///   while the app is in the background;
/// * nothing is captured, triggered or uploaded until the project's remote
///   config allows it. It is fetched after the first frame and cached on the
///   device, so a project switched off on the server stops the SDK in every
///   app within the config's lifetime; reports already saved are kept;
/// * an SDK failure is contained and never propagates to the host app;
/// * an invalid configuration disables the SDK instead of throwing.
class Quoit extends StatefulWidget {
  /// Creates the SDK root. [projectKey] is the public key of your project.
  const Quoit({
    required this.projectKey,
    required this.endpoint,
    required this.child,
    this.reporter = const QuoitReporter.guest(),
    this.options = const QuoitOptions(),
    this.fixInstaller,
    super.key,
  });

  /// Public project key (`pk_live_…`, `pk_test_…`). It can only create
  /// reports, so it is safe to ship in the app binary.
  final String projectKey;

  /// Base URL of the Quoit ingest API that receives reports, for example
  /// `https://ingest.example.com`. HTTPS is required, except for local
  /// development in debug and profile builds (`http://localhost:8787`, or
  /// `http://10.0.2.2:8787` from the Android emulator): a release build
  /// rejects `http://`. An unusable value disables the SDK (in debug, the
  /// console says why).
  ///
  /// Reports are saved on the device first and uploaded when possible, even
  /// after the app restarts. macOS apps need the
  /// `com.apple.security.network.client` entitlement.
  final String endpoint;

  /// Who is reporting from this install.
  final QuoitReporter reporter;

  /// SDK configuration.
  final QuoitOptions options;

  /// Installs fixes delivered as code push patches, so the tester can verify
  /// them (ADR-0014): `ShorebirdFixInstaller()` from the `quoit_shorebird`
  /// package. Without one, such fixes are not offered.
  final QuoitFixInstaller? fixInstaller;

  /// The host app.
  final Widget child;

  /// Runs [body] in a zone that records `print()` output for reports.
  ///
  /// Without it, reports carry `debugPrint` output and errors only. Wrap all
  /// of `main`, so that `WidgetsFlutterBinding.ensureInitialized()` and
  /// `runApp` run inside the zone (Flutter warns about a zone mismatch
  /// otherwise):
  ///
  /// ```dart
  /// void main() => Quoit.runZoned(() {
  ///   WidgetsFlutterBinding.ensureInitialized();
  ///   runApp(const Quoit(projectKey: '…', endpoint: '…', child: MyApp()));
  /// });
  /// ```
  ///
  /// It can sit inside or outside another zone such as `runZonedGuarded`.
  /// Every line still reaches the console unchanged. Lines are only recorded
  /// while the SDK is active, and are redacted on the device like all logs.
  /// `log()` from `dart:developer` cannot be captured: it goes to DevTools
  /// only. Loggers that write with `print` (such as `package:logger`'s
  /// default output, or Dio's `LogInterceptor`) are captured, also when
  /// `captureNetwork` is off: their header lines are redacted (credentials,
  /// cookies, tokens) like every log line.
  static R runZoned<R>(R Function() body) {
    LogHooks.instance.zoned = true;
    return zones.runZoned(
      body,
      zoneSpecification: const ZoneSpecification(print: LogHooks.zonePrint),
    );
  }

  /// Opens the bug reporter, as if the device had been shaken.
  ///
  /// Safe to call at any time, including when no [Quoit] is mounted or the
  /// SDK is disabled; in those cases it does nothing.
  static void show() =>
      guard('show', null, () => _QuoitState._current?._open());

  @override
  State<Quoit> createState() => _QuoitState();
}

class _QuoitState extends State<Quoit> with WidgetsBindingObserver {
  static _QuoitState? _current;

  /// Install source, fetched at most once per process.
  static Future<InstallSource>? _installSource;

  bool _active = false;
  bool _reporterOpen = false;

  /// A capture is in progress; triggers are ignored meanwhile.
  bool _capturing = false;

  /// The masked screenshot shown in the reporter. Owned by this state.
  Capture? _capture;

  final GlobalKey _stackKey = GlobalKey(debugLabel: 'quoit-host-stack');

  /// Shake resolved to on for this configuration (null: not decided yet).
  bool? _shakeWanted;

  // Cancelled in _stopShakes (via a local), which every teardown path calls.
  // ignore: cancel_subscriptions
  StreamSubscription<void>? _shakes;
  AppLifecycleListener? _lifecycle;

  /// Bumped on every reconfiguration so stale async work is ignored.
  int _generation = 0;

  /// The runtime this state registered its disable listener with.
  QuoitRuntime? _runtime;

  /// The validated endpoint while active.
  Uri? _endpoint;

  /// Remote config in force; null before the first one (inert).
  RemoteConfig? _remote;
  ConfigController? _configController;

  bool get _remoteEnabled => _remote?.enabled ?? false;

  /// The app's team switched it off (not a kill switch): a shake says so.
  bool get _paused =>
      (_remote?.paused ?? false) && !QuoitRuntime.instance.disabled;

  bool _pausedShown = false;
  Timer? _pausedTimer;

  /// The verification prompt shown, if any (ADR-0014).
  VerificationPrompt? _verification;

  /// The "Is this fixed?" question waits as a small pill while the tester
  /// tries the fix.
  bool _verificationMinimized = false;

  /// When the app last went to the background, for the recheck on resume.
  DateTime? _backgroundedAt;

  /// Its screenshot, decoded small. Owned here; disposed when it goes.
  ui.Image? _verificationThumbnail;

  /// What the shown prompt was found with: answers are saved there even if
  /// the SDK is reconfigured or switched off meanwhile.
  ({VerificationStore store, String installId, Uri endpoint})?
  _verificationContext;

  /// The check ran (or is running) for this configuration: once per launch.
  bool _verificationStarted = false;

  /// A check is in flight: a resume never starts a second one beside it.
  bool _verificationChecking = false;

  /// Bumped whenever verification stops being allowed: a check or answer in
  /// flight then sends nothing more.
  int _verificationToken = 0;

  /// The remote config settled for this launch (refreshed if due).
  bool _configSettled = false;

  /// Whether this launch already looked for a pending health note (ADR-0015).
  bool _healthNoteChecked = false;
  Timer? _healthNoteTimer;

  /// The SDK's private directory once known (config or outbox), so the health
  /// note needs no extra platform call (host-safety budget).
  Directory? _sdkDir;

  @override
  void initState() {
    super.initState();
    guard('init', null, () {
      WidgetsBinding.instance.addObserver(this);
      _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
      _runtime = QuoitRuntime.instance..addDisableListener(_onRuntimeDisabled);
      _configure();
    });
  }

  @override
  void didUpdateWidget(Quoit oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.options;
    final now = widget.options;
    // showButton needs only a rebuild; these need the shake decision redone.
    if (oldWidget.projectKey != widget.projectKey ||
        oldWidget.endpoint != widget.endpoint ||
        old.enabled != now.enabled ||
        old.shake != now.shake ||
        old.captureNetwork != now.captureNetwork) {
      guard('update', null, _configure);
      return; // a fresh start covers every other change
    }
    // Independent checks: one change in the same rebuild must not hide
    // another (an invalid reporter next to a new sensitivity).
    if (oldWidget.reporter != widget.reporter &&
        !_reporterValid(widget.reporter)) {
      // The reporter is read at Send time, so a valid change needs nothing;
      // an invalid one disables the SDK, as at start-up.
      guard('update', null, _configure);
      return;
    }
    if (old.verification != now.verification) {
      guard('update', null, () {
        if (_verificationAllowed) {
          _maybeStartVerification(_generation);
        } else {
          setState(_stopVerification);
        }
      });
    }
    if (old.shakeSensitivity != now.shakeSensitivity) {
      // The detector is set up when listening starts: listen again.
      guard('update', null, () {
        _stopShakes();
        _syncShakes();
      });
    }
  }

  /// At most the first 8 characters: a wrong value may be a pasted secret.
  static String _keyPrefix(String key) =>
      key.length <= 8 ? key : '${key.substring(0, 8)}…';

  static bool _reporterValid(QuoitReporter reporter) => switch (reporter) {
    IdentifiedQuoitReporter(:final userId, :final email) => validReporter(
      userId,
      email,
    ),
    GuestQuoitReporter() => true,
  };

  void _startLogs() {
    if (QuoitRuntime.instance.disabled) return;
    LogBuffer.instance.recording = true;
    LogHooks.instance.install();
    TapBuffer.instance.recording = true;
    TapRecorder.instance.install(_describeTap);
  }

  /// Taps go with the logs (the same remote switch).
  void _stopTaps() {
    TapRecorder.instance.uninstall();
    TapBuffer.instance
      ..recording = false
      ..clear();
  }

  /// What a press in the host app would tap; null for presses on the SDK's
  /// own UI (the button, the "Is this fixed?" card) or while it is open. One
  /// hit test serves both checks: this runs on every pointer down.
  PendingTap? _describeTap(Offset global) => contain('tap', null, () {
    if (_reporterOpen || _capturing) return null;
    final stack = _stackKey.currentContext?.findRenderObject();
    final hostElement = _hostElement();
    if (stack is! RenderHostStack || hostElement == null) return null;
    final host = stack.host;
    if (host == null || !stack.attached || !host.hasSize) return null;
    final result = BoxHitTestResult();
    stack.hitTest(result, position: stack.globalToLocal(global));
    RenderObject? top;
    for (final entry in result.path) {
      if (entry.target case final RenderObject hit) {
        top = hit;
        break;
      }
    }
    var onHost = false;
    for (var r = top; r != null && !identical(r, stack); r = r.parent) {
      if (identical(r, host)) {
        onHost = true;
        break;
      }
    }
    if (!onHost || top == null) return null;
    return prepareTap(
      hostElement,
      host,
      top,
      maskSelectors: widget.options.maskSelectors,
    );
  });

  /// Unhooks and stops recording; captured entries are dropped.
  void _stopLogs() {
    LogHooks.instance.uninstall();
    _stopTaps();
    LogBuffer.instance
      ..recording = false
      ..clear();
    _stopNetwork();
  }

  void _stopNetwork() {
    NetworkCapture.instance.uninstall();
    NetworkBuffer.instance
      ..recording = false
      ..clear();
  }

  /// Opt-in. Installed while configuring, before the first frame, so clients
  /// the app creates while starting are captured too. This only assigns a
  /// global: no network, timer or platform-channel use.
  void _startNetwork() {
    if (!widget.options.captureNetwork || QuoitRuntime.instance.disabled) {
      return;
    }
    NetworkBuffer.instance.recording = true;
    NetworkCapture.instance.install();
  }

  /// Opened after the first frame; null until then or if there is no
  /// private storage on this platform.
  Future<Outbox?>? _outbox;

  void _closeOutbox() {
    final pending = _outbox;
    _outbox = null;
    pending?.then((o) => o?.dispose(), onError: (Object _) {}).ignore();
  }

  Future<Outbox?> _openOutbox(Uri endpoint, Set<String> uploadHosts) async {
    final path = await QuoitPlatform.instance.supportDirectory();
    if (path == null) return null;
    _sdkDir = Directory(path);
    final outbox = await Outbox.open(
      dir: Directory(path),
      transport: Outbox.httpTransport(
        endpoint,
        widget.projectKey,
        uploadHosts: uploadHosts,
      ),
      onError: QuoitRuntime.instance.recordFailure,
    );
    await outbox.resumeAfterStartup();
    return outbox;
  }

  /// Circuit breaker tripped: release the sensor and hide the UI now.
  void _onRuntimeDisabled() => contain('disabled', null, () {
    _stopShakes();
    _stopLogs();
    _closeOutbox();
    _stopVerification();
    _generation++; // abandons a capture in flight
    // The layer (card, button) goes now, not on the next unrelated rebuild.
    if (mounted) {
      final phase = SchedulerBinding.instance.schedulerPhase;
      if (phase == SchedulerPhase.idle ||
          phase == SchedulerPhase.postFrameCallbacks) {
        setState(() {});
      } else {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
    }
    if (mounted && _reporterOpen) _close();
    // Last, and contained on its own: nothing here may keep the teardown
    // above from running (security review M1).
    contain('health.note', null, _keepDisabledNote);
  });

  /// Whether the settled config lets the SDK send its own diagnostics
  /// (ADR-0015): known, enabled (not killed, not a blocked version), not
  /// opted out, and not stale, so a newer kill switch is never bypassed.
  bool get _diagnosticsAllowed {
    final remote = _remote;
    return remote != null &&
        remote.enabled &&
        remote.diagnostics &&
        !(_configController?.stale ?? false);
  }

  /// The circuit breaker turned the SDK off: keep a note, and send it after
  /// the start-up delay if the app is still running (ADR-0015). Not for kill
  /// switches, and not before a config allowed diagnostics this run.
  void _keepDisabledNote() {
    final runtime = QuoitRuntime.instance;
    if (!runtime.disabledByFailures || !_diagnosticsAllowed) return;
    final health = runtime.healthSnapshot();
    final dir = _sdkDir;
    if (health == null || dir == null) return;
    final event = c.SdkDisabledEventV1(
      eventId: Uuids().v4(),
      sdkVersion: sdkVersion,
      platform: currentPlatform(),
      buildMode: _buildModeNow(),
      reason: c.SdkDisabledReason.failures,
      health: health,
    );
    unawaited(
      DisabledNoteStore(dir)
          .write(event, projectKey: widget.projectKey)
          .then((_) => _scheduleNoteSend(dir)),
    );
  }

  /// Once per launch, after the config settled: sends a pending note after
  /// the start-up delay, or removes it when the project opted out or this
  /// version is switched off. No timer and no request without a note.
  Future<void> _maybeSendHealthNote(int generation) =>
      guardAsync('health.check', null, () async {
        final dir = _sdkDir ?? (await _outbox)?.dir;
        if (_healthNoteChecked || dir == null) return;
        if (!mounted || generation != _generation || _remote == null) return;
        _healthNoteChecked = true;
        final store = DisabledNoteStore(dir);
        if (!_diagnosticsAllowed) return store.delete();
        if (!await store.pendingFor(widget.projectKey)) return;
        if (!mounted || generation != _generation) return;
        _scheduleNoteSend(dir);
      });

  void _scheduleNoteSend(Directory dir) {
    final endpoint = _endpoint;
    if (!mounted || endpoint == null) return;
    _healthNoteTimer?.cancel();
    _healthNoteTimer = Timer(
      startupUploadDelay,
      () => unawaited(_sendNote(dir, endpoint)),
    );
  }

  /// Contained by hand rather than guarded: it must also run after the
  /// breaker turned the SDK off, the case the note exists for (ADR-0015).
  Future<void> _sendNote(Directory dir, Uri endpoint) async {
    try {
      if (!mounted || !_diagnosticsAllowed) return;
      final transport = Outbox.httpTransport(endpoint, widget.projectKey);
      try {
        await DisabledNoteStore(
          dir,
        ).sendPending(widget.projectKey, transport.sendHealthNote);
      } finally {
        transport.close();
      }
    } on Object {
      // Diagnostics are never worth harming the app.
    }
  }

  void _configure() {
    _generation++;
    _healthNoteTimer?.cancel();
    _stopShakes();
    _stopLogs();
    _closeOutbox();
    _shakeWanted = null;
    _active = false;
    _stopVerification();
    _configSettled = false;
    _remote = null;
    _configController = null;
    _endpoint = null;
    if (!widget.options.enabled) return;
    if (!_projectKeyPattern.hasMatch(widget.projectKey)) {
      QuoitRuntime.instance.recordMisuse(
        'config',
        ArgumentError('invalid projectKey format'),
      );
      setupHint(
        'Off: projectKey "${_keyPrefix(widget.projectKey)}" '
        '(${widget.projectKey.length} characters) is not a project key. Copy '
        'it from the dashboard (Settings → Apps); keys start with pk_live_, '
        'pk_test_ or pk_dev_.',
      );
      return;
    }
    final endpoint = parseEndpoint(widget.endpoint);
    if (endpoint == null) {
      QuoitRuntime.instance.recordMisuse(
        'config',
        ArgumentError('invalid endpoint (HTTPS required)'),
      );
      setupHint(endpointHint(widget.endpoint));
      return;
    }
    if (widget.reporter case IdentifiedQuoitReporter(
      :final userId,
      :final email,
    ) when !validReporter(userId, email)) {
      QuoitRuntime.instance.recordMisuse(
        'config',
        ArgumentError('invalid reporter userId or email'),
      );
      setupHint(
        'Off: QuoitReporter.identified needs a userId of 1 to 128 '
        'characters and, if given, a valid email address.',
      );
      return;
    }
    _active = true;
    _current = this;
    _endpoint = endpoint;
    // Records into the in-memory buffer only; removed again if the remote
    // config does not allow network capture (or never arrives).
    contain('network.start', null, _startNetwork);
    // Never before the first frame. A post-frame callback, not a Timer or
    // scheduleTask: those leave pending timers that would fail host apps' own
    // widget tests.
    final generation = _generation;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || !_active) return;
      final override = debugQuoitRemoteConfig;
      if (override != null) {
        _applyRemote(override, generation);
        _configSettled = true;
        _maybeStartVerification(generation);
        unawaited(_maybeSendHealthNote(generation));
      } else {
        unawaited(_startRemote(generation));
      }
    });
  }

  /// Loads the cached remote config, applies it, then fetches if it is due.
  Future<void> _startRemote(int generation) =>
      guardAsync('config.start', null, () async {
        final endpoint = _endpoint;
        final path = await QuoitPlatform.instance.supportDirectory();
        if (!mounted || generation != _generation || endpoint == null) return;
        if (path == null) return _applyRemote(null, generation);
        _sdkDir = Directory(path);
        final key = widget.projectKey;
        final controller = _configController = ConfigController(
          dir: Directory(path),
          fetch: (etag) async {
            final transport = Outbox.httpTransport(endpoint, key);
            try {
              return await transport.fetchConfig(etag);
            } finally {
              transport.close();
            }
          },
        );
        final cached = await controller.loadCached();
        if (!mounted || generation != _generation) return;
        _applyRemote(cached, generation);
        await _refreshRemote(generation);
        if (!mounted || generation != _generation) return;
        if (_remote == null) {
          setupHint(
            'Waiting for the project config from $endpoint: the report '
            'button and shake stay off until the app can reach it (check the '
            'endpoint, the network, and that the project key belongs to '
            'it).',
          );
        }
        _configSettled = true;
        _maybeStartVerification(generation);
        unawaited(_maybeSendHealthNote(generation));
      });

  /// Fetches the remote config if due and applies it when it changed.
  Future<void> _refreshRemote(int generation) =>
      guardAsync('config.refresh', null, () async {
        final controller = _configController;
        if (controller == null || !controller.stale) return;
        final changed = await controller.refresh();
        if (!mounted || generation != _generation) return;
        if (changed || _remote == null) {
          _applyRemote(controller.current, generation);
        }
      });

  /// Starts or stops each part of the SDK as the remote config allows.
  void _applyRemote(RemoteConfig? config, int generation) =>
      contain('config.apply', null, () {
        final endpoint = _endpoint;
        if (!mounted || generation != _generation || endpoint == null) return;
        final previous = _remote;
        _remote = config;
        if (config == null || !config.enabled) {
          if (config != null && config.blocked) {
            setupHint(
              'Off: Quoit $sdkVersion has been switched off for every app '
              '(a problem in this release). Update the quoit package.',
            );
          } else if (config != null && (previous?.enabled ?? true)) {
            setupHint(
              'Off: this app is turned off in the dashboard (remote config), '
              'so nothing is captured or shown.',
            );
          }
          // Inert: nothing captured, triggered or uploaded. Queued reports
          // stay on disk and are sent once the project is enabled again.
          _stopShakes();
          _stopLogs();
          _closeOutbox();
          _shakeWanted = false;
          _stopVerification();
          if (_reporterOpen && !_submitting) _close();
          // Paused by the app's team (ADR-0011 amendment): only the shake
          // listener stays, to say so. Kill switches stay fully inert.
          if (config != null &&
              config.paused &&
              widget.options.shake != QuoitShake.off) {
            unawaited(_decideShake(generation));
          }
          setState(() {});
          return;
        }
        if (config.logs) {
          _startLogs();
        } else {
          LogHooks.instance.uninstall();
          LogBuffer.instance
            ..recording = false
            ..clear();
          _stopTaps();
        }
        if (config.network) {
          _startNetwork();
        } else {
          _stopNetwork();
        }
        final hostsChanged =
            previous == null ||
            !previous.enabled ||
            !setEquals(previous.uploadHosts, config.uploadHosts);
        if (quoitSubmitter == null && (_outbox == null || hostsChanged)) {
          _closeOutbox();
          final opening = _outbox = _openOutbox(endpoint, config.uploadHosts)
              .catchError((Object error) {
                QuoitRuntime.instance.recordFailure('outbox.open', error);
                return null;
              });
          // Abandoned if the configuration changed meanwhile.
          opening.then((o) {
            if (!identical(_outbox, opening)) o?.dispose();
          }).ignore();
        }
        if (!_verificationAllowed) {
          _stopVerification();
        } else {
          _maybeStartVerification(generation);
        }
        if (!config.shake || widget.options.shake == QuoitShake.off) {
          _shakeWanted = false;
          _stopShakes();
        } else if (_shakeWanted != true) {
          unawaited(_decideShake(generation));
        }
        setState(() {});
      });

  VerificationApi _verificationApi(Uri endpoint) =>
      HttpVerificationApi(Outbox.httpTransport(endpoint, widget.projectKey));

  /// Whether the remote config and the options allow verification now.
  bool get _verificationAllowed =>
      _active &&
      _remoteEnabled &&
      (_remote?.verification ?? false) &&
      widget.options.verification &&
      !QuoitRuntime.instance.disabled;

  /// Withdraws the card and abandons a check in flight (the kill switch, a
  /// config or option turning verification off, a reconfiguration).
  void _stopVerification() {
    _verificationToken++;
    _verificationStarted = false;
    // The abandoned check no longer counts as running.
    _verificationChecking = false;
    _verification = null;
    _verificationContext = null;
    _releaseThumbnail();
  }

  void _releaseThumbnail() {
    final image = _verificationThumbnail;
    _verificationThumbnail = null;
    // After the frame that stops drawing it.
    if (image != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) => image.dispose());
    }
  }

  /// Starts this launch's check once the config has settled (the cached copy
  /// refreshed if due), so a stale or killed copy never makes a request.
  void _maybeStartVerification(int generation) {
    if (!_configSettled || _verificationStarted || _outbox == null) return;
    if (!_verificationAllowed) return;
    _verificationStarted = true;
    _verificationChecking = true;
    unawaited(_checkVerification(generation, _verificationToken));
  }

  /// Back after [verificationAwayBeforeRecheck]: checks again, as on a
  /// launch, once the config refresh has settled. A prompt still shown is
  /// checked too: the fix may have been withdrawn, answered elsewhere,
  /// recorded as `no_answer` or replaced by a newer one meanwhile.
  void _recheckVerification(int generation) =>
      guard('verification.recheck', null, () {
        if (!mounted || generation != _generation) return;
        if (_verificationChecking) return;
        _verificationStarted = false;
        _maybeStartVerification(generation);
      });

  /// Asks whether a fix for one of this install's reports is waiting
  /// (ADR-0014): once per launch, and again on a resume after a long time
  /// away. After the first frame, the config refresh and the outbox, which
  /// holds the install id; nothing is sent unless this install reported
  /// recently.
  Future<void> _checkVerification(int generation, int token) => guardAsync(
    'verification.check',
    null,
    () async {
      try {
        await _findVerification(generation, token);
      } finally {
        if (token == _verificationToken) _verificationChecking = false;
      }
    },
  );

  Future<void> _findVerification(int generation, int token) async {
    bool current() =>
        mounted &&
        generation == _generation &&
        token == _verificationToken &&
        _verificationAllowed;
    final endpoint = _endpoint;
    final outbox = await _outbox;
    if (!current() || endpoint == null || outbox == null) return;
    final app = await QuoitPlatform.instance.appInfo();
    final lastReportAt = await outbox.lastAcknowledgedAt();
    if (!current()) return;
    final store = VerificationStore(outbox.dir);
    final api = _verificationApi(endpoint);
    VerificationPrompt? prompt;
    try {
      prompt = await checkForFix(
        store: store,
        api: api,
        installId: outbox.installId,
        lastReportAt: lastReportAt,
        buildNumber: app.buildNumber,
        canOpen: isOpenableUrl,
        installer: widget.fixInstaller,
        stillWanted: current,
      );
    } finally {
      api.close();
    }
    if (!current()) return;
    // A recheck while a prompt is shown: nothing waiting any more removes
    // it; the same prompt is kept as it is (a note being typed survives).
    final shown = _verification;
    if (shown != null) {
      if (prompt == null) {
        setState(() {
          _verification = null;
          _verificationContext = null;
          _verificationMinimized = false;
          _releaseThumbnail();
        });
        return;
      }
      if (prompt.fix.attemptId == shown.fix.attemptId &&
          prompt.runtimeType == shown.runtimeType) {
        return;
      }
    }
    if (prompt == null) return;
    ui.Image? thumbnail;
    if (prompt case AskFixedPrompt(:final fix, :final screenshot?)) {
      thumbnail = await decodeThumbnail(screenshot);
      // The encoded bytes are not kept.
      prompt = AskFixedPrompt(fix, null);
    }
    final minimized =
        prompt is AskFixedPrompt && await store.trying(prompt.fix.attemptId);
    if (!current()) {
      thumbnail?.dispose();
      return;
    }
    _releaseThumbnail();
    setState(() {
      _verification = prompt;
      _verificationMinimized = minimized;
      _verificationThumbnail = thumbnail;
      _verificationContext = (
        store: store,
        installId: outbox.installId,
        endpoint: endpoint,
      );
    });
  }

  /// The app's privacy policy, if it can be opened (https only).
  Uri? get _privacyPolicyUrl {
    final url = widget.options.privacyPolicyUrl;
    return url != null && isOpenableUrl(url) ? url : null;
  }

  void _openPrivacyPolicy() {
    final url = _privacyPolicyUrl;
    if (url == null) return;
    unawaited(
      guardAsync<bool>(
        'privacyPolicy',
        false,
        () => QuoitPlatform.instance.openUrl(url),
      ),
    );
  }

  /// Hides the prompt and runs [then] with what the check found it with.
  /// [then] gets a function telling whether the network may still be used:
  /// local bookkeeping (saving an answer) happens whatever comes meanwhile.
  void _settleVerification(
    String operation,
    Future<void> Function(
      VerificationPrompt prompt,
      ({VerificationStore store, String installId, Uri endpoint}) context,
      bool Function() mayUseNetwork,
    )
    then,
  ) => guard(operation, null, () {
    final prompt = _verification;
    final context = _verificationContext;
    final token = _verificationToken;
    if (prompt == null || context == null) return;
    setState(() {
      _verification = null;
      _verificationContext = null;
      _verificationMinimized = false;
      _releaseThumbnail();
    });
    unawaited(
      guardAsync(
        operation,
        null,
        () => then(
          prompt,
          context,
          () => mounted && token == _verificationToken && _verificationAllowed,
        ),
      ),
    );
  });

  /// "Later" (and "OK" on the restart prompt): hidden until the next launch,
  /// or until the tester comes back after [verificationAwayBeforeRecheck].
  /// Nothing is stored: the check runs once per launch.
  void _verificationLater() =>
      _settleVerification('verification.later', (_, _, _) async {});

  /// "Try it first": the question shrinks to a pill so the tester can use
  /// the app, and stays a pill on later launches until they answer.
  void _verificationTryFirst() => guard('verification.try', null, () {
    final prompt = _verification;
    final context = _verificationContext;
    if (prompt is! AskFixedPrompt || context == null) return;
    setState(() => _verificationMinimized = true);
    unawaited(
      guardAsync(
        'verification.try',
        null,
        () => context.store.markTrying(prompt.fix.attemptId),
      ),
    );
  });

  void _verificationExpand() => guard(
    'verification.expand',
    null,
    () => setState(() => _verificationMinimized = false),
  );

  void _verificationOpenBuild() => _settleVerification('verification.open', (
    prompt,
    context,
    mayUseNetwork,
  ) async {
    if (prompt is! InstallBuildPrompt || !mayUseNetwork()) return;
    // Not offered again while the tester installs it, if it opened.
    if (await QuoitPlatform.instance.openUrl(prompt.url)) {
      await context.store.snooze(
        prompt.fix.attemptId,
        'install',
        DateTime.now().add(const Duration(hours: 12)),
      );
    }
  });

  /// Installs the code push patch with the fix, then asks for a restart.
  void _verificationInstallFix() => _settleVerification(
    'verification.install',
    (prompt, context, mayUseNetwork) async {
      final installer = widget.fixInstaller;
      if (prompt is! InstallFixPrompt || installer == null) return;
      if (!mayUseNetwork()) return;
      bool installed;
      try {
        installed = await installer.install(prompt.track);
      } on Object {
        installed =
            false; // the app's installer failed: offered again next launch
      }
      if (!installed || !mounted || !mayUseNetwork()) return;
      setState(() {
        _verification = RestartPrompt(prompt.fix);
        _verificationContext = context;
      });
    },
  );

  void _verificationAnswer({
    required bool fixed,
    String? note,
  }) => _settleVerification('verification.answer', (
    prompt,
    context,
    mayUseNetwork,
  ) async {
    final rules = mergeRedaction(widget.options.redaction, _remote?.redaction);
    // Redacted on the device before it is kept or sent (non-negotiable
    // 3), then cut to the contract's limit (redaction can lengthen it).
    final redacted = limitNote(
      note == null || note.trim().isEmpty ? null : Redactor(rules).text(note),
    );
    await context.store.saveAnswer(
      VerificationAnswer(
        attemptId: prompt.fix.attemptId,
        fixed: fixed,
        note: redacted,
      ),
      DateTime.now(),
    );
    if (!mayUseNetwork()) return; // kept on disk: sent on a later launch
    final api = _verificationApi(context.endpoint);
    try {
      await flushAnswer(
        store: context.store,
        api: api,
        installId: context.installId,
        closeAfterSend: true,
      );
    } finally {
      api.close();
    }
  });

  Future<void> _decideShake(int generation) =>
      guardAsync('shake.decide', null, () async {
        if (!mounted || generation != _generation || !_active) return;
        final platform = QuoitPlatform.instance;
        if (!platform.supportsShake) {
          _shakeWanted = false;
          return;
        }
        final mode = widget.options.shake;
        var source = InstallSource.unknown;
        if (shakeNeedsInstallSource(mode, isDebug: _isDebug)) {
          source = await (_installSource ??= platform.installSource());
        }
        if (!mounted || generation != _generation) return;
        _shakeWanted = resolveShake(mode, isDebug: _isDebug, source: source);
        _syncShakes();
      });

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// Listens to shakes exactly when wanted, active and in the foreground.
  void _syncShakes() {
    final want =
        _active &&
        ((_remoteEnabled && (_remote?.shake ?? false)) || _paused) &&
        (_shakeWanted ?? false) &&
        _foreground &&
        !QuoitRuntime.instance.disabled;
    if (want && _shakes == null) {
      final tuning = shakeTuning(widget.options.shakeSensitivity);
      _shakes = QuoitPlatform.instance
          .shakes(
            thresholdG: tuning.thresholdG,
            requiredPeaks: tuning.requiredPeaks,
          )
          .listen((_) {
            // Checked outside guard(): once the SDK is disabled, guard()
            // skips its body, and the sensor must still be released.
            if (QuoitRuntime.instance.disabled) {
              try {
                _stopShakes();
              } on Object {
                // Never let teardown reach the host app.
              }
              return;
            }
            guard('shake', null, _open);
          });
    } else if (!want) {
      _stopShakes();
    }
  }

  void _stopShakes() {
    final s = _shakes;
    _shakes = null;
    if (s != null) unawaited(s.cancel());
  }

  // Pauses the accelerometer in the background: an Android sensor listener
  // keeps running (and draining battery) otherwise.
  void _onLifecycle(AppLifecycleState state) => contain('lifecycle', null, () {
    _syncShakes();
    if (state == AppLifecycleState.hidden) _backgroundedAt ??= _now();
    if (state != AppLifecycleState.resumed) return;
    final away = _backgroundedAt;
    _backgroundedAt = null;
    if (!_active) return;
    _outbox?.then((o) => o?.drainNow()).ignore();
    final generation = _generation;
    // Back after a long time: check again, as on a launch ("Later"), but
    // only after the refresh, so a kill switch published meanwhile wins.
    final recheck =
        away != null &&
        _now().difference(away) >= verificationAwayBeforeRecheck;
    unawaited(
      _refreshRemote(generation).then((_) {
        if (recheck) _recheckVerification(generation);
      }),
    );
  });

  /// Logs, network and route as they were when the report was triggered.
  List<RawEntry> _frozenLogs = const [];
  List<RawExchange> _frozenNetwork = const [];
  String? _frozenRoute;
  String? _frozenScreen;

  /// Says reporting is paused; nothing is captured, kept or sent.
  void _showPaused() {
    _pausedTimer?.cancel();
    setState(() => _pausedShown = true);
    _pausedTimer = Timer(const Duration(seconds: 3), () {
      contain('paused.hide', null, () {
        if (mounted) setState(() => _pausedShown = false);
      });
    });
  }

  void _open() {
    if (!_active || !mounted || _reporterOpen || _capturing) return;
    if (QuoitRuntime.instance.disabled) return;
    if (!_remoteEnabled) {
      if (_paused) _showPaused();
      return;
    }
    _capturing = true;
    // Freeze first: lines logged while the tester annotates do not belong to
    // the bug.
    _frozenLogs = mergeByTime(
      LogBuffer.instance.freeze(),
      TapBuffer.instance.freeze(),
    );
    _frozenNetwork = NetworkBuffer.instance.freeze();
    _frozenRoute = LogBuffer.instance.currentRoute;
    // Capture between frames, so pixels and mask rects are the same frame.
    // show() may be called from a build or during layout: defer then.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      unawaited(_captureAndShow(_generation));
    } else {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => unawaited(_captureAndShow(_generation)),
      );
    }
  }

  Future<void> _captureAndShow(int generation) async {
    // Between frames, like the screenshot: a hit test during a build throws.
    _frozenScreen = _screenNow();
    Capture? capture;
    try {
      capture = await guardAsync<Capture?>('capture', null, () async {
        final stack = _stackKey.currentContext?.findRenderObject();
        final hostElement = _hostElement();
        if (stack is! RenderHostStack || stack.host == null) return null;
        if (hostElement == null || !(_remote?.screenshot ?? false)) return null;
        return captureMasked(
          stack: stack,
          hostElement: hostElement,
          selectors: widget.options.maskSelectors,
          devicePixelRatio: View.of(context).devicePixelRatio,
        );
      });
    } finally {
      _capturing = false;
    }
    if (!mounted || generation != _generation || !_active) {
      capture?.dispose();
      return;
    }
    // A failed capture still opens the reporter, without a screenshot.
    contain('open', null, () {
      _focusBeforeOpen = FocusManager.instance.primaryFocus;
      _setFrameworkHandlesBack(true);
      setState(() {
        _capture = capture;
        _reporterOpen = true;
      });
    });
  }

  /// Focus to give back to the host when the reporter closes.
  FocusNode? _focusBeforeOpen;

  /// Android only: at the host's root route the engine would otherwise handle
  /// system back itself (predictive back) and background the app without
  /// asking the framework. On close, restore from the host navigator's
  /// canPop(), which is what WidgetsApp reports; it cannot be read back.
  void _setFrameworkHandlesBack(bool value) {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      unawaited(
        SystemNavigator.setFrameworkHandlesBack(
          value,
        ).catchError((Object _) {}),
      );
    } on Object {
      // Best effort.
    }
  }

  bool _hostCanPop() {
    NavigatorState? navigator;
    void visit(Element e) {
      if (navigator != null) return;
      if (e is StatefulElement && e.state is NavigatorState) {
        navigator = e.state as NavigatorState;
        return;
      }
      e.visitChildElements(visit);
    }

    _hostElement()?.visitChildElements(visit);
    return navigator?.canPop() ?? false;
  }

  /// The app's screen on top (see `screenIndex`). A modal barrier has no
  /// screen, so a few points are tried: a bottom sheet leaves the middle of
  /// the window to its barrier.
  String? _screenNow() => contain('screen', null, () {
    final stack = _stackKey.currentContext?.findRenderObject();
    final host = _hostElement();
    final box = stack is RenderHostStack ? stack.host : null;
    if (box == null || host == null || !box.hasSize) return null;
    final size = box.size;
    for (final y in const [0.5, 0.85, 0.25, 0.95]) {
      final screen = locateAt(
        host,
        box,
        Offset(size.width / 2, size.height * y),
      ).screen;
      if (screen != null) return screen;
    }
    return null;
  });

  List<String>? _widgetPathAt(Offset point) => contain('widgetPath', null, () {
    final stack = _stackKey.currentContext?.findRenderObject();
    final host = _hostElement();
    if (stack is! RenderHostStack || stack.host == null || host == null) {
      return null;
    }
    return widgetPathAt(host, stack.host!, point);
  });

  /// The open reporter, for system back (it may ask before discarding).
  final _reporterKey = GlobalKey<ReporterScreenState>();

  /// Whether the report saved from the open reporter has been acknowledged.
  final _sent = ValueNotifier<bool>(false);

  /// Stops waiting for that acknowledgement (the reporter closed).
  void Function()? _stopWaitingForSent;

  /// A draft is being built and handed over; the reporter must stay open
  /// (until the save turns out slow: [_submitIsSlow]).
  bool _submitting = false;

  /// Identifies the latest save: a slow one from an earlier report must not
  /// clear [_submitting] for the current one when it finally ends.
  int _submitToken = 0;

  /// Turns the tester's input into a fully redacted draft and hands it over.
  Future<void> _submit(ReporterResult result) async {
    final token = ++_submitToken;
    _submitting = true;
    try {
      await _buildAndSubmit(result);
    } finally {
      if (token == _submitToken) _submitting = false;
    }
  }

  /// The save is taking long: let back close the reporter, as Cancel does.
  /// The save keeps running and still stores the report if it finishes.
  void _submitIsSlow() {
    _submitToken++;
    _submitting = false;
  }

  Future<void> _buildAndSubmit(ReporterResult result) async {
    final submission = _submitToken;
    final capture = _capture;
    // Snapshot before any await: a teardown mid-send clears these fields.
    final frozenLogs = _frozenLogs;
    final frozenNetwork = _frozenNetwork;
    final frozenRoute = _frozenRoute;
    final frozenScreen = _frozenScreen;
    final redaction = mergeRedaction(
      widget.options.redaction,
      _remote?.redaction,
    );
    final facts = _deviceFacts();
    final reporter = widget.reporter;
    final outboxFuture = _outbox;
    Uint8List? png;
    if (capture != null) {
      // Our own handle: the reporter can still be torn down (circuit breaker,
      // unmount) while this awaits, and that disposes the capture.
      final image = capture.image.clone();
      final blurRects = [
        for (final s in result.shapes)
          if (s is BlurAnnotation) s.rect,
      ];
      ui.Image? burned;
      try {
        // The tester's blur areas are burned in: the uploaded screenshot must
        // not contain what they chose to hide.
        final source = blurRects.isEmpty
            ? image
            : burned = await burnBlur(image, blurRects, capture.pixelRatio);
        final bytes = await source.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('PNG encoding failed');
        png = bytes.buffer.asUint8List();
      } finally {
        burned?.dispose();
        image.dispose();
      }
    }
    final size = capture?.logicalSize ?? Size.zero;
    final shapes = [
      if (capture != null)
        for (final s in result.shapes.take(maxShapes)) ?s.toContract(size),
    ];
    final firstBox = result.shapes.whereType<BoxAnnotation>().firstOrNull;
    final description = result.description.trim();
    // Check the limits the SDK itself could break (the server rejects an
    // invalid manifest and the report would be stuck on the device). Targeted
    // checks, not the generated parsers: those would add ~17 KB to the app.
    // Shapes are already clamped and validated by Shape.toContract.
    if (description.isEmpty || description.length > maxDescriptionLength) {
      throw StateError('description length outside contract');
    }
    if (shapes.length > maxShapes) throw StateError('too many shapes');

    // Redaction happens here, on the device, once per report, in a background
    // isolate: the worst case (100 requests with 32 KB bodies and 500 log
    // lines) took ~0.9 s on a fast Mac, which on the UI isolate would freeze
    // the host app.
    final redacted = await redactForReport(
      logs: frozenLogs,
      network: frozenNetwork,
      route: frozenRoute,
      rules: redaction,
    );
    final lines = redacted.logs;
    final network = redacted.network;
    final route = redacted.route;

    final draft = ReportDraft(
      description: description,
      screenshotPng: png,
      screenshotSize: capture?.logicalSize,
      shapes: shapes,
      maskedRegions: capture?.regions ?? const [],
      widgetPath: firstBox?.widgetPath,
      logsNdjson: lines.isEmpty ? null : utf8.encode('${lines.join('\n')}\n'),
      networkNdjson: network.isEmpty
          ? null
          : utf8.encode('${network.join('\n')}\n'),
      currentRoute: route == null || route.isEmpty ? null : route,
      screen: frozenScreen,
      // The SDK's own failures this run, unless the project opted out.
      sdkHealth: _diagnosticsAllowed
          ? QuoitRuntime.instance.healthSnapshot()
          : null,
      networkCapture: !widget.options.captureNetwork
          ? c.NetworkCaptureState.offInApp
          : (_remote?.network ?? false)
          ? c.NetworkCaptureState.on
          : c.NetworkCaptureState.offInProject,
      rulesVersion: redacted.rulesVersion,
      headersRedacted: redacted.headersRedacted,
      logScrubbers: redacted.scrubbers,
    );
    final override = quoitSubmitter;
    if (override != null) return override(draft);

    final outbox = await outboxFuture;
    if (outbox == null) throw const StorageUnavailableException();
    final platform = QuoitPlatform.instance;
    final reportId = await outbox.enqueue(
      draft,
      identity: switch (reporter) {
        IdentifiedQuoitReporter(:final userId, :final email) => (
          userId: userId.trim(),
          email: email,
        ),
        GuestQuoitReporter() => (userId: null, email: null),
      },
      app: await platform.appInfo(),
      device: await platform.deviceInfo(),
      source: await (_installSource ??= platform.installSource()),
      facts: facts,
    );
    // Only for the reporter still showing this submission.
    if (mounted && _reporterOpen && submission == _submitToken) {
      _stopWaitingForSent?.call();
      _stopWaitingForSent = outbox.whenSent(reportId, () {
        if (mounted) _sent.value = true;
      });
    }
  }

  static c.BuildMode _buildModeNow() => kReleaseMode
      ? c.BuildMode.release
      : kProfileMode
      ? c.BuildMode.profile
      : c.BuildMode.debug;

  DeviceFacts _deviceFacts() {
    final view = View.of(context);
    return (
      platform: currentPlatform(),
      locale: ui.PlatformDispatcher.instance.locale.toLanguageTag(),
      widthPx: view.physicalSize.width,
      heightPx: view.physicalSize.height,
      pixelRatio: view.devicePixelRatio,
      buildMode: _buildModeNow(),
      dartVersion: _dartVersion(),
    );
  }

  static String _dartVersion() {
    try {
      return Platform.version;
    } on Object {
      return 'unknown';
    }
  }

  /// The host app's element: the first child of the stack.
  Element? _hostElement() {
    Element? host;
    _stackKey.currentContext?.visitChildElements((child) => host ??= child);
    return host;
  }

  void _close() => contain('close', null, () {
    if (!mounted || !_reporterOpen) return;
    _stopWaitingForSent?.call();
    _stopWaitingForSent = null;
    _sent.value = false;
    final capture = _capture;
    setState(() {
      _reporterOpen = false;
      _capture = null;
    });
    _frozenLogs = const [];
    _frozenNetwork = const [];
    _frozenRoute = null;
    _frozenScreen = null;
    _setFrameworkHandlesBack(_hostCanPop());
    final previous = _focusBeforeOpen;
    _focusBeforeOpen = null;
    if (previous != null && previous.context != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (previous.context != null && previous.canRequestFocus) {
          previous.requestFocus();
        }
      });
    }
    // The image may still be painted this frame; release it afterwards.
    if (capture != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) => capture.dispose());
    }
  });

  /// System back closes the reporter instead of popping the host's route.
  /// This observer is registered before the host app's, so it is asked first.
  @override
  Future<bool> didPopRoute() async => contain('back', false, () {
    if (!_reporterOpen) return false;
    // Like Cancel and Escape, back does nothing while a draft is handed over,
    // and asks first when it would discard what the tester typed or drew.
    if (!_submitting) {
      final reporter = _reporterKey.currentState;
      if (reporter != null) {
        reporter.requestClose();
      } else {
        _close();
      }
    }
    return true;
  });

  @override
  void dispose() {
    // contain, not guard: teardown must run even after the SDK disabled itself.
    contain('dispose', null, () {
      _generation++;
      _stopWaitingForSent?.call();
      _sent.dispose();
      _stopShakes();
      _stopLogs();
      _closeOutbox();
      _healthNoteTimer?.cancel();
      _pausedTimer?.cancel();
      _lifecycle?.dispose();
      _runtime?.removeDisableListener(_onRuntimeDisabled);
      WidgetsBinding.instance.removeObserver(this);
      _capture?.dispose();
      _capture = null;
      _verificationThumbnail?.dispose();
      _verificationThumbnail = null;
    });
    if (identical(_current, this)) _current = null;
    super.dispose();
  }

  /// Fresh process-wide state for tests.
  @visibleForTesting
  static void resetForTest() => _installSource = null;

  // The host app always stays at index 0 of the same Stack, so opening the
  // reporter never remounts it (its navigation and state survive). The layer
  // exists only while something is shown; otherwise the cost is one element.
  @override
  Widget build(BuildContext context) {
    final showButton = widget.options.showButton && (_remote?.button ?? false);
    final verification = _capturing || !_verificationAllowed
        ? null
        : _verification;
    final notice = _pausedShown && _active && _paused
        ? quoitPausedNotice
        : null;
    final showLayer =
        _active &&
        !QuoitRuntime.instance.disabled &&
        ((_remoteEnabled &&
                (_reporterOpen || showButton || verification != null)) ||
            notice != null);
    // Non-directional, so no Directionality is needed above the host.
    return HostStack(
      key: _stackKey,
      children: [
        widget.child,
        if (showLayer)
          Positioned.fill(
            child: ReportLayer(
              reporterOpen: _reporterOpen,
              reporter: ReporterScreen(
                key: _reporterKey,
                sent: _sent,
                capture: _capture,
                onCancel: _close,
                onSubmit: _submit,
                onSlowSubmit: _submitIsSlow,
                widgetPathAt: _widgetPathAt,
                includesNetwork: widget.options.captureNetwork,
                brand: widget.options.theme,
                onPrivacyPolicy: _privacyPolicyUrl == null
                    ? null
                    : _openPrivacyPolicy,
              ),
              showButton: showButton,
              notice: notice,
              onOpen: Quoit.show,
              onClose: _close,
              verification: verification == null
                  ? null
                  : _verificationMinimized
                  ? VerificationPill(
                      onPressed: _verificationExpand,
                      brand: widget.options.theme,
                    )
                  : VerificationCard(
                      prompt: verification,
                      brand: widget.options.theme,
                      thumbnail: _verificationThumbnail,
                      onOpenBuild: _verificationOpenBuild,
                      onLater: _verificationLater,
                      onTryFirst: _verificationTryFirst,
                      onAnswer: _verificationAnswer,
                      onInstallFix: _verificationInstallFix,
                    ),
            ),
          ),
      ],
    );
  }
}

/// What a shake shows while the app's team has paused reporting.
@internal
const quoitPausedNotice = 'Reporting is paused for this app.';

/// The capture currently shown in the reporter. Tests only.
@visibleForTesting
@internal
Capture? debugQuoitCapture() => _QuoitState._current?._capture;

/// Clears process-wide SDK widget state. Tests only.
@visibleForTesting
@internal
void resetQuoitForTest() {
  _QuoitState.resetForTest();
  LogHooks.reset();
  TapRecorder.instance.uninstall();
  TapRecorder.reset();
  TapBuffer.instance
    ..recording = false
    ..clear();
  NetworkCapture.reset();
  NetworkBuffer.instance
    ..clear()
    ..recording = false;
  LogBuffer.instance
    ..clear()
    ..recording = false
    ..currentRoute = null;
}
