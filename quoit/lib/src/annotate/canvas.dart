import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/annotate/shapes.dart';

/// Annotation tools.
@internal
enum AnnotationTool {
  /// Freehand.
  pen('Pen'),

  /// Arrow.
  arrow('Arrow'),

  /// Rectangle outline.
  box('Box'),

  /// Area hidden in the uploaded screenshot.
  blur('Blur'),

  /// Text label.
  text('Text');

  const AnnotationTool(this.label);

  /// Name for the toolbar's tooltip and screen readers.
  final String label;
}

/// The screenshot, letterboxed, with annotations drawn on top.
@internal
class AnnotationCanvas extends StatefulWidget {
  /// Creates the canvas.
  const AnnotationCanvas({
    required this.image,
    required this.logicalSize,
    required this.pixelRatio,
    required this.shapes,
    required this.tool,
    required this.color,
    required this.onShape,
    required this.onTextAt,
    required this.enabled,
    super.key,
  });

  /// Masked screenshot.
  final ui.Image image;

  /// Its size in logical pixels; shapes use these coordinates.
  final Size logicalSize;

  /// Image pixels per logical pixel.
  final double pixelRatio;

  /// Finished shapes.
  final List<Shape> shapes;

  /// Active tool.
  final AnnotationTool tool;

  /// Active colour.
  final Color color;

  /// A shape was completed.
  final ValueChanged<Shape> onShape;

  /// The text tool was used at this point (logical pixels).
  final ValueChanged<Offset> onTextAt;

  /// False when no more shapes may be added.
  final bool enabled;

  /// Where the image is drawn inside [area], scaled to fit.
  static Rect fittedRect(Size logicalSize, Size area) {
    final fitted = applyBoxFit(BoxFit.contain, logicalSize, area);
    return Alignment.center.inscribe(fitted.destination, Offset.zero & area);
  }

  @override
  State<AnnotationCanvas> createState() => _AnnotationCanvasState();
}

class _AnnotationCanvasState extends State<AnnotationCanvas> {
  Shape? _drawing;
  Offset? _start;
  Rect _dest = Rect.zero;

  /// Pointer position (canvas local) to screenshot logical pixels, clamped.
  Offset _toImage(Offset local) {
    final scale = _dest.width / widget.logicalSize.width;
    final p = (local - _dest.topLeft) / scale;
    return Offset(
      p.dx.clamp(0, widget.logicalSize.width),
      p.dy.clamp(0, widget.logicalSize.height),
    );
  }

  void _panStart(DragStartDetails d) {
    if (!widget.enabled || widget.tool == AnnotationTool.text) return;
    final p = _toImage(d.localPosition);
    _start = p;
    setState(() {
      _drawing = switch (widget.tool) {
        AnnotationTool.pen => PenStroke(widget.color)..add(p),
        AnnotationTool.arrow => ArrowAnnotation(widget.color, p, p),
        AnnotationTool.box => BoxAnnotation(
          widget.color,
          Rect.fromPoints(p, p),
        ),
        AnnotationTool.blur => BlurAnnotation(Rect.fromPoints(p, p)),
        AnnotationTool.text => null,
      };
    });
  }

  void _panUpdate(DragUpdateDetails d) {
    final start = _start;
    final drawing = _drawing;
    if (start == null || drawing == null) return;
    final p = _toImage(d.localPosition);
    setState(() {
      _drawing = switch (drawing) {
        final PenStroke s => s..add(p),
        ArrowAnnotation() => ArrowAnnotation(widget.color, start, p),
        BoxAnnotation() => BoxAnnotation(
          widget.color,
          Rect.fromPoints(start, p),
        ),
        BlurAnnotation() => BlurAnnotation(Rect.fromPoints(start, p)),
        TextAnnotation() => drawing,
      };
    });
  }

  void _panEnd([DragEndDetails? _]) {
    final drawing = _drawing;
    setState(() {
      _drawing = null;
      _start = null;
    });
    // Only shapes that are valid under the contract are kept.
    if (drawing != null && drawing.toContract(widget.logicalSize) != null) {
      widget.onShape(drawing);
    }
  }

  void _tapUp(TapUpDetails d) {
    if (!widget.enabled || widget.tool != AnnotationTool.text) return;
    widget.onTextAt(_toImage(d.localPosition));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _dest = AnnotationCanvas.fittedRect(
          widget.logicalSize,
          constraints.biggest,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Start shapes where the finger landed, not where the drag was
          // recognised (~18 px later).
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: _panStart,
          onPanUpdate: _panUpdate,
          onPanEnd: _panEnd,
          onPanCancel: _panEnd,
          onTapUp: _tapUp,
          child: CustomPaint(
            size: constraints.biggest,
            painter: AnnotationPainter(
              image: widget.image,
              logicalSize: widget.logicalSize,
              pixelRatio: widget.pixelRatio,
              dest: _dest,
              shapes: [...widget.shapes, ?_drawing],
            ),
          ),
        );
      },
    );
  }
}

/// Paints the screenshot and shapes. Blur is previewed with a Gaussian
/// filter; the uploaded image gets an irreversible mosaic instead.
@internal
class AnnotationPainter extends CustomPainter {
  /// Creates the painter.
  AnnotationPainter({
    required this.image,
    required this.logicalSize,
    required this.pixelRatio,
    required this.dest,
    required this.shapes,
  });

  /// Screenshot.
  final ui.Image image;

  /// Screenshot logical size.
  final Size logicalSize;

  /// Image pixels per logical pixel.
  final double pixelRatio;

  /// Where the image is drawn.
  final Rect dest;

  /// Shapes to draw, in logical pixels of the screenshot.
  final List<Shape> shapes;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      dest,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final scale = dest.width / logicalSize.width;
    canvas
      ..save()
      ..clipRect(dest)
      ..translate(dest.left, dest.top)
      ..scale(scale);
    for (final shape in shapes) {
      _paintShape(canvas, shape);
    }
    canvas.restore();
  }

  void _paintShape(Canvas canvas, Shape shape) {
    final stroke = Paint()
      ..color = shape.color
      ..strokeWidth = defaultStrokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (shape) {
      case PenStroke(:final points):
        if (points.length < 2) return;
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (final p in points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, stroke);
      case ArrowAnnotation(:final from, :final to):
        canvas.drawLine(from, to, stroke);
        final v = to - from;
        if (v.distance < 1) return;
        final dir = v / v.distance;
        final normal = Offset(-dir.dy, dir.dx);
        const head = 16.0;
        canvas
          ..drawLine(to, to - dir * head + normal * head * 0.6, stroke)
          ..drawLine(to, to - dir * head - normal * head * 0.6, stroke);
      case BoxAnnotation(:final rect):
        canvas.drawRect(rect, stroke);
      case BlurAnnotation(:final rect):
        canvas
          ..save()
          ..clipRect(rect)
          ..drawImageRect(
            image,
            Rect.fromLTRB(
              rect.left * pixelRatio,
              rect.top * pixelRatio,
              rect.right * pixelRatio,
              rect.bottom * pixelRatio,
            ).inflate(24 * pixelRatio),
            rect.inflate(24),
            Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          )
          ..restore()
          // Tint and border so the area is visible even over plain
          // background, where the blur itself changes nothing.
          ..drawRect(rect, Paint()..color = const Color(0x33000000))
          ..drawRect(
            rect,
            Paint()
              ..color = const Color(0xCC000000)
              ..strokeWidth = 1.5
              ..style = PaintingStyle.stroke,
          );
      case TextAnnotation(:final at, :final text):
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              color: shape.color,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: logicalSize.width - at.dx);
        final box = (at & painter.size).inflate(4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(4)),
          Paint()..color = const Color(0xE6FFFFFF),
        );
        painter
          ..paint(canvas, at)
          ..dispose();
    }
  }

  @override
  bool shouldRepaint(AnnotationPainter old) => true;
}
