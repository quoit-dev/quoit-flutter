import 'package:flutter/cupertino.dart'
    show CupertinoButton, CupertinoTextField;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/annotate/widget_path.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/capture/masking.dart';
import 'package:quoit/src/runtime.dart';

/// What is under a pointer that went down at a global position, or null to
/// leave it out (the SDK's own UI, nothing interactive there).
@internal
typedef TapDescriber = PendingTap? Function(Offset globalPosition);

/// Records the tester's taps in the host app as breadcrumbs (ADR-0008
/// amendment 2026-11-04), so a report shows the steps that led to it.
///
/// A global pointer route sees each press; a short one that barely moved is
/// a tap. What is under the finger is found at pointer down: by pointer up
/// the app's own tap handler may already have run, and a navigator that
/// starts a push makes its pages ignore hit tests at once. Pointer down only
/// keeps the hit path (it also starts every scroll); labels are worked out
/// at pointer up, for taps only.
@internal
final class TapRecorder {
  TapRecorder._();

  /// The recorder. Replaceable for tests.
  static TapRecorder instance = TapRecorder._();

  /// A fresh instance. Tests only (via `resetQuoitForTest`).
  static void reset() => instance = TapRecorder._();

  /// Longest press still counted as a tap.
  static const maxTapDuration = Duration(milliseconds: 800);

  TapDescriber? _describe;
  final Map<int, (Offset, Duration, PendingTap?)> _down = {};
  late final PointerRoute _route = _onPointer;

  /// Whether the route is installed.
  bool get installed => _describe != null;

  /// Installs the global pointer route (idempotent).
  void install(TapDescriber describe) {
    final wasInstalled = installed;
    _describe = describe;
    if (wasInstalled) return;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_route);
  }

  /// Removes the route; pending presses are forgotten.
  void uninstall() {
    if (!installed) return;
    _describe = null;
    _down.clear();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_route);
  }

  void _onPointer(PointerEvent event) {
    // The pointer router reports a throwing route to FlutterError, which
    // reaches the host app's crash reporting: nothing may escape.
    try {
      switch (event) {
        case PointerDownEvent():
          // A press whose up never came (lost events) is not a tap anymore.
          _down.removeWhere(
            (_, d) => event.timeStamp - d.$2 > maxTapDuration,
          );
          if (_down.length < 10) {
            final pending = _describe?.call(event.position);
            _down[event.pointer] = (event.position, event.timeStamp, pending);
          }
        case PointerCancelEvent() || PointerRemovedEvent():
          _down.remove(event.pointer);
        case PointerUpEvent():
          final start = _down.remove(event.pointer);
          if (start == null) return;
          if ((event.position - start.$1).distance > kTouchSlop) return;
          if (event.timeStamp - start.$2 > maxTapDuration) return;
          final tap = start.$3?.finish();
          if (tap != null) TapBuffer.instance.add(tap);
        default:
          return;
      }
    } on Object catch (error) {
      QuoitRuntime.instance.recordFailure('tap', error);
    }
  }
}

/// The breadcrumb for a tap at [point] (host logical pixels): [prepareTap]
/// and [PendingTap.finish] in one go.
@internal
RawTap? describeTap(
  Element hostElement,
  RenderBox host,
  Offset point, {
  required Set<Type> maskSelectors,
}) {
  if (!host.attached || !host.hasSize) return null;
  final result = BoxHitTestResult();
  host.hitTest(result, position: point);
  final target = deepestHit(result);
  if (target == null) return null;
  return prepareTap(
    hostElement,
    host,
    target,
    maskSelectors: maskSelectors,
  )?.finish();
}

/// What a press on [hit] (the deepest render object a hit test found) would
/// tap, or null when nothing interactive holds it.
///
/// The target is the control the tester meant: a named control (button,
/// tile, field, chip, tab...) in preference to the generic detectors inside
/// it, matched by type so obfuscated builds work too. Bars and rails are not
/// targets (the destination under the finger is), and a generic detector as
/// big as most of the screen (`GestureDetector(onTap: unfocus)` around a
/// page) is not a control at all.
@internal
PendingTap? prepareTap(
  Element hostElement,
  RenderBox host,
  RenderObject hit, {
  required Set<Type> maskSelectors,
}) {
  final path = elementPathTo(hostElement, host, hit);
  if (path == null) return null;
  final widgets = [for (final e in path) e.widget];
  final screenAt = screenIndex(widgets);
  final floor = screenAt ?? 0;

  int? found;
  for (var i = path.length - 1; i >= floor; i--) {
    final w = widgets[i];
    if (_isNamedControl(w)) {
      found = i;
      break;
    }
    // A generic detector: keep it unless a named control holds it.
    if (found == null && (w is GestureDetector || w is InkResponse)) {
      found = i;
    }
  }
  if (found == null) return null;
  var targetAt = found;
  // Controls build controls (Material 3's IconButton builds a private
  // ButtonStyleButton): the outermost one close above is the one the app
  // wrote.
  if (_isNamedControl(widgets[targetAt])) {
    for (var i = targetAt - 1; i >= floor && i >= found - 6; i--) {
      if (_isNamedControl(widgets[i])) targetAt = i;
    }
  }
  final targetWidget = widgets[targetAt];
  if (targetWidget is GestureDetector || targetWidget is InkResponse) {
    final box = path[targetAt].renderObject;
    if (box is RenderBox && box.hasSize && host.hasSize) {
      final area = box.size.width * box.size.height;
      final screen = host.size.width * host.size.height;
      if (screen > 0 && area >= screen * 0.6) return null;
    }
  }
  final targetName = _bareName(targetWidget);
  if (!isTypeName(targetName)) return null;
  final screenName = screenAt == null
      ? null
      : widgets[screenAt].runtimeType.toString();
  return PendingTap._(
    time: DateTime.now(),
    path: path,
    targetAt: targetAt,
    target: targetName,
    screen: screenName != null && isTypeName(screenName) ? screenName : null,
    maskSelectors: maskSelectors,
  );
}

/// A press described at pointer down, turned into a breadcrumb at pointer up
/// if it was a tap.
@internal
final class PendingTap {
  PendingTap._({
    required this.time,
    required List<Element> path,
    required int targetAt,
    required this.target,
    required this.screen,
    required Set<Type> maskSelectors,
  }) : _path = path,
       _targetAt = targetAt,
       _selectors = maskSelectors;

  /// When the pointer went down.
  final DateTime time;

  /// Type of the control tapped.
  final String target;

  /// The app's screen widget.
  final String? screen;

  final List<Element> _path;
  final int _targetAt;
  final Set<Type> _selectors;

  /// The breadcrumb, with a label when one can be read safely.
  ///
  /// The label comes from the tapped chain, innermost first (the
  /// destination under the finger, not the first one in a bar), then a
  /// tooltip or semantics label just around the control, then inside a named
  /// control. Text counts only for button-like controls, whose text is a
  /// caption (a tile's or menu item's text is usually the user's own
  /// content). Never from text fields, masked or hidden areas, autocomplete
  /// options, or while a password field has focus; digits-only, keypad-key
  /// ("2 ABC") and one- or two-character labels are dropped (from a
  /// security review).
  RawTap finish() {
    String? label;
    // By pointer up the tree may have changed (rarely): no label then.
    if (_path.every((e) => e.mounted)) label = _label();
    return RawTap(time, target: target, screen: screen, label: label);
  }

  String? _label() {
    final target = _path[_targetAt];
    final masked =
        _sensitiveFieldFocused(_selectors) ||
        // A mask anywhere above or below the target covers it.
        _path.any((e) => isMaskedWidget(e.widget, _selectors)) ||
        _containsMasked(target, _selectors);
    if (masked) return null;
    final allowText = _isCaptionControl(target.widget);
    for (var i = _path.length - 1; i >= _targetAt; i--) {
      final l = _ownLabel(_path[i].widget, allowText: allowText);
      if (l != null) return _usable(l);
    }
    final floor = (_targetAt - 3).clamp(0, _targetAt);
    for (var i = _targetAt - 1; i >= floor; i--) {
      final l = _ownLabel(_path[i].widget, allowText: false);
      if (l != null) return _usable(l);
    }
    if (!_isNamedControl(target.widget)) return null;
    return _usable(_labelInside(target, _selectors, allowText: allowText));
  }
}

/// Named controls: what the tester tapped, in their own words.
bool _isNamedControl(Widget w) =>
    w is ButtonStyleButton ||
    w is IconButton ||
    w is FloatingActionButton ||
    w is CupertinoButton ||
    w is ListTile ||
    w is ExpansionTile ||
    w is Checkbox ||
    w is Switch ||
    w is Radio ||
    w is Slider ||
    w is RawChip ||
    w is PopupMenuButton ||
    w is PopupMenuItem ||
    w is DropdownButton ||
    w is DropdownMenuItem ||
    w is MenuItemButton ||
    w is SegmentedButton ||
    w is Tab ||
    w is NavigationDestination ||
    w is TextField ||
    w is CupertinoTextField;

/// Controls whose text is a caption the app wrote, so text may label them.
bool _isCaptionControl(Widget w) =>
    w is ButtonStyleButton ||
    w is IconButton ||
    w is FloatingActionButton ||
    w is CupertinoButton ||
    w is Tab ||
    w is NavigationDestination;

/// A label carried by [w] itself.
String? _ownLabel(Widget w, {required bool allowText}) => switch (w) {
  Tooltip(:final message?) => message,
  Semantics(:final properties) when properties.label != null =>
    properties.label,
  Icon(:final semanticLabel?) => semanticLabel,
  Text(:final data?) when allowText => data,
  Text(:final textSpan?) when allowText => textSpan.toPlainText(),
  _ => null,
};

/// Whether the focused field is one whose content is masked: while a
/// password is being typed, no label is recorded at all (a custom keyboard
/// on screen would otherwise spell it out).
bool _sensitiveFieldFocused(Set<Type> selectors) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  final field = context.widget is EditableText
      ? context.widget
      : context.findAncestorWidgetOfExactType<EditableText>();
  return field != null && isMaskedWidget(field, selectors);
}

String _bareName(Widget w) {
  final s = w.runtimeType.toString();
  final generic = s.indexOf('<');
  return generic < 0 ? s : s.substring(0, generic);
}

bool _containsMasked(Element root, Set<Type> selectors) {
  var found = false;
  var budget = 200;
  void visit(Element e) {
    if (found || budget-- <= 0) return;
    if (isMaskedWidget(e.widget, selectors)) {
      found = true;
      return;
    }
    e.visitChildElements(visit);
  }

  visit(root);
  // Beyond the budget, assume the worst.
  return found || budget <= 0;
}

/// The best label inside [root]: tooltip, then semantics label, then icon
/// label, then text (only when [allowText]). Text fields, masked, hidden
/// (`Offstage`, invisible `Visibility`) and autocomplete subtrees are never
/// entered.
String? _labelInside(
  Element root,
  Set<Type> selectors, {
  required bool allowText,
}) {
  String? tooltip;
  String? semantics;
  String? icon;
  String? text;
  var budget = 80;
  void visit(Element e) {
    if (budget-- <= 0) return;
    final w = e.widget;
    if (w is EditableText ||
        w is RawAutocomplete ||
        (w is Offstage && w.offstage) ||
        (w is Visibility && !w.visible) ||
        isMaskedWidget(w, selectors)) {
      return;
    }
    switch (w) {
      case Tooltip(:final message?):
        tooltip ??= message;
      case Semantics(:final properties) when properties.label != null:
        semantics ??= properties.label;
      case Icon(:final semanticLabel?):
        icon ??= semanticLabel;
      case Text(:final data?) when allowText:
        text ??= data;
      case Text(:final textSpan?) when allowText:
        text ??= textSpan.toPlainText();
      default:
    }
    if (tooltip != null) return;
    e.visitChildElements(visit);
  }

  visit(root);
  return tooltip ?? semantics ?? icon ?? text;
}

// \p{N}, not \d: localised keypads use Arabic-Indic, Devanagari or
// full-width digits. A phone keypad key reads "2 ABC".
final RegExp _keypadLike = RegExp(r'^[\p{N}\s\p{P}\p{S}]*$', unicode: true);
final RegExp _keypadKey = RegExp(r'^\p{N}\s*\p{L}{3,4}$', unicode: true);

String? _usable(String? label) {
  if (label == null) return null;
  final clean = label.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length < 3 ||
      _keypadLike.hasMatch(clean) ||
      _keypadKey.hasMatch(clean)) {
    return null;
  }
  return clean;
}
