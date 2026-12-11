import 'package:flutter/material.dart'
    show BottomSheet, Dialog, DisplayFeatureSubScreen, Material;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Contract limits for `widget_path`.
@internal
const int maxWidgetPathSegments = c.ContractLimits.maxWidgetPathSegments;

const int _maxSegmentLength = c.ContractLimits.maxWidgetPathSegment;

/// What the contract accepts as a type name (`screen`, a tap's `target`):
/// a Dart class name, optionally generic, as `runtimeType` prints it.
/// Anything else is left out rather than sent (security review S1).
@internal
bool isTypeName(String s) => s.length <= 128 && _typeName.hasMatch(s);

final RegExp _typeName = RegExp(r'^[A-Za-z_$][\w$]*(<[\w$<>, ?.]*>)?\??$');

/// Where a point is in the app.
@internal
typedef WidgetLocation = ({String? screen, List<String>? path});

/// Widget types under [point] (host logical pixels), outermost first: the
/// path to the top-most painted render box containing it. See [locateAt].
@internal
List<String>? widgetPathAt(Element hostElement, RenderBox host, Offset point) =>
    locateAt(hostElement, host, point).path;

/// The screen and widget path at [point] (host logical pixels).
///
/// The widgets are found with Flutter's own hit test, the way a tap at
/// [point] would be: full-size layout layers on top (a closed drawer's edge,
/// overlays that ignore pointers) do not hide what is underneath, and only
/// one chain of elements is visited.
///
/// `screen` is the app's widget for the route on top there (see
/// [screenIndex]). `path` starts at that screen when there is one, so the
/// navigator and transition wrappers above it are left out; private (`_`)
/// types are dropped and only the innermost [maxWidgetPathSegments] are kept.
/// Works in release builds (element walk, not `debugCreator`); with
/// `--obfuscate`, names are obfuscated.
@internal
WidgetLocation locateAt(Element hostElement, RenderBox host, Offset point) =>
    describePath(hitPath(hostElement, host, point));

/// The elements, root first, from [hostElement] down to the deepest one a
/// tap at [point] (host logical pixels) would hit; null if nothing is hit.
@internal
List<Element>? hitPath(Element hostElement, RenderBox host, Offset point) {
  if (!host.attached || !host.hasSize) return null;
  final result = BoxHitTestResult();
  host.hitTest(result, position: point);
  final target = deepestHit(result);
  return target == null ? null : elementPathTo(hostElement, host, target);
}

/// The deepest render object in a hit test result.
@internal
RenderObject? deepestHit(HitTestResult result) {
  for (final entry in result.path) {
    if (entry.target case final RenderObject hit) return hit;
  }
  return null;
}

/// The elements, root first, from [hostElement] down to the one that owns
/// [target]; null when [target] is not inside [host].
///
/// Only the render ancestors of [target] are entered (transforms pass hits
/// to their children without being listed, so the ancestors, not the hit
/// list, give the chain), and one list is grown and shrunk along the way:
/// this runs on every pointer down, so it must stay linear in the depth.
@internal
List<Element>? elementPathTo(
  Element hostElement,
  RenderObject host,
  RenderObject target,
) {
  final chain = <RenderObject>{};
  for (RenderObject? r = target; r != null; r = r.parent) {
    chain.add(r);
    if (identical(r, host)) break;
  }
  if (!chain.contains(host)) return null;
  final path = <Element>[];
  List<Element>? found;
  var deepest = 0;
  Element? deepestElement;
  void visit(Element element) {
    if (found != null) return;
    if (element is RenderObjectElement) {
      final render = element.renderObject;
      if (!chain.contains(render)) return;
      if (identical(render, target)) {
        found = [...path, element];
        return;
      }
      if (path.length + 1 > deepest) {
        deepest = path.length + 1;
        deepestElement = element;
      }
    }
    path.add(element);
    element.visitChildElements(visit);
    path.removeLast();
  }

  visit(hostElement);
  if (found != null) return found;
  // The target has no element of its own (rare): fall back to the deepest
  // element on the chain, found by a second, equally linear walk.
  final last = deepestElement;
  if (last == null) return null;
  final ancestors = <Element>[last];
  last.visitAncestorElements((e) {
    ancestors.add(e);
    return !identical(e, hostElement);
  });
  return ancestors.reversed.toList();
}

/// The screen and widget path of a root-to-leaf element path, as
/// [locateAt] returns them.
@internal
WidgetLocation describePath(List<Element>? elements) {
  if (elements == null || elements.isEmpty) return (screen: null, path: null);
  final widgets = [for (final e in elements) e.widget];
  final screenAt = screenIndex(widgets);
  final from = screenAt ?? 0;
  final names = [
    for (var i = from; i < widgets.length; i++)
      if (i == screenAt || !_isPrivate(widgets[i])) _name(widgets[i]),
  ];
  final tail = names.length > maxWidgetPathSegments
      ? [
          // The screen stays first: it is the part an agent searches for.
          if (screenAt != null) names.first,
          ...names.sublist(
            names.length - maxWidgetPathSegments + (screenAt != null ? 1 : 0),
          ),
        ]
      : names;
  final screen = screenAt == null ? null : _name(widgets[screenAt]);
  return (
    screen: screen != null && isTypeName(screen) ? screen : null,
    path: tail.isEmpty ? null : tail,
  );
}

/// Index in [path] (root first) of the app's widget for the route on top.
///
/// Every route Flutter ships (pages, dialogs, bottom sheets; Material and
/// Cupertino) puts its content under a `Semantics(scopesRoute: true)`. The
/// boundary used is the first one after the last `Navigator`, so a drawer or
/// a dialog's own semantics inside a page do not count, and nested navigators
/// (go_router's ShellRoute) name the inner page. Below it, a page's own widget
/// comes first (also a private one, such as `_HomePage`); dialogs and sheets
/// first add framework wrappers, which are skipped.
@internal
int? screenIndex(List<Widget> path) {
  var start = 0;
  for (var i = path.length - 1; i >= 0; i--) {
    if (path[i] is Navigator) {
      start = i + 1;
      break;
    }
  }
  int? boundary;
  for (var i = start; i < path.length; i++) {
    final w = path[i];
    if (w is Semantics && (w.properties.scopesRoute ?? false)) {
      boundary = i;
      break;
    }
  }
  if (boundary == null || boundary + 1 >= path.length) return null;
  final first = path[boundary + 1];
  if (_isComposite(first) && !_isFrameworkWrapper(first)) {
    return boundary + 1;
  }
  final end = (boundary + 1 + _maxWrapperDepth).clamp(0, path.length);
  for (var i = boundary + 1; i < end; i++) {
    final w = path[i];
    if (_isComposite(w) && !_isPrivate(w) && !_isFrameworkWrapper(w)) {
      return i;
    }
  }
  return null;
}

/// How far below the route boundary the app's widget is looked for: bottom
/// sheets add about twenty framework widgets first.
const int _maxWrapperDepth = 40;

/// Framework widgets that routes put between their boundary and the app's
/// content (seen in dialogs and bottom sheets), never a screen. Matched by
/// type, not name, so obfuscated builds skip them too.
bool _isFrameworkWrapper(Widget w) =>
    w is DisplayFeatureSubScreen ||
    w is SafeArea ||
    w is Builder ||
    w is BottomSheet ||
    w is RawGestureDetector ||
    w is GestureDetector ||
    w is Material ||
    w is AnimatedDefaultTextStyle ||
    w is AnimatedPadding ||
    w is AnimatedPhysicalModel ||
    w is Dialog;

bool _isComposite(Widget w) => w is StatelessWidget || w is StatefulWidget;

bool _isPrivate(Widget w) => w.runtimeType.toString().startsWith('_');

String _name(Widget w) {
  final s = w.runtimeType.toString();
  return s.length > _maxSegmentLength ? s.substring(0, _maxSegmentLength) : s;
}
