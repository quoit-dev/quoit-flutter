import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';

/// The `Stack` at the root of `Quoit`: child 0 is the host app, the rest is
/// the SDK's UI. Paints the host into a layer of its own so it can be captured
/// without the SDK's UI and without adding an element (the host-safety budget
/// allows two: `Quoit` and this widget).
@internal
class HostStack extends Stack {
  /// Creates the stack. The first child must be the host app.
  const HostStack({required super.children, super.key})
    : super(alignment: Alignment.topLeft, fit: StackFit.passthrough);

  @override
  RenderHostStack createRenderObject(BuildContext context) => RenderHostStack();
}

/// Render object of [HostStack].
@internal
class RenderHostStack extends RenderStack {
  /// Creates the render object. Non-directional, so no Directionality is
  /// needed above the host app.
  RenderHostStack()
    : super(alignment: Alignment.topLeft, fit: StackFit.passthrough);

  final LayerHandle<OffsetLayer> _hostLayer = LayerHandle(OffsetLayer());
  Offset _paintOffset = Offset.zero;

  /// The host app's render box.
  RenderBox? get host => firstChild;

  // Pushing a layer requires compositing. The root is composited anyway.
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final host = firstChild;
    if (host == null) return;
    _paintOffset = offset;
    final hostOffset = (host.parentData! as StackParentData).offset + offset;
    context.pushLayer(
      _hostLayer.layer!,
      (context, _) => context.paintChild(host, hostOffset),
      offset,
    );
    for (
      var child = childAfter(host);
      child != null;
      child = childAfter(child)
    ) {
      final data = child.parentData! as StackParentData;
      context.paintChild(child, data.offset + offset);
    }
  }

  /// Rasterises the host app as last painted, at [pixelRatio]. Call between
  /// frames only.
  Future<ui.Image> captureHost(double pixelRatio) =>
      _hostLayer.layer!.toImage(_paintOffset & size, pixelRatio: pixelRatio);

  @override
  void dispose() {
    _hostLayer.layer = null;
    super.dispose();
  }
}
