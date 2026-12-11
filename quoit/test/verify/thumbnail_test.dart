import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/verify/thumbnail.dart';

import 'pngs.dart';

/// The verification card's screenshot is decoded small and checked first.
void main() {
  testWidgets('decodes a screenshot small', (tester) async {
    final image = await tester.runAsync(
      () => decodeThumbnail(smallPng, width: 20),
    );
    expect(image, isNotNull);
    expect((image!.width, image.height), (20, 40));
    image.dispose();
  });

  testWidgets('never upscales', (tester) async {
    final image = await tester.runAsync(() => decodeThumbnail(smallPng));
    expect(image?.width, 40);
    image?.dispose();
  });

  testWidgets('refuses an image declaring a huge size, before decoding it', (
    tester,
  ) async {
    expect(await tester.runAsync(() => decodeThumbnail(hugePng)), isNull);
  });

  testWidgets('refuses anything that is not PNG, JPEG or WebP', (tester) async {
    final gif = Uint8List.fromList('GIF89a....'.codeUnits);
    expect(await tester.runAsync(() => decodeThumbnail(gif)), isNull);
    expect(await tester.runAsync(() => decodeThumbnail(Uint8List(0))), isNull);
    final broken = Uint8List.fromList([...smallPng.take(20)]);
    expect(await tester.runAsync(() => decodeThumbnail(broken)), isNull);
  });
}
