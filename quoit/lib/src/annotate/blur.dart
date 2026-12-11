import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:meta/meta.dart';

/// Burns [rects] (logical pixels) into [image]: each area becomes one solid
/// colour, the average of its pixels, computed on the CPU so no original
/// pixel survives. Not a mosaic: block averages of short text in a known font
/// (a PIN, a one-time code) can be matched against candidate renderings.
///
/// Returns a new image; the caller still owns and disposes [image].
@internal
Future<ui.Image> burnBlur(
  ui.Image image,
  List<ui.Rect> rects,
  double pixelRatio,
) async {
  final data = await image.toByteData();
  if (data == null) throw StateError('could not read screenshot pixels');
  final w = image.width;
  final h = image.height;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawImage(image, ui.Offset.zero, ui.Paint());
  for (final logical in rects) {
    final r = ui.Rect.fromLTRB(
      (logical.left * pixelRatio).floorToDouble().clamp(0, w.toDouble()),
      (logical.top * pixelRatio).floorToDouble().clamp(0, h.toDouble()),
      (logical.right * pixelRatio).ceilToDouble().clamp(0, w.toDouble()),
      (logical.bottom * pixelRatio).ceilToDouble().clamp(0, h.toDouble()),
    );
    if (r.isEmpty) continue;
    canvas.drawRect(
      r,
      ui.Paint()
        ..color = _average(
          data,
          w,
          r.left.toInt(),
          r.top.toInt(),
          r.right.toInt(),
          r.bottom.toInt(),
        ),
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(w, h);
  } finally {
    picture.dispose();
  }
}

ui.Color _average(ByteData d, int width, int x0, int y0, int x1, int y1) {
  var r = 0;
  var g = 0;
  var b = 0;
  var n = 0;
  for (var y = y0; y < y1; y++) {
    var i = (y * width + x0) * 4;
    for (var x = x0; x < x1; x++, i += 4) {
      r += d.getUint8(i);
      g += d.getUint8(i + 1);
      b += d.getUint8(i + 2);
      n++;
    }
  }
  if (n == 0) return const ui.Color(0xFF000000);
  return ui.Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
}
