import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/capture/quoit_mask.dart';
import 'package:quoit_contracts/quoit_contracts.dart';

/// Contract limit on masked regions per report.
@internal
const int maxMaskedRegions = ContractLimits.maxMaskedRegions;

/// Autofill hints that mark a field as sensitive even without obscureText.
const Set<String> _sensitiveHints = {
  AutofillHints.password,
  AutofillHints.newPassword,
  AutofillHints.creditCardNumber,
  AutofillHints.creditCardSecurityCode,
  AutofillHints.oneTimeCode,
};

/// Margin added around text fields: the cursor and selection handles paint
/// slightly outside the field's box, and the cursor position would reveal the
/// length of a masked value.
@internal
const textFieldMaskMargin = 4.0;

/// A region to black out, in the host's logical coordinates.
@internal
@immutable
final class MaskTarget {
  /// Creates a target.
  const MaskTarget(this.rect, this.reason);

  /// Area in logical pixels, relative to the host's top-left corner.
  final Rect rect;

  /// Why it is masked.
  final MaskReason reason;
}

MaskReason? _reasonFor(Widget widget, Set<Type> selectors) {
  if (widget is QuoitMask) return MaskReason.bugloopMask;
  if (widget is EditableText) {
    if (widget.obscureText) return MaskReason.obscureText;
    final hints = widget.autofillHints;
    if (hints != null && hints.any(_sensitiveHints.contains)) {
      return MaskReason.sensitiveWidget;
    }
    return null;
  }
  // Platform views and textures (maps, web views, camera and video previews)
  // cannot be inspected; mask them by default.
  if (widget is PlatformViewLink ||
      widget is AndroidView ||
      widget is UiKitView ||
      widget is AppKitView ||
      widget is HtmlElementView ||
      widget is Texture) {
    return MaskReason.sensitiveWidget;
  }
  if (selectors.contains(widget.runtimeType)) return MaskReason.sensitiveWidget;
  return null;
}

/// Whether [widget] is masked in screenshots (so nothing about its content
/// may be recorded elsewhere either).
@internal
bool isMaskedWidget(Widget widget, Set<Type> selectors) =>
    _reasonFor(widget, selectors) != null;

/// Finds every area of the host that must be masked.
///
/// [hostElement] is the root of the host app; [host] its render box. Targets
/// that are not painted (routes underneath an opaque route, offstage or fully
/// transparent subtrees) are skipped, and every rect is clipped to the host.
@internal
List<MaskTarget> findMaskTargets(
  Element hostElement,
  RenderBox host,
  Set<Type> selectors,
) {
  final bounds = Offset.zero & host.size;
  final targets = <MaskTarget>[];
  void visit(Element element) {
    final reason = _reasonFor(element.widget, selectors);
    if (reason != null) {
      final box = element.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        if (isPaintedWithin(box, host)) {
          final margin = element.widget is EditableText
              ? textFieldMaskMargin
              : 0.0;
          final rect = MatrixUtils.transformRect(
            box.getTransformTo(host),
            Offset.zero & box.size,
          ).inflate(margin).intersect(bounds);
          if (!rect.isEmpty) targets.add(MaskTarget(rect, reason));
        }
      }
      // Everything inside is already covered.
      return;
    }
    element.visitChildElements(visit);
  }

  hostElement.visitChildElements(visit);
  return targets;
}

/// Whether [box] is painted on its way up to [host]. Errs towards true: a
/// region that is wrongly considered painted is only masked unnecessarily.
@internal
bool isPaintedWithin(RenderObject box, RenderObject host) {
  var child = box;
  var parent = box.parent;
  while (parent != null && !identical(child, host)) {
    if (!parent.paintsChild(child)) return false;
    if (_isOffstageOverlayChild(parent, child)) return false;
    child = parent;
    parent = parent.parent;
  }
  return true;
}

/// The Overlay's render object keeps entries underneath an opaque entry (for
/// example routes below the current one) laid out but unpainted: the first
/// `skipCount` children. It does not report this through `paintsChild`.
bool _isOffstageOverlayChild(RenderObject parent, RenderObject child) {
  if (parent.runtimeType.toString() != '_RenderTheater') return false;
  try {
    // Private Flutter class read dynamically; if it changes, this throws and
    // the region is masked anyway.
    final skip = (parent as dynamic).skipCount as int;
    if (skip == 0 ||
        parent
            is! ContainerRenderObjectMixin<
              RenderBox,
              ContainerBoxParentData<RenderBox>
            >) {
      return false;
    }
    var index = 0;
    for (var c = parent.firstChild; c != null; c = parent.childAfter(c)) {
      if (identical(c, child)) return index < skip;
      index++;
    }
    return false;
  } on Object {
    return false;
  }
}

/// Converts targets to contract regions in normalised coordinates, clamped to
/// [0, 1]. Beyond [maxMaskedRegions], the remainder is merged into one
/// bounding region so nothing is ever left unmasked.
@internal
List<MaskTarget> capRegions(List<MaskTarget> targets) {
  if (targets.length <= maxMaskedRegions) return targets;
  final kept = targets.sublist(0, maxMaskedRegions - 1);
  final rest = targets.sublist(maxMaskedRegions - 1);
  final merged = rest.map((t) => t.rect).reduce((a, b) => a.expandToInclude(b));
  return [...kept, MaskTarget(merged, MaskReason.sensitiveWidget)];
}

/// The contract form of [target] for a host of [hostSize].
@internal
MaskedRegion toMaskedRegion(MaskTarget target, Size hostSize) {
  double unit(double v) => v.isFinite ? v.clamp(0.0, 1.0) : 0.0;
  final r = target.rect;
  final x = unit(r.left / hostSize.width);
  final y = unit(r.top / hostSize.height);
  return MaskedRegion(
    rect: NormalizedRect(
      x: x,
      y: y,
      width: unit(r.width / hostSize.width).clamp(0.0, 1.0 - x),
      height: unit(r.height / hostSize.height).clamp(0.0, 1.0 - y),
    ),
    reason: target.reason,
  );
}
