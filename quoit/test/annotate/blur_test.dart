import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/annotate/blur.dart';

/// 200x200 checkerboard of 2 px black/white squares (fine text-like detail).
Future<ui.Image> _checker() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final white = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
  final black = ui.Paint()..color = const ui.Color(0xFF000000);
  for (var y = 0; y < 200; y += 2) {
    for (var x = 0; x < 200; x += 2) {
      canvas.drawRect(
        ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 2, 2),
        (x + y) % 4 == 0 ? white : black,
      );
    }
  }
  return recorder.endRecording().toImage(200, 200);
}

int _px(ByteData d, int w, int x, int y) => d.getUint32((y * w + x) * 4);

void main() {
  testWidgets('burned area keeps no original pixel; outside is unchanged', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final source = await _checker();
      const area = ui.Rect.fromLTWH(20, 20, 120, 100);
      final burned = await burnBlur(source, [area], 1);
      final before = (await source.toByteData())!;
      final after = (await burned.toByteData())!;

      final inside = <int>{};
      for (var y = 20; y < 120; y++) {
        for (var x = 20; x < 140; x++) {
          inside.add(_px(after, 200, x, y));
        }
      }
      const black = 0x000000FF; // RGBA
      const white = 0xFFFFFFFF;
      expect(inside.contains(black) || inside.contains(white), isFalse);
      // One solid colour: no block structure to match against.
      expect(inside, hasLength(1));

      for (final (x, y) in [(5, 5), (150, 150), (19, 60), (140, 60)]) {
        expect(
          _px(after, 200, x, y),
          _px(before, 200, x, y),
          reason: '($x,$y)',
        );
      }
      source.dispose();
      burned.dispose();
    });
  });
}
