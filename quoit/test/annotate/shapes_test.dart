import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/annotate/shapes.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

const _size = Size(400, 800); // non-square on purpose

void main() {
  test('colours use the contract form #RRGGBBAA', () {
    expect(rgba(const Color(0xFFE53935)), '#E53935FF');
    expect(rgba(const Color(0x80112233)), '#11223380');
  });

  test('points are normalised and clamped', () {
    final p = normalisePoint(const Offset(200, 900), _size);
    expect((p.x, p.y), (0.5, 1.0));
  });

  test('invalid shapes produce nothing', () {
    expect(
      PenStroke(const Color(0xFF000000), [Offset.zero]).toContract(_size),
      isNull,
    );
    expect(
      const ArrowAnnotation(
        Color(0xFF000000),
        Offset(5, 5),
        Offset(5.5, 5),
      ).toContract(_size),
      isNull,
    );
    expect(
      const BoxAnnotation(
        Color(0xFF000000),
        Rect.fromLTWH(10, 10, 0.5, 40),
      ).toContract(_size),
      isNull,
    );
    expect(
      const TextAnnotation(
        Color(0xFF000000),
        Offset.zero,
        '   ',
      ).toContract(_size),
      isNull,
    );
  });

  test('simplification keeps endpoints and drops collinear points', () {
    final line = [for (var i = 0; i <= 100; i++) Offset(i.toDouble(), 0)];
    expect(simplify(line, 1), [line.first, line.last]);
  });

  test('a huge noisy stroke is simplified to the contract limit', () {
    final stroke = PenStroke(const Color(0xFF000000));
    for (var i = 0; i < maxRawPenPoints + 500; i++) {
      // Zig-zag that defeats a small tolerance.
      stroke.add(Offset(i * 0.05, (i.isEven ? 0 : 6).toDouble()));
    }
    expect(stroke.points, hasLength(maxRawPenPoints), reason: 'raw bound');
    final shape = stroke.toContract(const Size(1000, 1000))!;
    expect(shape.points.length, inInclusiveRange(2, maxPenPoints));
  });

  test('every tool round-trips through AnnotationsDocumentV1', () {
    const red = Color(0xFFE53935);
    final shapes = <Shape>[
      PenStroke(red, const [Offset(10, 10), Offset(50, 80), Offset(90, 20)]),
      const ArrowAnnotation(red, Offset(10, 10), Offset(200, 300)),
      const BoxAnnotation(red, Rect.fromLTWH(20, 20, 100, 50)),
      const BlurAnnotation(Rect.fromLTWH(-10, 700, 100, 200)),
      const TextAnnotation(red, Offset(30, 40), '  wrong total  '),
    ].map((s) => s.toContract(_size)).nonNulls.toList();
    expect(shapes, hasLength(5));
    final doc = c.AnnotationsDocumentV1(
      canvasAssetId: '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
      shapes: shapes,
    );
    expect(
      c.AnnotationsDocumentV1.fromJson(doc.toJson()).toJson(),
      doc.toJson(),
    );
    expect((shapes.last as c.TextShape).text, 'wrong total');
  });

  test('labels are cut on grapheme boundaries within the UTF-16 limit', () {
    final emoji = '😀' * 300; // 600 UTF-16 code units
    final cut = truncateUtf16(emoji, maxTextLength);
    expect(cut.length, lessThanOrEqualTo(maxTextLength));
    expect(cut, '😀' * 250, reason: 'no half emoji');
    final family = '👨‍👩‍👧' * 100; // 8 code units each
    expect(truncateUtf16(family, 20), '👨‍👩‍👧👨‍👩‍👧');
    final shape = TextAnnotation(
      const Color(0xFF000000),
      Offset.zero,
      emoji,
    ).toContract(_size)!;
    expect(c.TextShape.fromJson(shape.toJson()).text.length, 500);
  });
}
