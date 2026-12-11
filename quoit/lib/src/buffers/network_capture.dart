import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:quoit/src/buffers/network_buffer.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/sdk_zone.dart';

/// Header the SDK sets on its own uploads; such requests are never captured.
@internal
const sdkTrafficHeader = 'x-quoit-sdk';

/// Installs and removes the capturing [HttpOverrides] (opt-in,
/// `QuoitOptions.captureNetwork`).
///
/// Chains to whatever overrides were global before (the host's proxy or
/// certificate setup keeps working) and wraps the clients they create. Only
/// clients created after installation are captured; overrides set with
/// `HttpOverrides.runZoned` take precedence and are not wrapped.
@internal
final class NetworkCapture {
  NetworkCapture._();

  /// The capture.
  static NetworkCapture instance = NetworkCapture._();

  /// A fresh instance. Tests only (via `resetQuoitForTest`).
  static void reset() => instance = NetworkCapture._();

  _CapturingOverrides? _installed;

  /// Whether capture is installed.
  bool get installed => _installed != null;

  /// Installs (idempotent).
  void install() {
    if (_installed != null) return;
    final overrides = _CapturingOverrides(HttpOverrides.current);
    HttpOverrides.global = overrides;
    _installed = overrides;
  }

  /// Restores the previous global overrides if ours is still installed; if
  /// the host replaced it since, theirs stays and ours stops recording.
  void uninstall() {
    final ours = _installed;
    if (ours == null) return;
    _installed = null;
    ours.active = false;
    if (identical(HttpOverrides.current, ours)) {
      HttpOverrides.global = ours.previous;
    }
  }
}

final class _CapturingOverrides extends HttpOverrides {
  _CapturingOverrides(this.previous);

  final HttpOverrides? previous;

  /// False once uninstalled: clients created before keep working, unrecorded.
  bool active = true;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner =
        previous?.createHttpClient(context) ?? super.createHttpClient(context);
    // The SDK's own uploads: never captured, not even failures.
    if (Zone.current[sdkZoneKey] == true) return inner;
    return _CapturingClient(inner, this);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      previous?.findProxyFromEnvironment(url, environment) ??
      super.findProxyFromEnvironment(url, environment);
}

void _safely(void Function() f) {
  try {
    f();
  } on Object {
    // Recording must never affect the host's request.
  }
}

/// Keeps host apps compiling when a Dart release adds a member to `HttpClient`,
/// `HttpClientRequest` or `HttpClientResponse`: a class with its own
/// `noSuchMethod` gets the missing members generated instead of a compile
/// error. AOT has no reflection to forward such a call to the wrapped object,
/// so calling one fails with a clear message until the SDK adds the member.
/// It also turns network capture off and records an SDK failure, so clients
/// the host creates afterwards are its own again; the remote kill switch or
/// `captureNetwork: false` covers clients created before.
mixin _NewInterfaceMembers {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final error = UnsupportedError(
      'Quoit network capture does not support this member yet. Turn off '
      'captureNetwork, or update quoit.',
    );
    try {
      NetworkCapture.instance.uninstall();
      QuoitRuntime.instance.recordFailure(
        'network.unsupported_member',
        error,
      );
    } on Object {
      // Never let the clean-up hide the real error.
    }
    throw error;
  }
}

final class _CapturingClient with _NewInterfaceMembers implements HttpClient {
  _CapturingClient(this._inner, this._owner);

  final HttpClient _inner;
  final _CapturingOverrides _owner;

  /// Wraps a request the inner client is opening. [fallback] is used only
  /// to record a request that failed before it existed.
  Future<HttpClientRequest> _wrap(
    String method,
    Uri Function() fallback,
    Future<HttpClientRequest> opening,
  ) async {
    if (!_owner.active) return opening;
    final started = Stopwatch()..start();
    final time = DateTime.now();
    final HttpClientRequest request;
    try {
      request = await opening;
    } on Object catch (error) {
      _safely(() {
        NetworkBuffer.instance.add(
          RawExchange(time, method, fallback())
            ..errorType = '${error.runtimeType}',
        );
      });
      rethrow;
    }
    // Wrapping must never turn a successful open into an error for the host.
    try {
      return _CapturingRequest(request, method, fallback, time, started);
    } on Object {
      return request;
    }
  }

  // Each method delegates to the same method of the inner client, so requests
  // are opened exactly as before (dart:io splits a query out of `path`, a
  // previous override's custom client keeps its behaviour).
  static Uri Function() _hostUri(String host, int port, String path) =>
      () => Uri(scheme: 'http', host: host, port: port).resolve(path);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _wrap(method, () => url, _inner.openUrl(method, url));
  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _wrap(
    method,
    _hostUri(host, port, path),
    _inner.open(method, host, port, path),
  );
  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      _wrap('GET', () => url, _inner.getUrl(url));
  @override
  Future<HttpClientRequest> postUrl(Uri url) =>
      _wrap('POST', () => url, _inner.postUrl(url));
  @override
  Future<HttpClientRequest> putUrl(Uri url) =>
      _wrap('PUT', () => url, _inner.putUrl(url));
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) =>
      _wrap('DELETE', () => url, _inner.deleteUrl(url));
  @override
  Future<HttpClientRequest> patchUrl(Uri url) =>
      _wrap('PATCH', () => url, _inner.patchUrl(url));
  @override
  Future<HttpClientRequest> headUrl(Uri url) =>
      _wrap('HEAD', () => url, _inner.headUrl(url));
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _wrap('GET', _hostUri(host, port, path), _inner.get(host, port, path));
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _wrap('POST', _hostUri(host, port, path), _inner.post(host, port, path));
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _wrap('PUT', _hostUri(host, port, path), _inner.put(host, port, path));
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => _wrap(
    'DELETE',
    _hostUri(host, port, path),
    _inner.delete(host, port, path),
  );
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => _wrap(
    'PATCH',
    _hostUri(host, port, path),
    _inner.patch(host, port, path),
  );
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _wrap('HEAD', _hostUri(host, port, path), _inner.head(host, port, path));

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool v) => _inner.autoUncompress = v;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? v) => _inner.connectionTimeout = v;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration v) => _inner.idleTimeout = v;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? v) => _inner.maxConnectionsPerHost = v;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? v) => _inner.userAgent = v;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials c) =>
      _inner.addCredentials(url, realm, c);
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials c,
  ) => _inner.addProxyCredentials(host, port, realm, c);
  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) => _inner.authenticate = f;
  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
    f,
  ) => _inner.authenticateProxy = f;
  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) => _inner.badCertificateCallback = callback;
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )?
    f,
  ) => _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set keyLog(void Function(String line)? callback) => _inner.keyLog = callback;
}

final class _CapturingRequest
    with _NewInterfaceMembers
    implements HttpClientRequest {
  // The URL and method as the inner client opened them, falling back to what
  // was asked for: a custom client (or a test mock) may report neither.
  _CapturingRequest(
    this._inner,
    String method,
    Uri Function() fallback,
    DateTime time,
    this._started,
  ) : _exchange = RawExchange(
        time,
        _inner.method.isEmpty ? method : _inner.method,
        _inner.uri.toString().isEmpty ? fallback() : _inner.uri,
      );

  final HttpClientRequest _inner;
  final RawExchange _exchange;
  final Stopwatch _started;

  void _body(List<int> data) => _safely(() => _exchange.request.addBody(data));

  @override
  void add(List<int> data) {
    _body(data);
    _inner.add(data);
  }

  @override
  void write(Object? object) {
    _body(encoding.encode('$object'));
    _inner.write(object);
  }

  @override
  void writeln([Object? object = '']) {
    _body(encoding.encode('$object\n'));
    _inner.writeln(object);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    // Iterate the host's iterable once: it may be a generator with effects.
    final items = objects.toList(growable: false);
    _body(encoding.encode(items.join(separator)));
    _inner.writeAll(items, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _body(encoding.encode(String.fromCharCode(charCode)));
    _inner.writeCharCode(charCode);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(
    stream.map((d) {
      _body(d);
      return d;
    }),
  );

  @override
  Future<HttpClientResponse> close() async {
    final own = _inner.headers.value(sdkTrafficHeader) != null;
    if (!own) {
      _safely(() {
        _inner.headers.forEach((name, values) {
          for (final v in values) {
            _exchange.request.headers.add((name, v));
          }
        });
        _exchange.request.contentType = _inner.headers.contentType?.toString();
        NetworkBuffer.instance.add(_exchange);
      });
    }
    try {
      final response = await _inner.close();
      if (own) return response;
      _safely(() {
        _exchange
          ..status = response.statusCode
          ..duration = _started.elapsed;
        final half = _exchange.response = RawHttpMessage()
          ..contentType = response.headers.contentType?.toString();
        response.headers.forEach((name, values) {
          for (final v in values) {
            half.headers.add((name, v));
          }
        });
      });
      return _CapturingResponse(response, _exchange);
    } on Object catch (error) {
      if (!own) _safely(() => _exchange.errorType = '${error.runtimeType}');
      rethrow;
    }
  }

  @override
  Future<HttpClientResponse> get done => _inner.done;
  @override
  Future<void> flush() => _inner.flush();
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);
  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      _inner.abort(exception, stackTrace);
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  String get method => _inner.method;
  @override
  Uri get uri => _inner.uri;
  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding v) => _inner.encoding = v;
  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool v) => _inner.bufferOutput = v;
  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int v) => _inner.contentLength = v;
  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool v) => _inner.followRedirects = v;
  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int v) => _inner.maxRedirects = v;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool v) => _inner.persistentConnection = v;
}

final class _CapturingResponse extends Stream<List<int>>
    with _NewInterfaceMembers
    implements HttpClientResponse {
  _CapturingResponse(this._inner, this._exchange);

  final HttpClientResponse _inner;
  final RawExchange _exchange;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _inner.listen(
    (data) {
      _safely(() {
        _exchange.response?.addBody(data);
        NetworkBuffer.instance.trim();
      });
      onData?.call(data);
    },
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  X509Certificate? get certificate => _inner.certificate;
  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  int get contentLength => _inner.contentLength;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  Future<Socket> detachSocket() => _inner.detachSocket();
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) => _inner.redirect(method, url, followLoops);
  @override
  List<RedirectInfo> get redirects => _inner.redirects;
  @override
  int get statusCode => _inner.statusCode;
}
