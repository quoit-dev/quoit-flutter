// GENERATED CODE - DO NOT EDIT.
// Source: packages/contracts/src -> schema/quoit.v1.schema.json -> `pnpm contracts:gen`.
// Long regex literals cannot be wrapped, and generated validation chains are kept on one
// line for readable diffs.
// ignore_for_file: lines_longer_than_80_chars

import 'package:quoit_contracts/src/runtime.dart';

final _re0 = RegExp(
  r'^([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}|00000000-0000-0000-0000-000000000000|ffffffff-ffff-ffff-ffff-ffffffffffff)$',
);
final _re1 = RegExp(r'^#[0-9a-fA-F]{8}$');
final _re2 = RegExp(r'^[a-f0-9]{64}$');
final _re3 = RegExp(
  r'^(?:(?:\d\d[2468][048]|\d\d[13579][26]|\d\d0[48]|[02468][048]00|[13579][26]00)-02-29|\d{4}-(?:(?:0[13578]|1[02])-(?:0[1-9]|[12]\d|3[01])|(?:0[469]|11)-(?:0[1-9]|[12]\d|30)|(?:02)-(?:0[1-9]|1\d|2[0-8])))T(?:(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d+)?(?:Z|([+-](?:[01]\d|2[0-3]):[0-5]\d)))$',
);
final _re4 = RegExp(
  r"^(?:[A-Za-z0-9_'+\-]+\.)*[A-Za-z0-9_'+\-]*[A-Za-z0-9_+-]@(?:[A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}$",
);
final _re5 = RegExp(
  r'^([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-7[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12})$',
);
final _re6 = RegExp(r'^[A-Za-z_$][\w$]*(<[\w$<>, ?.]*>)?\??$');
final _re7 = RegExp(r'^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$');
final _re8 = RegExp(
  r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$',
);
final _re9 = RegExp(
  r'^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}(-[0-9A-Za-z.-]{1,20})?$',
);
final _re10 = RegExp(r'^[a-z][a-z0-9_.]*$');
final _re11 = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
final _re12 = RegExp(r'^[0-9A-Za-z.+_-]{1,100}$');
final _re13 = RegExp(
  r'^[^\u0000-\u001F\u007F-\u009F\u00AD\u061C\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]*$',
);
final _re14 = RegExp(r'^https:\/\/\S+$');

/// Contract-wide limits (from `x-quoit-limits`).
abstract final class ContractLimits {
  /// `max_annotation_shapes`
  static const maxAnnotationShapes = 200;

  /// `max_asset_bytes`
  static const maxAssetBytes = 52428800;

  /// `max_assets_per_report`
  static const maxAssetsPerReport = 20;

  /// `max_body`
  static const maxBody = 32768;

  /// `max_config_bytes`
  static const maxConfigBytes = 16384;

  /// `max_current_route`
  static const maxCurrentRoute = 512;

  /// `max_description`
  static const maxDescription = 5000;

  /// `max_disabled_sdk_versions`
  static const maxDisabledSdkVersions = 20;

  /// `max_log_message`
  static const maxLogMessage = 2048;

  /// `max_log_scrubbers`
  static const maxLogScrubbers = 20;

  /// `max_manifest_bytes`
  static const maxManifestBytes = 65536;

  /// `max_masked_regions`
  static const maxMaskedRegions = 100;

  /// `max_pen_points`
  static const maxPenPoints = 2000;

  /// `max_redaction_names`
  static const maxRedactionNames = 50;

  /// `max_report_bytes`
  static const maxReportBytes = 31457280;

  /// `max_screen`
  static const maxScreen = 128;

  /// `max_sdk_disabled_event_bytes`
  static const maxSdkDisabledEventBytes = 2048;

  /// `max_sdk_failure_count`
  static const maxSdkFailureCount = 1000;

  /// `max_sdk_failures`
  static const maxSdkFailures = 10;

  /// `max_stack`
  static const maxStack = 8192;

  /// `max_tap_label`
  static const maxTapLabel = 100;

  /// `max_text_shape`
  static const maxTextShape = 500;

  /// `max_widget_path_segment`
  static const maxWidgetPathSegment = 128;

  /// `max_widget_path_segments`
  static const maxWidgetPathSegments = 32;
}

/// Generated from the `AnnotationShape` contract union, discriminated by `type`.
sealed class AnnotationShape {
  const AnnotationShape();

  /// Parses any variant by its `type` value.
  factory AnnotationShape.fromJson(Object? json, [String path = r'$']) {
    final tag = readDiscriminator(json, path, 'type');
    return switch (tag) {
      'pen' => PenShape.fromJson(json, path),
      'arrow' => ArrowShape.fromJson(json, path),
      'box' => BoxShape.fromJson(json, path),
      'blur' => BlurShape.fromJson(json, path),
      'text' => TextShape.fromJson(json, path),
      _ => throw ContractViolation('$path.type', 'unknown variant "$tag"'),
    };
  }

  /// Serialises to JSON-compatible values.
  Map<String, Object?> toJson();
}

/// Generated from the `AnnotationsDocumentV1` contract.
final class AnnotationsDocumentV1 {
  /// Creates a [AnnotationsDocumentV1]. Values are not validated; use [AnnotationsDocumentV1.fromJson] for untrusted input.
  const AnnotationsDocumentV1({
    required this.canvasAssetId,
    required this.shapes,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory AnnotationsDocumentV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'schema_version', 'canvas_asset_id', 'shapes'},
      required: const {'schema_version', 'canvas_asset_id', 'shapes'},
      strict: true,
    );
    readConst(m['schema_version'], '$path.schema_version', '1');
    return AnnotationsDocumentV1(
      canvasAssetId: readString(
        m['canvas_asset_id'],
        '$path.canvas_asset_id',
        pattern: _re0,
      ),
      shapes: readList(
        m['shapes'],
        '$path.shapes',
        AnnotationShape.fromJson,
        maxItems: 200,
      ),
    );
  }

  /// Constant `schema_version` value for this type.
  static const schemaVersion = '1';

  /// JSON field `canvas_asset_id`.
  final String canvasAssetId;

  /// JSON field `shapes`.
  final List<AnnotationShape> shapes;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'schema_version': '1',
    'canvas_asset_id': canvasAssetId,
    'shapes': [for (final e in shapes) e.toJson()],
  };
}

/// Generated from the `AnnotationsRef` contract.
final class AnnotationsRef {
  /// Creates a [AnnotationsRef]. Values are not validated; use [AnnotationsRef.fromJson] for untrusted input.
  const AnnotationsRef({
    required this.assetId,
    required this.canvasAssetId,
    required this.shapeCount,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory AnnotationsRef.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'asset_id', 'canvas_asset_id', 'shape_count'},
      required: const {'asset_id', 'canvas_asset_id', 'shape_count'},
      strict: true,
    );
    return AnnotationsRef(
      assetId: readString(m['asset_id'], '$path.asset_id', pattern: _re0),
      canvasAssetId: readString(
        m['canvas_asset_id'],
        '$path.canvas_asset_id',
        pattern: _re0,
      ),
      shapeCount: readInt(
        m['shape_count'],
        '$path.shape_count',
        min: 0,
        max: 200,
      ),
    );
  }

  /// JSON field `asset_id`.
  final String assetId;

  /// JSON field `canvas_asset_id`.
  final String canvasAssetId;

  /// JSON field `shape_count`.
  final int shapeCount;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'asset_id': assetId,
    'canvas_asset_id': canvasAssetId,
    'shape_count': shapeCount,
  };
}

/// Generated from the `ArrowShape` contract.
final class ArrowShape extends AnnotationShape {
  /// Creates a [ArrowShape]. Values are not validated; use [ArrowShape.fromJson] for untrusted input.
  const ArrowShape({
    required this.from,
    required this.to,
    required this.color,
    required this.strokeWidth,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ArrowShape.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'type', 'from', 'to', 'color', 'stroke_width'},
      required: const {'type', 'from', 'to', 'color', 'stroke_width'},
      strict: true,
    );
    readConst(m['type'], '$path.type', 'arrow');
    return ArrowShape(
      from: NormalizedPoint.fromJson(m['from'], '$path.from'),
      to: NormalizedPoint.fromJson(m['to'], '$path.to'),
      color: readString(m['color'], '$path.color', pattern: _re1),
      strokeWidth: readDouble(
        m['stroke_width'],
        '$path.stroke_width',
        min: 0.5,
        max: 64,
      ),
    );
  }

  /// Constant `type` value for this type.
  static const type = 'arrow';

  /// JSON field `from`.
  final NormalizedPoint from;

  /// JSON field `to`.
  final NormalizedPoint to;

  /// JSON field `color`.
  final String color;

  /// JSON field `stroke_width`.
  final double strokeWidth;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'type': 'arrow',
    'from': from.toJson(),
    'to': to.toJson(),
    'color': color,
    'stroke_width': strokeWidth,
  };
}

/// Generated from the `AssetContentType` contract enum.
enum AssetContentType {
  /// Wire value `image/png`.
  imagePng('image/png'),

  /// Wire value `image/webp`.
  imageWebp('image/webp'),

  /// Wire value `image/jpeg`.
  imageJpeg('image/jpeg'),

  /// Wire value `video/mp4`.
  videoMp4('video/mp4'),

  /// Wire value `application/x-ndjson`.
  applicationXNdjson('application/x-ndjson'),

  /// Wire value `application/json`.
  applicationJson('application/json');

  const AssetContentType(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory AssetContentType.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `AssetDescriptor` contract.
final class AssetDescriptor {
  /// Creates a [AssetDescriptor]. Values are not validated; use [AssetDescriptor.fromJson] for untrusted input.
  const AssetDescriptor({
    required this.assetId,
    required this.kind,
    required this.contentType,
    required this.sizeBytes,
    required this.sha256,
    this.contentEncoding,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory AssetDescriptor.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'asset_id',
        'kind',
        'content_type',
        'content_encoding',
        'size_bytes',
        'sha256',
      },
      required: const {
        'asset_id',
        'kind',
        'content_type',
        'size_bytes',
        'sha256',
      },
      strict: true,
    );
    return AssetDescriptor(
      assetId: readString(m['asset_id'], '$path.asset_id', pattern: _re0),
      kind: AssetKind.fromJson(m['kind'], '$path.kind'),
      contentType: AssetContentType.fromJson(
        m['content_type'],
        '$path.content_type',
      ),
      contentEncoding: m.containsKey('content_encoding')
          ? ContentEncoding.fromJson(
              m['content_encoding'],
              '$path.content_encoding',
            )
          : null,
      sizeBytes: readInt(
        m['size_bytes'],
        '$path.size_bytes',
        min: 1,
        max: 52428800,
      ),
      sha256: readString(m['sha256'], '$path.sha256', pattern: _re2),
    );
  }

  /// JSON field `asset_id`.
  final String assetId;

  /// JSON field `kind`.
  final AssetKind kind;

  /// JSON field `content_type`.
  final AssetContentType contentType;

  /// JSON field `content_encoding`.
  final ContentEncoding? contentEncoding;

  /// JSON field `size_bytes`.
  final int sizeBytes;

  /// JSON field `sha256`.
  final String sha256;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'asset_id': assetId,
    'kind': kind.wire,
    'content_type': contentType.wire,
    if (contentEncoding case final v?) 'content_encoding': v.wire,
    'size_bytes': sizeBytes,
    'sha256': sha256,
  };
}

/// Generated from the `AssetKind` contract enum.
enum AssetKind {
  /// Wire value `screenshot`.
  screenshot('screenshot'),

  /// Wire value `annotations`.
  annotations('annotations'),

  /// Wire value `video`.
  video('video'),

  /// Wire value `logs`.
  logs('logs'),

  /// Wire value `network`.
  network('network'),

  /// Wire value `state`.
  state('state');

  const AssetKind(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory AssetKind.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `BlurShape` contract.
final class BlurShape extends AnnotationShape {
  /// Creates a [BlurShape]. Values are not validated; use [BlurShape.fromJson] for untrusted input.
  const BlurShape({
    required this.rect,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory BlurShape.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'type', 'rect'},
      required: const {'type', 'rect'},
      strict: true,
    );
    readConst(m['type'], '$path.type', 'blur');
    return BlurShape(
      rect: NormalizedRect.fromJson(m['rect'], '$path.rect'),
    );
  }

  /// Constant `type` value for this type.
  static const type = 'blur';

  /// JSON field `rect`.
  final NormalizedRect rect;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'type': 'blur',
    'rect': rect.toJson(),
  };
}

/// Generated from the `BoxShape` contract.
final class BoxShape extends AnnotationShape {
  /// Creates a [BoxShape]. Values are not validated; use [BoxShape.fromJson] for untrusted input.
  const BoxShape({
    required this.rect,
    required this.color,
    required this.strokeWidth,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory BoxShape.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'type', 'rect', 'color', 'stroke_width'},
      required: const {'type', 'rect', 'color', 'stroke_width'},
      strict: true,
    );
    readConst(m['type'], '$path.type', 'box');
    return BoxShape(
      rect: NormalizedRect.fromJson(m['rect'], '$path.rect'),
      color: readString(m['color'], '$path.color', pattern: _re1),
      strokeWidth: readDouble(
        m['stroke_width'],
        '$path.stroke_width',
        min: 0.5,
        max: 64,
      ),
    );
  }

  /// Constant `type` value for this type.
  static const type = 'box';

  /// JSON field `rect`.
  final NormalizedRect rect;

  /// JSON field `color`.
  final String color;

  /// JSON field `stroke_width`.
  final double strokeWidth;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'type': 'box',
    'rect': rect.toJson(),
    'color': color,
    'stroke_width': strokeWidth,
  };
}

/// Generated from the `BuildInfo` contract.
final class BuildInfo {
  /// Creates a [BuildInfo]. Values are not validated; use [BuildInfo.fromJson] for untrusted input.
  const BuildInfo({
    required this.appId,
    required this.appVersion,
    required this.buildNumber,
    required this.buildMode,
    required this.sdkVersion,
    required this.dartVersion,
    this.channel,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory BuildInfo.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'app_id',
        'app_version',
        'build_number',
        'build_mode',
        'channel',
        'sdk_version',
        'dart_version',
      },
      required: const {
        'app_id',
        'app_version',
        'build_number',
        'build_mode',
        'sdk_version',
        'dart_version',
      },
      strict: true,
    );
    return BuildInfo(
      appId: readString(
        m['app_id'],
        '$path.app_id',
        minLength: 1,
        maxLength: 255,
      ),
      appVersion: readString(
        m['app_version'],
        '$path.app_version',
        minLength: 1,
        maxLength: 64,
      ),
      buildNumber: readString(
        m['build_number'],
        '$path.build_number',
        minLength: 1,
        maxLength: 32,
      ),
      buildMode: BuildMode.fromJson(m['build_mode'], '$path.build_mode'),
      channel: m.containsKey('channel')
          ? readString(
              m['channel'],
              '$path.channel',
              minLength: 1,
              maxLength: 64,
            )
          : null,
      sdkVersion: readString(
        m['sdk_version'],
        '$path.sdk_version',
        minLength: 1,
        maxLength: 32,
      ),
      dartVersion: readString(
        m['dart_version'],
        '$path.dart_version',
        minLength: 1,
        maxLength: 64,
      ),
    );
  }

  /// JSON field `app_id`.
  final String appId;

  /// JSON field `app_version`.
  final String appVersion;

  /// JSON field `build_number`.
  final String buildNumber;

  /// JSON field `build_mode`.
  final BuildMode buildMode;

  /// JSON field `channel`.
  final String? channel;

  /// JSON field `sdk_version`.
  final String sdkVersion;

  /// JSON field `dart_version`.
  final String dartVersion;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'app_id': appId,
    'app_version': appVersion,
    'build_number': buildNumber,
    'build_mode': buildMode.wire,
    'channel': ?channel,
    'sdk_version': sdkVersion,
    'dart_version': dartVersion,
  };
}

/// Generated from the `BuildMode` contract enum.
enum BuildMode {
  /// Wire value `debug`.
  debug('debug'),

  /// Wire value `profile`.
  profile('profile'),

  /// Wire value `release`.
  release('release');

  const BuildMode(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory BuildMode.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `ContentEncoding` contract enum.
enum ContentEncoding {
  /// Wire value `gzip`.
  gzip('gzip');

  const ContentEncoding(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory ContentEncoding.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `DeviceInfo` contract.
final class DeviceInfo {
  /// Creates a [DeviceInfo]. Values are not validated; use [DeviceInfo.fromJson] for untrusted input.
  const DeviceInfo({
    required this.platform,
    required this.osVersion,
    required this.model,
    required this.locale,
    required this.orientation,
    required this.screen,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory DeviceInfo.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'platform',
        'os_version',
        'model',
        'locale',
        'orientation',
        'screen',
      },
      required: const {
        'platform',
        'os_version',
        'model',
        'locale',
        'orientation',
        'screen',
      },
      strict: true,
    );
    return DeviceInfo(
      platform: Platform.fromJson(m['platform'], '$path.platform'),
      osVersion: readString(
        m['os_version'],
        '$path.os_version',
        minLength: 1,
        maxLength: 128,
      ),
      model: readString(
        m['model'],
        '$path.model',
        minLength: 1,
        maxLength: 128,
      ),
      locale: readString(
        m['locale'],
        '$path.locale',
        minLength: 1,
        maxLength: 35,
      ),
      orientation: Orientation.fromJson(m['orientation'], '$path.orientation'),
      screen: ScreenInfo.fromJson(m['screen'], '$path.screen'),
    );
  }

  /// JSON field `platform`.
  final Platform platform;

  /// JSON field `os_version`.
  final String osVersion;

  /// JSON field `model`.
  final String model;

  /// JSON field `locale`.
  final String locale;

  /// JSON field `orientation`.
  final Orientation orientation;

  /// JSON field `screen`.
  final ScreenInfo screen;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'platform': platform.wire,
    'os_version': osVersion,
    'model': model,
    'locale': locale,
    'orientation': orientation.wire,
    'screen': screen.toJson(),
  };
}

/// Generated from the `ErrorLineV1` contract.
final class ErrorLineV1 extends LogEntryV1 {
  /// Creates a [ErrorLineV1]. Values are not validated; use [ErrorLineV1.fromJson] for untrusted input.
  const ErrorLineV1({
    required this.ts,
    required this.source,
    required this.errorType,
    required this.message,
    this.stack,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ErrorLineV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'ts', 'source', 'error_type', 'message', 'stack'},
      required: const {'kind', 'ts', 'source', 'error_type', 'message'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'error');
    return ErrorLineV1(
      ts: readString(m['ts'], '$path.ts', pattern: _re3),
      source: LogSource.fromJson(m['source'], '$path.source'),
      errorType: readString(
        m['error_type'],
        '$path.error_type',
        minLength: 1,
        maxLength: 256,
      ),
      message: readString(m['message'], '$path.message', maxLength: 2048),
      stack: m.containsKey('stack')
          ? readString(m['stack'], '$path.stack', maxLength: 8192)
          : null,
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'error';

  /// JSON field `ts`.
  final String ts;

  /// JSON field `source`.
  final LogSource source;

  /// JSON field `error_type`.
  final String errorType;

  /// JSON field `message`.
  final String message;

  /// JSON field `stack`.
  final String? stack;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'error',
    'ts': ts,
    'source': source.wire,
    'error_type': errorType,
    'message': message,
    'stack': ?stack,
  };
}

/// Generated from the `FixDelivery` contract enum.
enum FixDelivery {
  /// Wire value `shorebird`.
  shorebird('shorebird'),

  /// Wire value `build_link`.
  buildLink('build_link');

  const FixDelivery(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory FixDelivery.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `GuestReporter` contract.
final class GuestReporter extends Reporter {
  /// Creates a [GuestReporter]. Values are not validated; use [GuestReporter.fromJson] for untrusted input.
  const GuestReporter({
    required this.installId,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory GuestReporter.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'install_id'},
      required: const {'kind', 'install_id'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'guest');
    return GuestReporter(
      installId: readString(m['install_id'], '$path.install_id', pattern: _re0),
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'guest';

  /// JSON field `install_id`.
  final String installId;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'guest',
    'install_id': installId,
  };
}

/// Generated from the `HttpHeader` contract.
final class HttpHeader {
  /// Creates a [HttpHeader]. Values are not validated; use [HttpHeader.fromJson] for untrusted input.
  const HttpHeader({
    required this.name,
    required this.value,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory HttpHeader.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'name', 'value'},
      required: const {'name', 'value'},
      strict: true,
    );
    return HttpHeader(
      name: readString(m['name'], '$path.name', minLength: 1, maxLength: 128),
      value: readString(m['value'], '$path.value', maxLength: 1024),
    );
  }

  /// JSON field `name`.
  final String name;

  /// JSON field `value`.
  final String value;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'name': name,
    'value': value,
  };
}

/// Generated from the `HttpMessage` contract.
final class HttpMessage {
  /// Creates a [HttpMessage]. Values are not validated; use [HttpMessage.fromJson] for untrusted input.
  const HttpMessage({
    required this.headers,
    this.contentType,
    this.body,
    this.bodySize,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory HttpMessage.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'headers', 'content_type', 'body', 'body_size'},
      required: const {'headers'},
      strict: true,
    );
    return HttpMessage(
      headers: readList(
        m['headers'],
        '$path.headers',
        HttpHeader.fromJson,
        maxItems: 64,
      ),
      contentType: m.containsKey('content_type')
          ? readString(
              m['content_type'],
              '$path.content_type',
              minLength: 1,
              maxLength: 255,
            )
          : null,
      body: m.containsKey('body')
          ? readString(m['body'], '$path.body', maxLength: 32768)
          : null,
      bodySize: m.containsKey('body_size')
          ? readInt(
              m['body_size'],
              '$path.body_size',
              min: 0,
              max: 1099511627776,
            )
          : null,
    );
  }

  /// JSON field `headers`.
  final List<HttpHeader> headers;

  /// JSON field `content_type`.
  final String? contentType;

  /// JSON field `body`.
  final String? body;

  /// JSON field `body_size`.
  final int? bodySize;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'headers': [for (final e in headers) e.toJson()],
    'content_type': ?contentType,
    'body': ?body,
    'body_size': ?bodySize,
  };
}

/// Generated from the `IdentifiedReporter` contract.
final class IdentifiedReporter extends Reporter {
  /// Creates a [IdentifiedReporter]. Values are not validated; use [IdentifiedReporter.fromJson] for untrusted input.
  const IdentifiedReporter({
    required this.installId,
    required this.userId,
    this.email,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory IdentifiedReporter.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'install_id', 'user_id', 'email'},
      required: const {'kind', 'install_id', 'user_id'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'identified');
    return IdentifiedReporter(
      installId: readString(m['install_id'], '$path.install_id', pattern: _re0),
      userId: readString(
        m['user_id'],
        '$path.user_id',
        minLength: 1,
        maxLength: 128,
      ),
      email: m.containsKey('email')
          ? readString(m['email'], '$path.email', maxLength: 254, pattern: _re4)
          : null,
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'identified';

  /// JSON field `install_id`.
  final String installId;

  /// JSON field `user_id`.
  final String userId;

  /// JSON field `email`.
  final String? email;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'identified',
    'install_id': installId,
    'user_id': userId,
    'email': ?email,
  };
}

/// Generated from the `KeyValue` contract.
final class KeyValue {
  /// Creates a [KeyValue]. Values are not validated; use [KeyValue.fromJson] for untrusted input.
  const KeyValue({
    required this.key,
    required this.value,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory KeyValue.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'key', 'value'},
      required: const {'key', 'value'},
      strict: true,
    );
    return KeyValue(
      key: readString(m['key'], '$path.key', minLength: 1, maxLength: 64),
      value: readString(m['value'], '$path.value', maxLength: 256),
    );
  }

  /// JSON field `key`.
  final String key;

  /// JSON field `value`.
  final String value;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'key': key,
    'value': value,
  };
}

/// Generated from the `LogEntryV1` contract union, discriminated by `kind`.
sealed class LogEntryV1 {
  const LogEntryV1();

  /// Parses any variant by its `kind` value.
  factory LogEntryV1.fromJson(Object? json, [String path = r'$']) {
    final tag = readDiscriminator(json, path, 'kind');
    return switch (tag) {
      'log' => LogLineV1.fromJson(json, path),
      'error' => ErrorLineV1.fromJson(json, path),
      'navigation' => NavigationLineV1.fromJson(json, path),
      'tap' => TapLineV1.fromJson(json, path),
      _ => throw ContractViolation('$path.kind', 'unknown variant "$tag"'),
    };
  }

  /// Serialises to JSON-compatible values.
  Map<String, Object?> toJson();
}

/// Generated from the `LogLineV1` contract.
final class LogLineV1 extends LogEntryV1 {
  /// Creates a [LogLineV1]. Values are not validated; use [LogLineV1.fromJson] for untrusted input.
  const LogLineV1({
    required this.ts,
    required this.source,
    required this.message,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory LogLineV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'ts', 'source', 'message'},
      required: const {'kind', 'ts', 'source', 'message'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'log');
    return LogLineV1(
      ts: readString(m['ts'], '$path.ts', pattern: _re3),
      source: LogSource.fromJson(m['source'], '$path.source'),
      message: readString(m['message'], '$path.message', maxLength: 2048),
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'log';

  /// JSON field `ts`.
  final String ts;

  /// JSON field `source`.
  final LogSource source;

  /// JSON field `message`.
  final String message;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'log',
    'ts': ts,
    'source': source.wire,
    'message': message,
  };
}

/// Generated from the `LogScrubber` contract enum.
enum LogScrubber {
  /// Wire value `email`.
  email('email'),

  /// Wire value `card_number`.
  cardNumber('card_number'),

  /// Wire value `bearer_token`.
  bearerToken('bearer_token'),

  /// Wire value `custom`.
  custom('custom');

  const LogScrubber(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory LogScrubber.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `LogSource` contract enum.
enum LogSource {
  /// Wire value `debug_print`.
  debugPrint('debug_print'),

  /// Wire value `flutter_error`.
  flutterError('flutter_error'),

  /// Wire value `uncaught`.
  uncaught('uncaught');

  const LogSource(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory LogSource.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `MaskReason` contract enum.
enum MaskReason {
  /// Wire value `obscure_text`.
  obscureText('obscure_text'),

  /// Wire value `bugloop_mask`.
  bugloopMask('bugloop_mask'),

  /// Wire value `sensitive_widget`.
  sensitiveWidget('sensitive_widget');

  const MaskReason(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory MaskReason.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `MaskedRegion` contract.
final class MaskedRegion {
  /// Creates a [MaskedRegion]. Values are not validated; use [MaskedRegion.fromJson] for untrusted input.
  const MaskedRegion({
    required this.rect,
    required this.reason,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory MaskedRegion.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'rect', 'reason'},
      required: const {'rect', 'reason'},
      strict: true,
    );
    return MaskedRegion(
      rect: NormalizedRect.fromJson(m['rect'], '$path.rect'),
      reason: MaskReason.fromJson(m['reason'], '$path.reason'),
    );
  }

  /// JSON field `rect`.
  final NormalizedRect rect;

  /// JSON field `reason`.
  final MaskReason reason;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'rect': rect.toJson(),
    'reason': reason.wire,
  };
}

/// Generated from the `NavigationAction` contract enum.
enum NavigationAction {
  /// Wire value `push`.
  push('push'),

  /// Wire value `pop`.
  pop('pop'),

  /// Wire value `replace`.
  replace('replace'),

  /// Wire value `remove`.
  remove('remove');

  const NavigationAction(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory NavigationAction.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `NavigationLineV1` contract.
final class NavigationLineV1 extends LogEntryV1 {
  /// Creates a [NavigationLineV1]. Values are not validated; use [NavigationLineV1.fromJson] for untrusted input.
  const NavigationLineV1({
    required this.ts,
    required this.action,
    this.route,
    this.previousRoute,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory NavigationLineV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'ts', 'action', 'route', 'previous_route'},
      required: const {'kind', 'ts', 'action'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'navigation');
    return NavigationLineV1(
      ts: readString(m['ts'], '$path.ts', pattern: _re3),
      action: NavigationAction.fromJson(m['action'], '$path.action'),
      route: m.containsKey('route')
          ? readString(m['route'], '$path.route', minLength: 1, maxLength: 512)
          : null,
      previousRoute: m.containsKey('previous_route')
          ? readString(
              m['previous_route'],
              '$path.previous_route',
              minLength: 1,
              maxLength: 512,
            )
          : null,
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'navigation';

  /// JSON field `ts`.
  final String ts;

  /// JSON field `action`.
  final NavigationAction action;

  /// JSON field `route`.
  final String? route;

  /// JSON field `previous_route`.
  final String? previousRoute;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'navigation',
    'ts': ts,
    'action': action.wire,
    'route': ?route,
    'previous_route': ?previousRoute,
  };
}

/// Generated from the `NetworkCaptureState` contract enum.
enum NetworkCaptureState {
  /// Wire value `on`.
  on('on'),

  /// Wire value `off_in_app`.
  offInApp('off_in_app'),

  /// Wire value `off_in_project`.
  offInProject('off_in_project');

  const NetworkCaptureState(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory NetworkCaptureState.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `NetworkEntryV1` contract.
final class NetworkEntryV1 {
  /// Creates a [NetworkEntryV1]. Values are not validated; use [NetworkEntryV1.fromJson] for untrusted input.
  const NetworkEntryV1({
    required this.ts,
    required this.method,
    required this.url,
    required this.request,
    this.status,
    this.durationMs,
    this.response,
    this.errorType,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory NetworkEntryV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'ts',
        'method',
        'url',
        'status',
        'duration_ms',
        'request',
        'response',
        'error_type',
      },
      required: const {'ts', 'method', 'url', 'request'},
      strict: true,
    );
    return NetworkEntryV1(
      ts: readString(m['ts'], '$path.ts', pattern: _re3),
      method: readString(
        m['method'],
        '$path.method',
        minLength: 1,
        maxLength: 16,
      ),
      url: readString(m['url'], '$path.url', minLength: 1, maxLength: 2048),
      status: m.containsKey('status')
          ? readInt(m['status'], '$path.status', min: 100, max: 599)
          : null,
      durationMs: m.containsKey('duration_ms')
          ? readInt(
              m['duration_ms'],
              '$path.duration_ms',
              min: 0,
              max: 86400000,
            )
          : null,
      request: HttpMessage.fromJson(m['request'], '$path.request'),
      response: m.containsKey('response')
          ? HttpMessage.fromJson(m['response'], '$path.response')
          : null,
      errorType: m.containsKey('error_type')
          ? readString(
              m['error_type'],
              '$path.error_type',
              minLength: 1,
              maxLength: 256,
            )
          : null,
    );
  }

  /// JSON field `ts`.
  final String ts;

  /// JSON field `method`.
  final String method;

  /// JSON field `url`.
  final String url;

  /// JSON field `status`.
  final int? status;

  /// JSON field `duration_ms`.
  final int? durationMs;

  /// JSON field `request`.
  final HttpMessage request;

  /// JSON field `response`.
  final HttpMessage? response;

  /// JSON field `error_type`.
  final String? errorType;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'ts': ts,
    'method': method,
    'url': url,
    'status': ?status,
    'duration_ms': ?durationMs,
    'request': request.toJson(),
    if (response case final v?) 'response': v.toJson(),
    'error_type': ?errorType,
  };
}

/// Generated from the `NormalizedPoint` contract.
final class NormalizedPoint {
  /// Creates a [NormalizedPoint]. Values are not validated; use [NormalizedPoint.fromJson] for untrusted input.
  const NormalizedPoint({
    required this.x,
    required this.y,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory NormalizedPoint.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'x', 'y'},
      required: const {'x', 'y'},
      strict: true,
    );
    return NormalizedPoint(
      x: readDouble(m['x'], '$path.x', min: 0, max: 1),
      y: readDouble(m['y'], '$path.y', min: 0, max: 1),
    );
  }

  /// JSON field `x`.
  final double x;

  /// JSON field `y`.
  final double y;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
  };
}

/// Generated from the `NormalizedRect` contract.
final class NormalizedRect {
  /// Creates a [NormalizedRect]. Values are not validated; use [NormalizedRect.fromJson] for untrusted input.
  const NormalizedRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory NormalizedRect.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'x', 'y', 'width', 'height'},
      required: const {'x', 'y', 'width', 'height'},
      strict: true,
    );
    return NormalizedRect(
      x: readDouble(m['x'], '$path.x', min: 0, max: 1),
      y: readDouble(m['y'], '$path.y', min: 0, max: 1),
      width: readDouble(m['width'], '$path.width', min: 0, max: 1),
      height: readDouble(m['height'], '$path.height', min: 0, max: 1),
    );
  }

  /// JSON field `x`.
  final double x;

  /// JSON field `y`.
  final double y;

  /// JSON field `width`.
  final double width;

  /// JSON field `height`.
  final double height;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };
}

/// Generated from the `Orientation` contract enum.
enum Orientation {
  /// Wire value `portrait`.
  portrait('portrait'),

  /// Wire value `landscape`.
  landscape('landscape');

  const Orientation(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory Orientation.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `PenShape` contract.
final class PenShape extends AnnotationShape {
  /// Creates a [PenShape]. Values are not validated; use [PenShape.fromJson] for untrusted input.
  const PenShape({
    required this.points,
    required this.color,
    required this.strokeWidth,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory PenShape.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'type', 'points', 'color', 'stroke_width'},
      required: const {'type', 'points', 'color', 'stroke_width'},
      strict: true,
    );
    readConst(m['type'], '$path.type', 'pen');
    return PenShape(
      points: readList(
        m['points'],
        '$path.points',
        NormalizedPoint.fromJson,
        minItems: 2,
        maxItems: 2000,
      ),
      color: readString(m['color'], '$path.color', pattern: _re1),
      strokeWidth: readDouble(
        m['stroke_width'],
        '$path.stroke_width',
        min: 0.5,
        max: 64,
      ),
    );
  }

  /// Constant `type` value for this type.
  static const type = 'pen';

  /// JSON field `points`.
  final List<NormalizedPoint> points;

  /// JSON field `color`.
  final String color;

  /// JSON field `stroke_width`.
  final double strokeWidth;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'type': 'pen',
    'points': [for (final e in points) e.toJson()],
    'color': color,
    'stroke_width': strokeWidth,
  };
}

/// Generated from the `Platform` contract enum.
enum Platform {
  /// Wire value `android`.
  android('android'),

  /// Wire value `ios`.
  ios('ios'),

  /// Wire value `macos`.
  macos('macos'),

  /// Wire value `windows`.
  windows('windows'),

  /// Wire value `linux`.
  linux('linux'),

  /// Wire value `web`.
  web('web');

  const Platform(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory Platform.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `PresignRequestV1` contract.
final class PresignRequestV1 {
  /// Creates a [PresignRequestV1]. Values are not validated; use [PresignRequestV1.fromJson] for untrusted input.
  const PresignRequestV1({
    required this.reportId,
    required this.assets,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory PresignRequestV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'report_id', 'assets'},
      required: const {'report_id', 'assets'},
      strict: true,
    );
    return PresignRequestV1(
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
      assets: readList(
        m['assets'],
        '$path.assets',
        AssetDescriptor.fromJson,
        minItems: 1,
        maxItems: 20,
      ),
    );
  }

  /// JSON field `report_id`.
  final String reportId;

  /// JSON field `assets`.
  final List<AssetDescriptor> assets;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'report_id': reportId,
    'assets': [for (final e in assets) e.toJson()],
  };
}

/// Generated from the `PresignResponseV1` contract.
final class PresignResponseV1 {
  /// Creates a [PresignResponseV1]. Values are not validated; use [PresignResponseV1.fromJson] for untrusted input.
  const PresignResponseV1({
    required this.reportId,
    required this.uploads,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory PresignResponseV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'report_id', 'uploads'},
      required: const {'report_id', 'uploads'},
      strict: false,
    );
    return PresignResponseV1(
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
      uploads: readList(
        m['uploads'],
        '$path.uploads',
        PresignedUpload.fromJson,
        maxItems: 20,
      ),
    );
  }

  /// JSON field `report_id`.
  final String reportId;

  /// JSON field `uploads`.
  final List<PresignedUpload> uploads;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'report_id': reportId,
    'uploads': [for (final e in uploads) e.toJson()],
  };
}

/// Generated from the `PresignedUpload` contract.
final class PresignedUpload {
  /// Creates a [PresignedUpload]. Values are not validated; use [PresignedUpload.fromJson] for untrusted input.
  const PresignedUpload({
    required this.assetId,
    required this.url,
    required this.requiredHeaders,
    required this.expiresAt,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory PresignedUpload.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'asset_id',
        'method',
        'url',
        'required_headers',
        'expires_at',
      },
      required: const {
        'asset_id',
        'method',
        'url',
        'required_headers',
        'expires_at',
      },
      strict: false,
    );
    readConst(m['method'], '$path.method', 'PUT');
    return PresignedUpload(
      assetId: readString(m['asset_id'], '$path.asset_id', pattern: _re0),
      url: readString(m['url'], '$path.url', httpUrl: true),
      requiredHeaders: readList(
        m['required_headers'],
        '$path.required_headers',
        KeyValue.fromJson,
        maxItems: 20,
      ),
      expiresAt: readString(m['expires_at'], '$path.expires_at', pattern: _re3),
    );
  }

  /// Constant `method` value for this type.
  static const method = 'PUT';

  /// JSON field `asset_id`.
  final String assetId;

  /// JSON field `url`.
  final String url;

  /// JSON field `required_headers`.
  final List<KeyValue> requiredHeaders;

  /// JSON field `expires_at`.
  final String expiresAt;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'method': 'PUT',
    'asset_id': assetId,
    'url': url,
    'required_headers': [for (final e in requiredHeaders) e.toJson()],
    'expires_at': expiresAt,
  };
}

/// Generated from the `Problem` contract.
final class Problem {
  /// Creates a [Problem]. Values are not validated; use [Problem.fromJson] for untrusted input.
  const Problem({
    required this.type,
    required this.title,
    required this.status,
    this.detail,
    this.instance,
    this.requestId,
    this.errors,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory Problem.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'type',
        'title',
        'status',
        'detail',
        'instance',
        'request_id',
        'errors',
      },
      required: const {'type', 'title', 'status'},
      strict: false,
    );
    return Problem(
      type: readString(m['type'], '$path.type', minLength: 1, maxLength: 512),
      title: readString(
        m['title'],
        '$path.title',
        minLength: 1,
        maxLength: 200,
      ),
      status: readInt(m['status'], '$path.status', min: 400, max: 599),
      detail: m.containsKey('detail')
          ? readString(m['detail'], '$path.detail', maxLength: 2000)
          : null,
      instance: m.containsKey('instance')
          ? readString(m['instance'], '$path.instance', maxLength: 512)
          : null,
      requestId: m.containsKey('request_id')
          ? readString(m['request_id'], '$path.request_id', maxLength: 128)
          : null,
      errors: m.containsKey('errors')
          ? readList(
              m['errors'],
              '$path.errors',
              ProblemFieldError.fromJson,
              maxItems: 100,
            )
          : null,
    );
  }

  /// JSON field `type`.
  final String type;

  /// JSON field `title`.
  final String title;

  /// JSON field `status`.
  final int status;

  /// JSON field `detail`.
  final String? detail;

  /// JSON field `instance`.
  final String? instance;

  /// JSON field `request_id`.
  final String? requestId;

  /// JSON field `errors`.
  final List<ProblemFieldError>? errors;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'type': type,
    'title': title,
    'status': status,
    'detail': ?detail,
    'instance': ?instance,
    'request_id': ?requestId,
    if (errors case final v?) 'errors': [for (final e in v) e.toJson()],
  };
}

/// Generated from the `ProblemFieldError` contract.
final class ProblemFieldError {
  /// Creates a [ProblemFieldError]. Values are not validated; use [ProblemFieldError.fromJson] for untrusted input.
  const ProblemFieldError({
    required this.path,
    required this.message,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ProblemFieldError.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'path', 'message'},
      required: const {'path', 'message'},
      strict: false,
    );
    return ProblemFieldError(
      path: readString(m['path'], '$path.path', maxLength: 512),
      message: readString(m['message'], '$path.message', maxLength: 512),
    );
  }

  /// JSON field `path`.
  final String path;

  /// JSON field `message`.
  final String message;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'path': path,
    'message': message,
  };
}

/// Generated from the `RedactionInfo` contract.
final class RedactionInfo {
  /// Creates a [RedactionInfo]. Values are not validated; use [RedactionInfo.fromJson] for untrusted input.
  const RedactionInfo({
    required this.rulesVersion,
    required this.maskedRegions,
    required this.headersRedacted,
    required this.logScrubbers,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory RedactionInfo.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'rules_version',
        'masked_regions',
        'headers_redacted',
        'log_scrubbers',
      },
      required: const {
        'rules_version',
        'masked_regions',
        'headers_redacted',
        'log_scrubbers',
      },
      strict: true,
    );
    return RedactionInfo(
      rulesVersion: readString(
        m['rules_version'],
        '$path.rules_version',
        minLength: 1,
        maxLength: 32,
      ),
      maskedRegions: readList(
        m['masked_regions'],
        '$path.masked_regions',
        MaskedRegion.fromJson,
        maxItems: 100,
      ),
      headersRedacted: readInt(
        m['headers_redacted'],
        '$path.headers_redacted',
        min: 0,
        max: 1000000,
      ),
      logScrubbers: readList(
        m['log_scrubbers'],
        '$path.log_scrubbers',
        LogScrubber.fromJson,
        maxItems: 20,
      ),
    );
  }

  /// JSON field `rules_version`.
  final String rulesVersion;

  /// JSON field `masked_regions`.
  final List<MaskedRegion> maskedRegions;

  /// JSON field `headers_redacted`.
  final int headersRedacted;

  /// JSON field `log_scrubbers`.
  final List<LogScrubber> logScrubbers;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'rules_version': rulesVersion,
    'masked_regions': [for (final e in maskedRegions) e.toJson()],
    'headers_redacted': headersRedacted,
    'log_scrubbers': [for (final e in logScrubbers) e.wire],
  };
}

/// Generated from the `ReportAcceptedV1` contract.
final class ReportAcceptedV1 {
  /// Creates a [ReportAcceptedV1]. Values are not validated; use [ReportAcceptedV1.fromJson] for untrusted input.
  const ReportAcceptedV1({
    required this.reportId,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ReportAcceptedV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'report_id', 'status'},
      required: const {'report_id', 'status'},
      strict: false,
    );
    readConst(m['status'], '$path.status', 'accepted');
    return ReportAcceptedV1(
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
    );
  }

  /// Constant `status` value for this type.
  static const status = 'accepted';

  /// JSON field `report_id`.
  final String reportId;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'status': 'accepted',
    'report_id': reportId,
  };
}

/// Generated from the `ReportContent` contract.
final class ReportContent {
  /// Creates a [ReportContent]. Values are not validated; use [ReportContent.fromJson] for untrusted input.
  const ReportContent({
    required this.description,
    required this.customMetadata,
    required this.formFields,
    this.title,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ReportContent.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'title', 'description', 'custom_metadata', 'form_fields'},
      required: const {'description', 'custom_metadata', 'form_fields'},
      strict: true,
    );
    return ReportContent(
      title: m.containsKey('title')
          ? readString(m['title'], '$path.title', minLength: 1, maxLength: 200)
          : null,
      description: readString(
        m['description'],
        '$path.description',
        minLength: 1,
        maxLength: 5000,
      ),
      customMetadata: readList(
        m['custom_metadata'],
        '$path.custom_metadata',
        KeyValue.fromJson,
        maxItems: 20,
      ),
      formFields: readList(
        m['form_fields'],
        '$path.form_fields',
        KeyValue.fromJson,
        maxItems: 20,
      ),
    );
  }

  /// JSON field `title`.
  final String? title;

  /// JSON field `description`.
  final String description;

  /// JSON field `custom_metadata`.
  final List<KeyValue> customMetadata;

  /// JSON field `form_fields`.
  final List<KeyValue> formFields;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'title': ?title,
    'description': description,
    'custom_metadata': [for (final e in customMetadata) e.toJson()],
    'form_fields': [for (final e in formFields) e.toJson()],
  };
}

/// Generated from the `ReportManifestV1` contract.
final class ReportManifestV1 {
  /// Creates a [ReportManifestV1]. Values are not validated; use [ReportManifestV1.fromJson] for untrusted input.
  const ReportManifestV1({
    required this.reportId,
    required this.deviceCreatedAt,
    required this.reporter,
    required this.build,
    required this.device,
    required this.content,
    required this.assets,
    required this.redaction,
    this.annotations,
    this.widgetPath,
    this.currentRoute,
    this.screen,
    this.sdkHealth,
    this.networkCapture,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ReportManifestV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'schema_version',
        'report_id',
        'device_created_at',
        'reporter',
        'build',
        'device',
        'content',
        'assets',
        'annotations',
        'widget_path',
        'current_route',
        'screen',
        'redaction',
        'sdk_health',
        'network_capture',
      },
      required: const {
        'schema_version',
        'report_id',
        'device_created_at',
        'reporter',
        'build',
        'device',
        'content',
        'assets',
        'redaction',
      },
      strict: true,
    );
    readConst(m['schema_version'], '$path.schema_version', '1');
    return ReportManifestV1(
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
      deviceCreatedAt: readString(
        m['device_created_at'],
        '$path.device_created_at',
        pattern: _re3,
      ),
      reporter: Reporter.fromJson(m['reporter'], '$path.reporter'),
      build: BuildInfo.fromJson(m['build'], '$path.build'),
      device: DeviceInfo.fromJson(m['device'], '$path.device'),
      content: ReportContent.fromJson(m['content'], '$path.content'),
      assets: readList(
        m['assets'],
        '$path.assets',
        AssetDescriptor.fromJson,
        maxItems: 20,
      ),
      annotations: m.containsKey('annotations')
          ? AnnotationsRef.fromJson(m['annotations'], '$path.annotations')
          : null,
      widgetPath: m.containsKey('widget_path')
          ? readList(
              m['widget_path'],
              '$path.widget_path',
              (e, p) => readString(e, p, minLength: 1, maxLength: 128),
              maxItems: 32,
            )
          : null,
      currentRoute: m.containsKey('current_route')
          ? readString(
              m['current_route'],
              '$path.current_route',
              minLength: 1,
              maxLength: 512,
            )
          : null,
      screen: m.containsKey('screen')
          ? readString(
              m['screen'],
              '$path.screen',
              minLength: 1,
              maxLength: 128,
              pattern: _re6,
            )
          : null,
      redaction: RedactionInfo.fromJson(m['redaction'], '$path.redaction'),
      sdkHealth: m.containsKey('sdk_health')
          ? SdkHealthV1.fromJson(m['sdk_health'], '$path.sdk_health')
          : null,
      networkCapture: m.containsKey('network_capture')
          ? NetworkCaptureState.fromJson(
              m['network_capture'],
              '$path.network_capture',
            )
          : null,
    );
  }

  /// Constant `schema_version` value for this type.
  static const schemaVersion = '1';

  /// JSON field `report_id`.
  final String reportId;

  /// JSON field `device_created_at`.
  final String deviceCreatedAt;

  /// JSON field `reporter`.
  final Reporter reporter;

  /// JSON field `build`.
  final BuildInfo build;

  /// JSON field `device`.
  final DeviceInfo device;

  /// JSON field `content`.
  final ReportContent content;

  /// JSON field `assets`.
  final List<AssetDescriptor> assets;

  /// JSON field `annotations`.
  final AnnotationsRef? annotations;

  /// JSON field `widget_path`.
  final List<String>? widgetPath;

  /// JSON field `current_route`.
  final String? currentRoute;

  /// JSON field `screen`.
  final String? screen;

  /// JSON field `redaction`.
  final RedactionInfo redaction;

  /// JSON field `sdk_health`.
  final SdkHealthV1? sdkHealth;

  /// JSON field `network_capture`.
  final NetworkCaptureState? networkCapture;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'schema_version': '1',
    'report_id': reportId,
    'device_created_at': deviceCreatedAt,
    'reporter': reporter.toJson(),
    'build': build.toJson(),
    'device': device.toJson(),
    'content': content.toJson(),
    'assets': [for (final e in assets) e.toJson()],
    if (annotations case final v?) 'annotations': v.toJson(),
    'widget_path': ?widgetPath,
    'current_route': ?currentRoute,
    'screen': ?screen,
    'redaction': redaction.toJson(),
    if (sdkHealth case final v?) 'sdk_health': v.toJson(),
    if (networkCapture case final v?) 'network_capture': v.wire,
  };
}

/// Generated from the `Reporter` contract union, discriminated by `kind`.
sealed class Reporter {
  const Reporter();

  /// Parses any variant by its `kind` value.
  factory Reporter.fromJson(Object? json, [String path = r'$']) {
    final tag = readDiscriminator(json, path, 'kind');
    return switch (tag) {
      'guest' => GuestReporter.fromJson(json, path),
      'identified' => IdentifiedReporter.fromJson(json, path),
      _ => throw ContractViolation('$path.kind', 'unknown variant "$tag"'),
    };
  }

  /// Serialises to JSON-compatible values.
  Map<String, Object?> toJson();
}

/// Generated from the `ScreenInfo` contract.
final class ScreenInfo {
  /// Creates a [ScreenInfo]. Values are not validated; use [ScreenInfo.fromJson] for untrusted input.
  const ScreenInfo({
    required this.widthPx,
    required this.heightPx,
    required this.pixelRatio,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ScreenInfo.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'width_px', 'height_px', 'pixel_ratio'},
      required: const {'width_px', 'height_px', 'pixel_ratio'},
      strict: true,
    );
    return ScreenInfo(
      widthPx: readInt(m['width_px'], '$path.width_px', min: 1, max: 32768),
      heightPx: readInt(m['height_px'], '$path.height_px', min: 1, max: 32768),
      pixelRatio: readDouble(
        m['pixel_ratio'],
        '$path.pixel_ratio',
        min: 0.5,
        max: 8,
      ),
    );
  }

  /// JSON field `width_px`.
  final int widthPx;

  /// JSON field `height_px`.
  final int heightPx;

  /// JSON field `pixel_ratio`.
  final double pixelRatio;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'width_px': widthPx,
    'height_px': heightPx,
    'pixel_ratio': pixelRatio,
  };
}

/// Generated from the `SdkCapture` contract.
final class SdkCapture {
  /// Creates a [SdkCapture]. Values are not validated; use [SdkCapture.fromJson] for untrusted input.
  const SdkCapture({
    required this.logs,
    required this.network,
    required this.screenshot,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkCapture.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'logs', 'network', 'screenshot'},
      required: const {'logs', 'network', 'screenshot'},
      strict: false,
    );
    return SdkCapture(
      logs: readBool(m['logs'], '$path.logs'),
      network: readBool(m['network'], '$path.network'),
      screenshot: readBool(m['screenshot'], '$path.screenshot'),
    );
  }

  /// JSON field `logs`.
  final bool logs;

  /// JSON field `network`.
  final bool network;

  /// JSON field `screenshot`.
  final bool screenshot;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'logs': logs,
    'network': network,
    'screenshot': screenshot,
  };
}

/// Generated from the `SdkConfigV1` contract.
final class SdkConfigV1 {
  /// Creates a [SdkConfigV1]. Values are not validated; use [SdkConfigV1.fromJson] for untrusted input.
  const SdkConfigV1({
    required this.enabled,
    required this.configTtlS,
    required this.triggers,
    required this.capture,
    required this.uploadHosts,
    this.minSdkVersion,
    this.verification,
    this.sdkDiagnostics,
    this.disabledSdkVersions,
    this.redaction,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkConfigV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'schema_version',
        'enabled',
        'config_ttl_s',
        'min_sdk_version',
        'triggers',
        'capture',
        'upload_hosts',
        'verification',
        'sdk_diagnostics',
        'disabled_sdk_versions',
        'redaction',
      },
      required: const {
        'schema_version',
        'enabled',
        'config_ttl_s',
        'triggers',
        'capture',
        'upload_hosts',
      },
      strict: false,
    );
    readConst(m['schema_version'], '$path.schema_version', '1');
    return SdkConfigV1(
      enabled: readBool(m['enabled'], '$path.enabled'),
      configTtlS: readInt(
        m['config_ttl_s'],
        '$path.config_ttl_s',
        min: 300,
        max: 604800,
      ),
      minSdkVersion: m.containsKey('min_sdk_version')
          ? readString(
              m['min_sdk_version'],
              '$path.min_sdk_version',
              maxLength: 32,
              pattern: _re7,
            )
          : null,
      triggers: SdkTriggers.fromJson(m['triggers'], '$path.triggers'),
      capture: SdkCapture.fromJson(m['capture'], '$path.capture'),
      uploadHosts: readList(
        m['upload_hosts'],
        '$path.upload_hosts',
        (e, p) => readString(e, p, maxLength: 253, pattern: _re8),
        maxItems: 10,
      ),
      verification: m.containsKey('verification')
          ? readBool(m['verification'], '$path.verification')
          : null,
      sdkDiagnostics: m.containsKey('sdk_diagnostics')
          ? readBool(m['sdk_diagnostics'], '$path.sdk_diagnostics')
          : null,
      disabledSdkVersions: m.containsKey('disabled_sdk_versions')
          ? readList(
              m['disabled_sdk_versions'],
              '$path.disabled_sdk_versions',
              (e, p) => readString(e, p, maxLength: 32, pattern: _re9),
              maxItems: 20,
            )
          : null,
      redaction: m.containsKey('redaction')
          ? SdkRedaction.fromJson(m['redaction'], '$path.redaction')
          : null,
    );
  }

  /// Constant `schema_version` value for this type.
  static const schemaVersion = '1';

  /// JSON field `enabled`.
  final bool enabled;

  /// JSON field `config_ttl_s`.
  final int configTtlS;

  /// JSON field `min_sdk_version`.
  final String? minSdkVersion;

  /// JSON field `triggers`.
  final SdkTriggers triggers;

  /// JSON field `capture`.
  final SdkCapture capture;

  /// JSON field `upload_hosts`.
  final List<String> uploadHosts;

  /// JSON field `verification`.
  final bool? verification;

  /// JSON field `sdk_diagnostics`.
  final bool? sdkDiagnostics;

  /// JSON field `disabled_sdk_versions`.
  final List<String>? disabledSdkVersions;

  /// JSON field `redaction`.
  final SdkRedaction? redaction;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'schema_version': '1',
    'enabled': enabled,
    'config_ttl_s': configTtlS,
    'min_sdk_version': ?minSdkVersion,
    'triggers': triggers.toJson(),
    'capture': capture.toJson(),
    'upload_hosts': uploadHosts,
    'verification': ?verification,
    'sdk_diagnostics': ?sdkDiagnostics,
    'disabled_sdk_versions': ?disabledSdkVersions,
    if (redaction case final v?) 'redaction': v.toJson(),
  };
}

/// Generated from the `SdkDisabledEventV1` contract.
final class SdkDisabledEventV1 {
  /// Creates a [SdkDisabledEventV1]. Values are not validated; use [SdkDisabledEventV1.fromJson] for untrusted input.
  const SdkDisabledEventV1({
    required this.eventId,
    required this.sdkVersion,
    required this.platform,
    required this.buildMode,
    required this.reason,
    required this.health,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkDisabledEventV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'schema_version',
        'event_id',
        'sdk_version',
        'platform',
        'build_mode',
        'reason',
        'health',
      },
      required: const {
        'schema_version',
        'event_id',
        'sdk_version',
        'platform',
        'build_mode',
        'reason',
        'health',
      },
      strict: true,
    );
    readConst(m['schema_version'], '$path.schema_version', '1');
    return SdkDisabledEventV1(
      eventId: readString(m['event_id'], '$path.event_id', pattern: _re0),
      sdkVersion: readString(
        m['sdk_version'],
        '$path.sdk_version',
        maxLength: 32,
        pattern: _re9,
      ),
      platform: Platform.fromJson(m['platform'], '$path.platform'),
      buildMode: BuildMode.fromJson(m['build_mode'], '$path.build_mode'),
      reason: SdkDisabledReason.fromJson(m['reason'], '$path.reason'),
      health: SdkHealthV1.fromJson(m['health'], '$path.health'),
    );
  }

  /// Constant `schema_version` value for this type.
  static const schemaVersion = '1';

  /// JSON field `event_id`.
  final String eventId;

  /// JSON field `sdk_version`.
  final String sdkVersion;

  /// JSON field `platform`.
  final Platform platform;

  /// JSON field `build_mode`.
  final BuildMode buildMode;

  /// JSON field `reason`.
  final SdkDisabledReason reason;

  /// JSON field `health`.
  final SdkHealthV1 health;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'schema_version': '1',
    'event_id': eventId,
    'sdk_version': sdkVersion,
    'platform': platform.wire,
    'build_mode': buildMode.wire,
    'reason': reason.wire,
    'health': health.toJson(),
  };
}

/// Generated from the `SdkDisabledReason` contract enum.
enum SdkDisabledReason {
  /// Wire value `failures`.
  failures('failures');

  const SdkDisabledReason(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory SdkDisabledReason.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `SdkErrorClass` contract enum.
enum SdkErrorClass {
  /// Wire value `format`.
  format('format'),

  /// Wire value `state`.
  state('state'),

  /// Wire value `argument`.
  argument('argument'),

  /// Wire value `range`.
  range('range'),

  /// Wire value `type`.
  type('type'),

  /// Wire value `unsupported`.
  unsupported('unsupported'),

  /// Wire value `timeout`.
  timeout('timeout'),

  /// Wire value `io`.
  io('io'),

  /// Wire value `http`.
  http('http'),

  /// Wire value `platform`.
  platform('platform'),

  /// Wire value `other`.
  other('other');

  const SdkErrorClass(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory SdkErrorClass.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}

/// Generated from the `SdkFailure` contract.
final class SdkFailure {
  /// Creates a [SdkFailure]. Values are not validated; use [SdkFailure.fromJson] for untrusted input.
  const SdkFailure({
    required this.operation,
    required this.errorClass,
    required this.count,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkFailure.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'operation', 'error_class', 'count'},
      required: const {'operation', 'error_class', 'count'},
      strict: true,
    );
    return SdkFailure(
      operation: readString(
        m['operation'],
        '$path.operation',
        minLength: 1,
        maxLength: 64,
        pattern: _re10,
      ),
      errorClass: SdkErrorClass.fromJson(m['error_class'], '$path.error_class'),
      count: readInt(m['count'], '$path.count', min: 1, max: 1000),
    );
  }

  /// JSON field `operation`.
  final String operation;

  /// JSON field `error_class`.
  final SdkErrorClass errorClass;

  /// JSON field `count`.
  final int count;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'operation': operation,
    'error_class': errorClass.wire,
    'count': count,
  };
}

/// Generated from the `SdkHealthV1` contract.
final class SdkHealthV1 {
  /// Creates a [SdkHealthV1]. Values are not validated; use [SdkHealthV1.fromJson] for untrusted input.
  const SdkHealthV1({
    required this.failures,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkHealthV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'failures'},
      required: const {'failures'},
      strict: true,
    );
    return SdkHealthV1(
      failures: readList(
        m['failures'],
        '$path.failures',
        SdkFailure.fromJson,
        minItems: 1,
        maxItems: 10,
      ),
    );
  }

  /// JSON field `failures`.
  final List<SdkFailure> failures;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'failures': [for (final e in failures) e.toJson()],
  };
}

/// Generated from the `SdkRedaction` contract.
final class SdkRedaction {
  /// Creates a [SdkRedaction]. Values are not validated; use [SdkRedaction.fromJson] for untrusted input.
  const SdkRedaction({
    required this.headers,
    required this.keys,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkRedaction.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'headers', 'keys'},
      required: const {'headers', 'keys'},
      strict: false,
    );
    return SdkRedaction(
      headers: readList(
        m['headers'],
        '$path.headers',
        (e, p) => readString(e, p, pattern: _re11),
        maxItems: 50,
      ),
      keys: readList(
        m['keys'],
        '$path.keys',
        (e, p) => readString(e, p, pattern: _re11),
        maxItems: 50,
      ),
    );
  }

  /// JSON field `headers`.
  final List<String> headers;

  /// JSON field `keys`.
  final List<String> keys;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'headers': headers,
    'keys': keys,
  };
}

/// Generated from the `SdkTriggers` contract.
final class SdkTriggers {
  /// Creates a [SdkTriggers]. Values are not validated; use [SdkTriggers.fromJson] for untrusted input.
  const SdkTriggers({
    required this.shake,
    required this.button,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkTriggers.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'shake', 'button'},
      required: const {'shake', 'button'},
      strict: false,
    );
    return SdkTriggers(
      shake: readBool(m['shake'], '$path.shake'),
      button: readBool(m['button'], '$path.button'),
    );
  }

  /// JSON field `shake`.
  final bool shake;

  /// JSON field `button`.
  final bool button;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'shake': shake,
    'button': button,
  };
}

/// Generated from the `SdkVersionBlocksV1` contract.
final class SdkVersionBlocksV1 {
  /// Creates a [SdkVersionBlocksV1]. Values are not validated; use [SdkVersionBlocksV1.fromJson] for untrusted input.
  const SdkVersionBlocksV1({
    required this.disabledSdkVersions,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory SdkVersionBlocksV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'schema_version', 'disabled_sdk_versions'},
      required: const {'schema_version', 'disabled_sdk_versions'},
      strict: false,
    );
    readConst(m['schema_version'], '$path.schema_version', '1');
    return SdkVersionBlocksV1(
      disabledSdkVersions: readList(
        m['disabled_sdk_versions'],
        '$path.disabled_sdk_versions',
        (e, p) => readString(e, p, maxLength: 32, pattern: _re9),
        maxItems: 20,
      ),
    );
  }

  /// Constant `schema_version` value for this type.
  static const schemaVersion = '1';

  /// JSON field `disabled_sdk_versions`.
  final List<String> disabledSdkVersions;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'schema_version': '1',
    'disabled_sdk_versions': disabledSdkVersions,
  };
}

/// Generated from the `ShorebirdDeliveredV1` contract.
final class ShorebirdDeliveredV1 {
  /// Creates a [ShorebirdDeliveredV1]. Values are not validated; use [ShorebirdDeliveredV1.fromJson] for untrusted input.
  const ShorebirdDeliveredV1({
    required this.attemptId,
    required this.track,
    required this.patchNumber,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ShorebirdDeliveredV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'attempt_id', 'track', 'patch_number'},
      required: const {'attempt_id', 'track', 'patch_number'},
      strict: false,
    );
    return ShorebirdDeliveredV1(
      attemptId: readString(m['attempt_id'], '$path.attempt_id', pattern: _re0),
      track: readString(
        m['track'],
        '$path.track',
        minLength: 1,
        maxLength: 100,
      ),
      patchNumber: readInt(
        m['patch_number'],
        '$path.patch_number',
        min: 1,
        max: 1000000,
      ),
    );
  }

  /// JSON field `attempt_id`.
  final String attemptId;

  /// JSON field `track`.
  final String track;

  /// JSON field `patch_number`.
  final int patchNumber;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'attempt_id': attemptId,
    'track': track,
    'patch_number': patchNumber,
  };
}

/// Generated from the `ShorebirdFix` contract.
final class ShorebirdFix {
  /// Creates a [ShorebirdFix]. Values are not validated; use [ShorebirdFix.fromJson] for untrusted input.
  const ShorebirdFix({
    required this.attemptId,
    required this.reportId,
    required this.track,
    required this.releaseVersion,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ShorebirdFix.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'attempt_id', 'report_id', 'track', 'release_version'},
      required: const {'attempt_id', 'report_id', 'track', 'release_version'},
      strict: false,
    );
    return ShorebirdFix(
      attemptId: readString(m['attempt_id'], '$path.attempt_id', pattern: _re0),
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
      track: readString(
        m['track'],
        '$path.track',
        minLength: 1,
        maxLength: 100,
      ),
      releaseVersion: readString(
        m['release_version'],
        '$path.release_version',
        pattern: _re12,
      ),
    );
  }

  /// JSON field `attempt_id`.
  final String attemptId;

  /// JSON field `report_id`.
  final String reportId;

  /// JSON field `track`.
  final String track;

  /// JSON field `release_version`.
  final String releaseVersion;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'attempt_id': attemptId,
    'report_id': reportId,
    'track': track,
    'release_version': releaseVersion,
  };
}

/// Generated from the `ShorebirdFixesV1` contract.
final class ShorebirdFixesV1 {
  /// Creates a [ShorebirdFixesV1]. Values are not validated; use [ShorebirdFixesV1.fromJson] for untrusted input.
  const ShorebirdFixesV1({
    required this.fixes,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory ShorebirdFixesV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'fixes'},
      required: const {'fixes'},
      strict: false,
    );
    return ShorebirdFixesV1(
      fixes: readList(
        m['fixes'],
        '$path.fixes',
        ShorebirdFix.fromJson,
        maxItems: 50,
      ),
    );
  }

  /// JSON field `fixes`.
  final List<ShorebirdFix> fixes;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'fixes': [for (final e in fixes) e.toJson()],
  };
}

/// Generated from the `TapLineV1` contract.
final class TapLineV1 extends LogEntryV1 {
  /// Creates a [TapLineV1]. Values are not validated; use [TapLineV1.fromJson] for untrusted input.
  const TapLineV1({
    required this.ts,
    required this.target,
    this.screen,
    this.label,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory TapLineV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'kind', 'ts', 'screen', 'target', 'label'},
      required: const {'kind', 'ts', 'target'},
      strict: true,
    );
    readConst(m['kind'], '$path.kind', 'tap');
    return TapLineV1(
      ts: readString(m['ts'], '$path.ts', pattern: _re3),
      screen: m.containsKey('screen')
          ? readString(
              m['screen'],
              '$path.screen',
              minLength: 1,
              maxLength: 128,
              pattern: _re6,
            )
          : null,
      target: readString(
        m['target'],
        '$path.target',
        minLength: 1,
        maxLength: 128,
        pattern: _re6,
      ),
      label: m.containsKey('label')
          ? readString(
              m['label'],
              '$path.label',
              maxLength: 100,
              pattern: _re13,
            )
          : null,
    );
  }

  /// Constant `kind` value for this type.
  static const kind = 'tap';

  /// JSON field `ts`.
  final String ts;

  /// JSON field `screen`.
  final String? screen;

  /// JSON field `target`.
  final String target;

  /// JSON field `label`.
  final String? label;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'kind': 'tap',
    'ts': ts,
    'screen': ?screen,
    'target': target,
    'label': ?label,
  };
}

/// Generated from the `TextShape` contract.
final class TextShape extends AnnotationShape {
  /// Creates a [TextShape]. Values are not validated; use [TextShape.fromJson] for untrusted input.
  const TextShape({
    required this.at,
    required this.text,
    required this.color,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory TextShape.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'type', 'at', 'text', 'color'},
      required: const {'type', 'at', 'text', 'color'},
      strict: true,
    );
    readConst(m['type'], '$path.type', 'text');
    return TextShape(
      at: NormalizedPoint.fromJson(m['at'], '$path.at'),
      text: readString(m['text'], '$path.text', minLength: 1, maxLength: 500),
      color: readString(m['color'], '$path.color', pattern: _re1),
    );
  }

  /// Constant `type` value for this type.
  static const type = 'text';

  /// JSON field `at`.
  final NormalizedPoint at;

  /// JSON field `text`.
  final String text;

  /// JSON field `color`.
  final String color;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  @override
  Map<String, Object?> toJson() => {
    'type': 'text',
    'at': at.toJson(),
    'text': text,
    'color': color,
  };
}

/// Generated from the `VerificationAnswerV1` contract.
final class VerificationAnswerV1 {
  /// Creates a [VerificationAnswerV1]. Values are not validated; use [VerificationAnswerV1.fromJson] for untrusted input.
  const VerificationAnswerV1({
    required this.result,
    this.note,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory VerificationAnswerV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {'result', 'note'},
      required: const {'result'},
      strict: false,
    );
    return VerificationAnswerV1(
      result: VerificationResult.fromJson(m['result'], '$path.result'),
      note: m.containsKey('note')
          ? readString(m['note'], '$path.note', minLength: 1, maxLength: 2000)
          : null,
    );
  }

  /// JSON field `result`.
  final VerificationResult result;

  /// JSON field `note`.
  final String? note;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'result': result.wire,
    'note': ?note,
  };
}

/// Generated from the `VerificationPendingV1` contract.
final class VerificationPendingV1 {
  /// Creates a [VerificationPendingV1]. Values are not validated; use [VerificationPendingV1.fromJson] for untrusted input.
  const VerificationPendingV1({
    required this.attemptId,
    required this.reportId,
    required this.delivery,
    required this.description,
    required this.hasScreenshot,
    this.track,
    this.patchNumber,
    this.buildUrl,
    this.reportedBuildNumber,
  });

  /// Parses and validates untrusted JSON; throws [ContractViolation] with a JSON path on failure.
  factory VerificationPendingV1.fromJson(Object? json, [String path = r'$']) {
    final m = readObject(
      json,
      path,
      known: const {
        'attempt_id',
        'report_id',
        'delivery',
        'track',
        'patch_number',
        'build_url',
        'description',
        'reported_build_number',
        'has_screenshot',
      },
      required: const {
        'attempt_id',
        'report_id',
        'delivery',
        'description',
        'has_screenshot',
      },
      strict: false,
    );
    return VerificationPendingV1(
      attemptId: readString(m['attempt_id'], '$path.attempt_id', pattern: _re0),
      reportId: readString(m['report_id'], '$path.report_id', pattern: _re5),
      delivery: FixDelivery.fromJson(m['delivery'], '$path.delivery'),
      track: m.containsKey('track')
          ? readString(m['track'], '$path.track', minLength: 1, maxLength: 100)
          : null,
      patchNumber: m.containsKey('patch_number')
          ? readInt(
              m['patch_number'],
              '$path.patch_number',
              min: 1,
              max: 1000000,
            )
          : null,
      buildUrl: m.containsKey('build_url')
          ? readString(
              m['build_url'],
              '$path.build_url',
              maxLength: 500,
              pattern: _re14,
            )
          : null,
      description: readString(
        m['description'],
        '$path.description',
        minLength: 1,
        maxLength: 5000,
      ),
      reportedBuildNumber: m.containsKey('reported_build_number')
          ? readString(
              m['reported_build_number'],
              '$path.reported_build_number',
              minLength: 1,
              maxLength: 64,
            )
          : null,
      hasScreenshot: readBool(m['has_screenshot'], '$path.has_screenshot'),
    );
  }

  /// JSON field `attempt_id`.
  final String attemptId;

  /// JSON field `report_id`.
  final String reportId;

  /// JSON field `delivery`.
  final FixDelivery delivery;

  /// JSON field `track`.
  final String? track;

  /// JSON field `patch_number`.
  final int? patchNumber;

  /// JSON field `build_url`.
  final String? buildUrl;

  /// JSON field `description`.
  final String description;

  /// JSON field `reported_build_number`.
  final String? reportedBuildNumber;

  /// JSON field `has_screenshot`.
  final bool hasScreenshot;

  /// Serialises to JSON-compatible values; absent optional fields are omitted.
  Map<String, Object?> toJson() => {
    'attempt_id': attemptId,
    'report_id': reportId,
    'delivery': delivery.wire,
    'track': ?track,
    'patch_number': ?patchNumber,
    'build_url': ?buildUrl,
    'description': description,
    'reported_build_number': ?reportedBuildNumber,
    'has_screenshot': hasScreenshot,
  };
}

/// Generated from the `VerificationResult` contract enum.
enum VerificationResult {
  /// Wire value `fixed`.
  fixed('fixed'),

  /// Wire value `still_broken`.
  stillBroken('still_broken');

  const VerificationResult(this.wire);

  /// Parses the wire value; throws [ContractViolation] on anything else.
  factory VerificationResult.fromJson(Object? json, [String path = r'$']) =>
      readEnum(json, path, values, (e) => e.wire);

  /// The exact string sent on the wire.
  final String wire;

  /// Serialises to the wire value.
  String toJson() => wire;
}
