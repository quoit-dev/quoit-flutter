import 'dart:ui';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:meta/meta.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Contract limits (manifest v1).
@internal
const int maxShapes = c.ContractLimits.maxAnnotationShapes;

/// Most points a pen stroke may have after simplification.
@internal
const int maxPenPoints = c.ContractLimits.maxPenPoints;

/// Raw points collected per stroke while dragging; later ones are dropped.
@internal
const maxRawPenPoints = 8000;

/// Longest text annotation.
@internal
const int maxTextLength = c.ContractLimits.maxTextShape;

/// Stroke width, in logical pixels of the screenshot (contract `stroke_width`).
@internal
const defaultStrokeWidth = 4.0;

/// An annotation being edited. Coordinates are logical pixels of the
/// screenshot; [toContract] normalises them.
@internal
sealed class Shape {
  const Shape(this.color);

  /// Drawing colour.
  final Color color;

  /// The contract form, normalised to [size], or null if the shape is not
  /// valid under the contract (e.g. a single-point stroke or empty text).
  c.AnnotationShape? toContract(Size size);
}

/// Freehand stroke.
@internal
final class PenStroke extends Shape {
  /// Creates a stroke.
  PenStroke(super.color, [List<Offset>? points]) : points = points ?? [];

  /// Raw points in logical pixels.
  final List<Offset> points;

  /// Adds a point unless the stroke is already at [maxRawPenPoints].
  void add(Offset p) {
    if (points.length < maxRawPenPoints) points.add(p);
  }

  @override
  c.PenShape? toContract(Size size) {
    final simplified = simplifyToLimit(points, maxPenPoints);
    if (simplified.length < 2) return null;
    return c.PenShape(
      points: [for (final p in simplified) normalisePoint(p, size)],
      color: rgba(color),
      strokeWidth: defaultStrokeWidth,
    );
  }
}

/// Arrow from [from] to [to].
@internal
final class ArrowAnnotation extends Shape {
  /// Creates an arrow.
  const ArrowAnnotation(super.color, this.from, this.to);

  /// Tail.
  final Offset from;

  /// Head.
  final Offset to;

  @override
  c.ArrowShape? toContract(Size size) {
    if ((to - from).distance < 1) return null;
    return c.ArrowShape(
      from: normalisePoint(from, size),
      to: normalisePoint(to, size),
      color: rgba(color),
      strokeWidth: defaultStrokeWidth,
    );
  }
}

/// Rectangle outline, optionally with the widget path under it.
@internal
final class BoxAnnotation extends Shape {
  /// Creates a box.
  const BoxAnnotation(super.color, this.rect, {this.widgetPath});

  /// Area in logical pixels.
  final Rect rect;

  /// Widget types under the box centre when it was drawn, outermost first.
  final List<String>? widgetPath;

  @override
  c.BoxShape? toContract(Size size) {
    final r = normaliseRect(rect, size);
    if (r == null) return null;
    return c.BoxShape(
      rect: r,
      color: rgba(color),
      strokeWidth: defaultStrokeWidth,
    );
  }
}

/// Area the tester wants hidden. Burned into the screenshot at send time.
@internal
final class BlurAnnotation extends Shape {
  /// Creates a blur region.
  const BlurAnnotation(this.rect) : super(const Color(0x00000000));

  /// Area in logical pixels.
  final Rect rect;

  @override
  c.BlurShape? toContract(Size size) {
    final r = normaliseRect(rect, size);
    return r == null ? null : c.BlurShape(rect: r);
  }
}

/// Text label at [at].
@internal
final class TextAnnotation extends Shape {
  /// Creates a label.
  const TextAnnotation(super.color, this.at, this.text);

  /// Top-left of the label, logical pixels.
  final Offset at;

  /// Label text.
  final String text;

  @override
  c.TextShape? toContract(Size size) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return c.TextShape(
      at: normalisePoint(at, size),
      text: truncateUtf16(t, maxTextLength),
      color: rgba(color),
    );
  }
}

/// [text] cut on a grapheme boundary so its UTF-16 length (what the contract
/// counts) is at most [max]. Never splits an emoji or a surrogate pair.
@internal
String truncateUtf16(String text, int max) {
  if (text.length <= max) return text;
  final out = StringBuffer();
  var length = 0;
  for (final g in text.characters) {
    if (length + g.length > max) break;
    out.write(g);
    length += g.length;
  }
  return out.toString();
}

double _unit(double v) => v.isFinite ? v.clamp(0.0, 1.0) : 0.0;

/// [p] in normalised coordinates, clamped to the unit square.
@internal
c.NormalizedPoint normalisePoint(Offset p, Size size) => c.NormalizedPoint(
  x: _unit(p.dx / size.width),
  y: _unit(p.dy / size.height),
);

/// [r] clamped to the screenshot and normalised; null if empty.
@internal
c.NormalizedRect? normaliseRect(Rect r, Size size) {
  final clipped = r.intersect(Offset.zero & size);
  if (clipped.width < 1 || clipped.height < 1) return null;
  final x = _unit(clipped.left / size.width);
  final y = _unit(clipped.top / size.height);
  return c.NormalizedRect(
    x: x,
    y: y,
    width: _unit(clipped.width / size.width).clamp(0.0, 1.0 - x),
    height: _unit(clipped.height / size.height).clamp(0.0, 1.0 - y),
  );
}

/// Contract colour `#RRGGBBAA` (Flutter stores ARGB).
@internal
String rgba(Color color) {
  final argb = color.toARGB32();
  final rgb = argb & 0xFFFFFF;
  final a = (argb >> 24) & 0xFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0')}'
          '${a.toRadixString(16).padLeft(2, '0')}'
      .toUpperCase();
}

/// Douglas–Peucker simplification (iterative), tolerance in logical pixels.
@internal
List<Offset> simplify(List<Offset> points, double epsilon) {
  if (points.length < 3) return List.of(points);
  final keep = List<bool>.filled(points.length, false);
  keep[0] = keep[points.length - 1] = true;
  final stack = <(int, int)>[(0, points.length - 1)];
  while (stack.isNotEmpty) {
    final (start, end) = stack.removeLast();
    var maxDist = 0.0;
    var index = -1;
    for (var i = start + 1; i < end; i++) {
      final d = _distanceToSegment(points[i], points[start], points[end]);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }
    if (index != -1 && maxDist > epsilon) {
      keep[index] = true;
      stack
        ..add((start, index))
        ..add((index, end));
    }
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}

/// Simplifies with 1 px tolerance, then coarser until at most [limit] points.
@internal
List<Offset> simplifyToLimit(List<Offset> points, int limit) {
  var epsilon = 1.0;
  var result = simplify(points, epsilon);
  while (result.length > limit) {
    epsilon *= 2;
    result = simplify(points, epsilon);
  }
  return result;
}

double _distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(
    0.0,
    1.0,
  );
  return (p - Offset(a.dx + ab.dx * t, a.dy + ab.dy * t)).distance;
}
