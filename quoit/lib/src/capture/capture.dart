import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/capture/host_stack.dart';
import 'package:quoit/src/capture/masking.dart';
import 'package:quoit_contracts/quoit_contracts.dart';

/// Screenshots are rendered at most at this pixel ratio (ADR, M1 plan).
@internal
const maxCapturePixelRatio = 2.0;

/// A masked screenshot of the host app. Owns [image]; call [dispose].
@internal
final class Capture {
  /// Creates a capture.
  Capture({
    required this.image,
    required this.logicalSize,
    required this.pixelRatio,
    required this.regions,
  });

  /// The screenshot with every masked region painted black.
  final ui.Image image;

  /// Host size in logical pixels.
  final Size logicalSize;

  /// Pixels per logical pixel in [image].
  final double pixelRatio;

  /// What was masked, for the manifest's redaction info.
  final List<MaskedRegion> regions;

  /// Releases the image.
  void dispose() => image.dispose();
}

/// Captures the host app below [stack] and masks it on the device.
///
/// Must be called between frames (scheduler idle or post-frame), so the
/// layer being rasterised and the layout used for mask rects are the same
/// frame. The unmasked image never leaves this function.
@internal
Future<Capture> captureMasked({
  required RenderHostStack stack,
  required Element hostElement,
  required Set<Type> selectors,
  required double devicePixelRatio,
}) async {
  final host = stack.host!;
  final size = host.size;
  final ratio = math.min(devicePixelRatio, maxCapturePixelRatio);

  // Start rasterising, then read layout in the same synchronous turn.
  final rawFuture = stack.captureHost(ratio);
  final targets = capRegions(findMaskTargets(hostElement, host, selectors));
  final raw = await rawFuture;

  final ui.Image masked;
  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawImage(raw, Offset.zero, Paint());
    final black = Paint()..color = const Color(0xFF000000);
    for (final t in targets) {
      final r = t.rect;
      // Expand to whole pixels so antialiasing never leaves a lighter edge.
      canvas.drawRect(
        Rect.fromLTRB(
          (r.left * ratio).floorToDouble(),
          (r.top * ratio).floorToDouble(),
          (r.right * ratio).ceilToDouble(),
          (r.bottom * ratio).ceilToDouble(),
        ),
        black,
      );
    }
    final picture = recorder.endRecording();
    try {
      masked = await picture.toImage(raw.width, raw.height);
    } finally {
      picture.dispose();
    }
  } finally {
    raw.dispose();
  }
  return Capture(
    image: masked,
    logicalSize: size,
    pixelRatio: ratio,
    regions: [for (final t in targets) toMaskedRegion(t, size)],
  );
}
