import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/annotate/canvas.dart';

/// Toolbar glyphs, drawn as paths: the host app may not bundle the Material
/// icon font, and an icon from it would then show as an empty box.
@internal
enum ToolGlyph {
  /// Freehand line.
  pen,

  /// Arrow.
  arrow,

  /// Rectangle outline.
  box,

  /// Checkered square: the area is hidden in the upload.
  blur,

  /// Letter T.
  text,

  /// Curved arrow back.
  undo,

  /// A cross: close.
  close,

  /// A tick: done.
  check;

  /// The glyph of an annotation tool.
  static ToolGlyph of(AnnotationTool tool) => switch (tool) {
    AnnotationTool.pen => pen,
    AnnotationTool.arrow => arrow,
    AnnotationTool.box => box,
    AnnotationTool.blur => blur,
    AnnotationTool.text => text,
  };
}

/// A [ToolGlyph] in the ambient [IconTheme] colour and size.
@internal
class ToolIcon extends StatelessWidget {
  /// Creates the icon.
  const ToolIcon(this.glyph, {super.key});

  /// What to draw.
  final ToolGlyph glyph;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = theme.size ?? 24;
    return CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(glyph, theme.color ?? const Color(0xFF000000)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);

  final ToolGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 24 x 24 grid.
    canvas.scale(size.width / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rect = RRect.fromLTRBR(4, 6, 20, 18, const Radius.circular(2));
    switch (glyph) {
      case ToolGlyph.pen:
        canvas.drawPath(
          Path()
            ..moveTo(4, 16)
            ..cubicTo(8, 4, 12, 22, 16, 10)
            ..quadraticBezierTo(17.5, 6, 20, 7),
          stroke,
        );
      case ToolGlyph.arrow:
        canvas.drawPath(
          Path()
            ..moveTo(5, 19)
            ..lineTo(19, 5)
            ..moveTo(11, 5)
            ..lineTo(19, 5)
            ..lineTo(19, 13),
          stroke,
        );
      case ToolGlyph.box:
        canvas.drawRRect(rect, stroke);
      case ToolGlyph.blur:
        // A checkerboard reads as "pixelated" / hidden, unlike a plain box.
        final fill = Paint()..color = color.withValues(alpha: 0.55);
        canvas
          ..save()
          ..clipRRect(rect);
        for (var row = 0; row < 3; row++) {
          for (var col = 0; col < 4; col++) {
            if ((row + col).isEven) {
              canvas.drawRect(
                Rect.fromLTWH(4 + col * 4.0, 6 + row * 4.0, 4, 4),
                fill,
              );
            }
          }
        }
        canvas
          ..restore()
          ..drawRRect(rect, stroke);
      case ToolGlyph.text:
        canvas.drawPath(
          Path()
            ..moveTo(5, 6)
            ..lineTo(19, 6)
            ..moveTo(12, 6)
            ..lineTo(12, 19),
          stroke,
        );
      case ToolGlyph.undo:
        canvas.drawPath(
          Path()
            ..moveTo(9, 9)
            ..lineTo(15, 9)
            ..arcToPoint(const Offset(15, 19), radius: const Radius.circular(5))
            ..lineTo(8, 19)
            ..moveTo(12, 5)
            ..lineTo(8, 9)
            ..lineTo(12, 13),
          stroke,
        );
      case ToolGlyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(5, 12.5)
            ..lineTo(10, 17.5)
            ..lineTo(19, 7.5),
          stroke,
        );
      case ToolGlyph.close:
        canvas.drawPath(
          Path()
            ..moveTo(7, 7)
            ..lineTo(17, 17)
            ..moveTo(17, 7)
            ..lineTo(7, 17),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
