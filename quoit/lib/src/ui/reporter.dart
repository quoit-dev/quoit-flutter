import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quoit/src/annotate/canvas.dart';
import 'package:quoit/src/annotate/shapes.dart';
import 'package:quoit/src/capture/capture.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/theme.dart';
import 'package:quoit/src/ui/reporter_theme.dart';
import 'package:quoit/src/ui/tool_icons.dart';
import 'package:quoit/src/upload/queue.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// What the tester produced; the SDK turns it into a report draft.
@internal
@immutable
final class ReporterResult {
  /// Creates a result.
  const ReporterResult({required this.description, required this.shapes});

  /// Description as typed.
  final String description;

  /// Annotations in logical pixels of the screenshot.
  final List<Shape> shapes;
}

/// Longest description (contract).
@internal
const int maxDescriptionLength = c.ContractLimits.maxDescription;

/// Annotation colours offered.
@internal
const reporterColors = [
  Color(0xFFE53935),
  Color(0xFFFDD835),
  Color(0xFF43A047),
  Color(0xFF1E88E5),
  Color(0xFF000000),
];

/// How long a save may take before the tester can close the reporter anyway.
/// The save keeps running; Send stays disabled so a retry cannot duplicate it.
@internal
const slowSubmitAfter = Duration(seconds: 15);

/// The bug reporter: annotate the masked screenshot, describe the bug, send.
///
/// Lives in the SDK's own layer above the host app, which has an `Overlay`
/// but no `Navigator` or `ScaffoldMessenger`: nothing here pushes routes or
/// shows snack bars, and text-editing shortcuts are provided locally.
@internal
class ReporterScreen extends StatefulWidget {
  /// Creates the reporter.
  const ReporterScreen({
    required this.capture,
    required this.onCancel,
    required this.onSubmit,
    required this.widgetPathAt,
    this.onSlowSubmit,
    this.sent,
    this.includesNetwork = false,
    this.onPrivacyPolicy,
    this.brand = const QuoitTheme(),
    super.key,
  });

  /// The host's accent colour and corner radius.
  final QuoitTheme brand;

  /// Masked screenshot, or null if capture failed.
  final Capture? capture;

  /// Discards the report.
  final VoidCallback onCancel;

  /// Builds and hands over the report; throws if that fails.
  final Future<void> Function(ReporterResult result) onSubmit;

  /// Widget path under a point of the screenshot (logical pixels).
  final List<String>? Function(Offset point) widgetPathAt;

  /// Called once a save has taken [slowSubmitAfter]: closing is allowed again.
  final VoidCallback? onSlowSubmit;

  /// Becomes true when the server acknowledges the saved report, so the
  /// confirmation can say "sent" instead of "saved".
  final ValueListenable<bool>? sent;

  /// Network requests go with the report (the app turned them on).
  final bool includesNetwork;

  /// Opens the app's privacy policy; null when the app has none set.
  final VoidCallback? onPrivacyPolicy;

  @override
  State<ReporterScreen> createState() => ReporterScreenState();
}

enum _Phase {
  editing,
  sending,

  /// Still saving after [slowSubmitAfter]: the tester may close; no resend.
  slow,
  prepared,
  failed,
}

/// The reporter's state; the SDK widget calls [requestClose] for system back.
@internal
class ReporterScreenState extends State<ReporterScreen> {
  /// Asking "Discard this report?" before closing.
  bool _confirmDiscard = false;

  /// Something the tester would lose by closing now.
  bool get _hasInput =>
      (_phase == _Phase.editing || _phase == _Phase.failed) &&
      (_description.text.trim().isNotEmpty || _shapes.isNotEmpty);

  /// Cancel, Escape and system back: closes, or first asks before discarding
  /// what the tester typed or drew. Asked already, it means "keep editing"
  /// (as back dismisses a dialog).
  void requestClose() {
    if (_confirmDiscard) {
      setState(() => _confirmDiscard = false);
    } else if (_hasInput) {
      setState(() => _confirmDiscard = true);
    } else {
      widget.onCancel();
    }
  }

  final _description = TextEditingController();
  final _label = TextEditingController();
  final _labelFocus = FocusNode(debugLabel: 'quoit-label');
  // While the description has focus the keyboard is up: the drawing tools
  // step aside so the screenshot keeps as much room as possible.
  final _descriptionFocus = FocusNode(debugLabel: 'quoit-description');

  // Global: when the keyboard opens the layout changes (the form moves into
  // a scroll view), and a local key would rebuild the field, which closes
  // the keyboard the moment it opens.
  final GlobalKey _descriptionKey = GlobalKey(debugLabel: 'quoit-description');
  final _scope = FocusScopeNode(debugLabel: 'quoit-reporter');
  final List<Shape> _shapes = [];
  AnnotationTool _tool = AnnotationTool.pen;
  Color _color = reporterColors.first;
  // The palette stays folded behind one swatch, leaving room for the
  // screenshot.
  bool _showColors = false;
  Offset? _labelAt;
  _Phase _phase = _Phase.editing;
  String _failure = '';
  Timer? _slowTimer;

  /// Saving, slow or not: the draft can no longer be edited or resent.
  double get _radius => resolveRadius(widget.brand);

  bool get _busy => _phase == _Phase.sending || _phase == _Phase.slow;

  /// One theme per brightness: building it (colour scheme from a seed) is
  /// too costly to repeat on every rebuild.
  static final Map<(Brightness, QuoitTheme), ThemeData> _themes = {};

  @override
  void initState() {
    super.initState();
    // Take focus from the host app (autofocus would not: the host's field
    // already has focus), so key presses never reach the app underneath.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scope.requestFocus();
    });
    HardwareKeyboard.instance.addHandler(_onKey);
    _descriptionFocus.addListener(_onDescriptionFocus);
  }

  void _onDescriptionFocus() {
    if (mounted) setState(() {});
  }

  // Escape cancels even while a text field has focus (a focused field would
  // otherwise consume it to hide its toolbar). The reporter is modal, so
  // handling the key globally while it is mounted is safe.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _phase == _Phase.sending) {
      return false;
    }
    // While typing a label, Escape discards the label, not the report.
    if (_labelAt != null) {
      _discardLabel();
    } else {
      requestClose();
    }
    return true;
  }

  @override
  void dispose() {
    _description.dispose();
    _label.dispose();
    _labelFocus.dispose();
    _descriptionFocus.dispose();
    _scope.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _slowTimer?.cancel();
    super.dispose();
  }

  /// Measured in UTF-16 code units, as the contract does (the field's own
  /// counter counts characters, which can be fewer).
  bool get _descriptionTooLong =>
      _description.text.trim().length > maxDescriptionLength;

  bool get _canSend =>
      (_phase == _Phase.editing || _phase == _Phase.failed) &&
      _description.text.trim().isNotEmpty &&
      !_descriptionTooLong;

  void _addShape(Shape shape) {
    if (_shapes.length >= maxShapes) return;
    var s = shape;
    if (s is BoxAnnotation) {
      // Resolved when the box is drawn: the host keeps running underneath, so
      // a later lookup could describe a different tree.
      s = BoxAnnotation(
        s.color,
        s.rect,
        widgetPath: widget.widgetPathAt(s.rect.center),
      );
    }
    setState(() => _shapes.add(s));
  }

  void _startLabel(Offset at) {
    setState(() => _labelAt = at);
    // The field is built in this frame; focus it once it exists.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _labelAt != null) _labelFocus.requestFocus();
    });
  }

  void _discardLabel() {
    _label.clear();
    setState(() => _labelAt = null);
  }

  void _commitLabel() {
    final at = _labelAt;
    final text = _label.text.trim();
    if (at != null && text.isNotEmpty) {
      _addShape(TextAnnotation(_color, at, text));
    }
    _label.clear();
    setState(() => _labelAt = null);
  }

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() => _phase = _Phase.sending);
    _slowTimer = Timer(slowSubmitAfter, () {
      if (!mounted || _phase != _Phase.sending) return;
      setState(() => _phase = _Phase.slow);
      widget.onSlowSubmit?.call();
    });
    try {
      await widget.onSubmit(
        ReporterResult(
          description: _description.text,
          shapes: List.unmodifiable(_shapes),
        ),
      );
      _slowTimer?.cancel();
      if (mounted) setState(() => _phase = _Phase.prepared);
    } on Object catch (error) {
      _slowTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _failure = switch (error) {
          QueueFullException() =>
            'Too many unsent reports are waiting on this device. Connect to '
                'the internet, then try again.',
          StorageUnavailableException() =>
            'Reports cannot be saved on this device.',
          _ => 'The report could not be saved. Try again.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = MediaQuery.platformBrightnessOf(context);
    return Theme(
      data: _themes.putIfAbsent(
        (brightness, widget.brand),
        () => ReporterTokens.of(brightness).theme(brightness, widget.brand),
      ),
      // Above the host's WidgetsApp, so its shortcuts are missing here:
      // without these, backspace, arrows and select-all fail on desktop.
      child: Shortcuts(
        shortcuts: {
          ...WidgetsApp.defaultShortcuts,
          const SingleActivator(LogicalKeyboardKey.escape):
              const DismissIntent(),
        },
        child: Actions(
          actions: {
            ...WidgetsApp.defaultActions,
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                requestClose();
                return null;
              },
            ),
          },
          child: DefaultTextEditingShortcuts(
            child: FocusScope(
              node: _scope,
              child: BlockSemantics(
                child: Builder(builder: _buildScaffold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Two panes where there is width to spare (landscape phones, tablets and
  /// desktop windows); one column, capped in width, otherwise.
  static bool _isWide(Size size) =>
      size.width >= 640 &&
      (size.width > size.height * 1.05 || size.width >= 900);

  String get _closeLabel => switch (_phase) {
    _Phase.prepared => 'Done',
    _Phase.slow => 'Close',
    _ => 'Cancel',
  };

  VoidCallback? get _close => _phase == _Phase.sending ? null : requestClose;

  // Rebuilt from the text controller alone: typing must not rebuild (and
  // repaint) the screenshot canvas.
  Widget _sendButton() => ListenableBuilder(
    listenable: _description,
    builder: (context, _) => FilledButton(
      onPressed: _canSend ? _send : null,
      child: _busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Send'),
    ),
  );

  Widget _buildScaffold(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_phase != _Phase.prepared && _isWide(constraints.biggest)) {
            return _wideEditor(context, constraints.biggest);
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _topBar(context),
                  Expanded(
                    child: _phase == _Phase.prepared
                        ? SafeArea(top: false, child: _prepared(context))
                        : _editor(context),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  /// Cancel, the title and Send, above the one-column layout.
  Widget _topBar(BuildContext context) {
    final media = MediaQuery.of(context);
    // Tight (a small phone, or large text): an icon instead of "Cancel", and
    // no title, so neither wraps nor squeezes the send button.
    final compact = media.size.width < 360 || media.textScaler.scale(16) > 22;
    if (_phase == _Phase.prepared) return const SizedBox(height: 56);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            if (compact && _phase != _Phase.prepared)
              IconButton(
                tooltip: _closeLabel,
                onPressed: _close,
                icon: const ToolIcon(ToolGlyph.close),
              )
            else
              TextButton(onPressed: _close, child: Text(_closeLabel)),
            Expanded(
              child: compact
                  ? const SizedBox.shrink()
                  : Text(
                      'Report a bug',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
            ),
            if (_phase != _Phase.prepared)
              _sendButton()
            else
              const SizedBox(width: 48),
          ],
        ),
      ),
    );
  }

  // "Saved" until the server acknowledges the report (the upload may still be
  // waiting for a connection), then "sent".
  Widget _prepared(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.sent ?? const AlwaysStoppedAnimation(false),
          builder: (context, sent, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 64,
                  child: IconTheme(
                    data: IconThemeData(
                      color: theme.colorScheme.primary,
                      size: 32,
                    ),
                    child: const Center(child: ToolIcon(ToolGlyph.check)),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                sent ? 'Report sent' : 'Report saved',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Text(
                  sent
                      ? 'The team has received it. Thank you!'
                      : 'It will be sent automatically, even if you close '
                            'the app.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _close, child: const Text('Done')),
            ],
          ),
        ),
      ),
    );
  }

  // The question on its own line, then the buttons: in one row, long words or
  // a large text scale would squeeze the question to a letter per line.
  Widget _discardBar(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Discard this report? Your description and drawings will be lost.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => setState(() => _confirmDiscard = false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: widget.onCancel,
                child: const Text('Discard'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  /// What goes under the description: the label being placed, the field
  /// and, when not typing, what is sent.
  List<Widget> _form(bool typing) => [
    if (_labelAt != null) _labelRow(),
    _descriptionField(),
    if (!typing && (_phase == _Phase.editing || _phase == _Phase.failed))
      _whatIsSent(widget.capture != null),
  ];

  /// The screenshot and tools on the left; a panel with the title, the
  /// actions and the form on the right. The actions sit at the top, so the
  /// keyboard never hides them.
  Widget _wideEditor(BuildContext context, Size size) {
    final capture = widget.capture;
    final full = _shapes.length >= maxShapes;
    final typing = _descriptionFocus.hasFocus;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 20, 24, 16 + bottom),
            child: Column(
              children: [
                Expanded(child: _screenshot(capture, full)),
                if (capture != null && !typing) ...[
                  const SizedBox(height: 14),
                  _toolbar(context, full),
                ],
              ],
            ),
          ),
        ),
        SizedBox(
          width: (size.width * 0.36).clamp(320, 440),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(
                left: BorderSide(color: theme.colorScheme.outline),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
                  child: SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Report a bug',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        TextButton(onPressed: _close, child: Text(_closeLabel)),
                        const SizedBox(width: 4),
                        _sendButton(),
                      ],
                    ),
                  ),
                ),
                if (_confirmDiscard) _discardBar(context),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
                    children: _form(typing),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// One column. The screenshot gets what the controls leave, but never less
  /// than a usable size: below that, the page scrolls instead. With the
  /// keyboard up and too little room, the screenshot steps aside so the
  /// description is what scrolls into view.
  Widget _editor(BuildContext context) {
    final capture = widget.capture;
    final full = _shapes.length >= maxShapes;
    final typing = _descriptionFocus.hasFocus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_confirmDiscard) _discardBar(context),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bottom = MediaQuery.paddingOf(context).bottom;
              // Narrow phones: the field takes nearly the full width.
              final side = constraints.maxWidth < 360 ? 10.0 : 16.0;
              final minHeight = _minColumnHeight(context);
              final form = Padding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 8 + bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _form(typing),
                ),
              );
              if (typing && constraints.maxHeight < minHeight) {
                return SingleChildScrollView(child: form);
              }
              final column = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: _screenshot(capture, full),
                    ),
                  ),
                  if (capture != null && !typing)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                      child: Center(child: _toolbar(context, full)),
                    ),
                  form,
                ],
              );
              return constraints.maxHeight >= minHeight
                  ? column
                  : SingleChildScrollView(
                      child: SizedBox(height: minHeight, child: column),
                    );
            },
          ),
        ),
      ],
    );
  }

  /// Room for a 160-point screenshot, the tools, the field (two lines) and
  /// the note (up to four lines, its text capped at 150%) at this text size,
  /// above the system navigation bar.
  /// Below it, the page scrolls instead of shrinking the screenshot further.
  double _minColumnHeight(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final navigation = MediaQuery.paddingOf(context).bottom;
    return 160 +
        74 +
        20 +
        navigation +
        (55 * scale + 40) +
        (73 * min(scale, 1.5) + 6) +
        // The label being placed: its field, and Add and Discard under it.
        (_labelAt == null ? 0 : 55 * scale + 62);
  }

  /// The screenshot, framed as the evidence it is: the canvas fills exactly
  /// the picture, with a hairline edge and a soft lift.
  Widget _screenshot(Capture? capture, bool full) {
    if (capture == null) {
      return const Center(child: Text('No screenshot could be taken.'));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final rect = AnnotationCanvas.fittedRect(
          capture.logicalSize,
          constraints.biggest,
        );
        final tokens = ReporterTokens.of(Theme.of(context).brightness);
        return Center(
          child: SizedBox(
            width: rect.width,
            height: rect.height,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_radius),
                border: Border.all(color: tokens.line),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_radius),
                  boxShadow: [
                    BoxShadow(
                      color: tokens.shadow,
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_radius),
                  child: AnnotationCanvas(
                    image: capture.image,
                    logicalSize: capture.logicalSize,
                    pixelRatio: capture.pixelRatio,
                    shapes: _shapes,
                    tool: _tool,
                    color: _color,
                    enabled: !full && !_busy,
                    onShape: _addShape,
                    onTextAt: _startLabel,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _descriptionField() => Padding(
    // Keyed: the rows above come and go (the toolbar hides while typing) and
    // the form changes parent, and without a global key the field's state,
    // focus included, would be lost.
    key: _descriptionKey,
    padding: const EdgeInsets.only(bottom: 8),
    child: ListenableBuilder(
      listenable: _description,
      builder: (context, _) => TextField(
        controller: _description,
        focusNode: _descriptionFocus,
        // Short until the tester writes more: room for the screenshot.
        // Tapping outside closes the keyboard (iOS has no key for it) and
        // brings the tools back.
        minLines: 2,
        maxLines: 5,
        maxLength: maxDescriptionLength,
        onTapOutside: (_) => _descriptionFocus.unfocus(),
        // The counter only near the limit.
        buildCounter:
            (
              context, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => maxLength != null && currentLength > maxLength * 0.9
            ? Text('$currentLength/$maxLength')
            : null,
        enabled: !_busy,
        style: const TextStyle(fontSize: 16, height: 1.35),
        decoration: InputDecoration(
          // The warning is here, not in the "what is sent" line: that line
          // hides while typing, which is when it matters.
          labelText: 'What went wrong?',
          hintText:
              'What you expected and what happened. '
              'No passwords or personal details, please.',
          hintMaxLines: 3,
          // iOS has no key that closes the keyboard: a visible button. Text,
          // not an icon: the host may not bundle the icon font.
          suffixIcon: _descriptionFocus.hasFocus
              ? TextButton(
                  onPressed: _descriptionFocus.unfocus,
                  child: const Text('Done'),
                )
              : null,
          helperText: _phase == _Phase.slow
              ? 'Still saving. You can close this: the report is kept if '
                    'saving finishes.'
              : null,
          helperMaxLines: 3,
          errorText: _descriptionTooLong
              ? 'Too long: shorten the description.'
              : _phase == _Phase.failed
              ? _failure
              : null,
          errorMaxLines: 3,
        ),
      ),
    ),
  );

  /// What a report contains and who gets it (GDPR Art. 13: the app must tell
  /// its testers; this makes it easy). Hidden while typing, like the tools.
  Widget _whatIsSent(bool screenshot) {
    final parts = [
      if (screenshot) 'this screenshot',
      'recent app logs',
      if (widget.includesNetwork) 'network requests',
    ];
    // A Builder: the reporter's own theme is created in build, below this
    // State's context, which still sees the host app's theme.
    return Builder(
      key: const ValueKey('quoit-what-is-sent'),
      builder: (context) {
        final theme = Theme.of(context);
        final style = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        );
        // Secondary text, capped at 150% so that on a small phone with large
        // text it leaves room for the description.
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  "Sent to the app's developers with ${parts.join(', ')} "
                  'and device details.',
                  style: style,
                ),
                if (widget.onPrivacyPolicy != null)
                  TextButton(
                    onPressed: widget.onPrivacyPolicy,
                    style: TextButton.styleFrom(
                      // Flush with the text above, still a 44-point target.
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 44),
                      alignment: Alignment.centerLeft,
                      textStyle: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Privacy policy'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The tools in a floating capsule under the screenshot. One row: where
  /// it would not fit (a 320-wide phone), the capsule spans the width and the
  /// buttons share it, never below 44 points.
  Widget _toolbar(BuildContext context, bool full) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = ReporterTokens.of(Theme.of(context).brightness);
    ButtonStyle style({bool selected = false}) => IconButton.styleFrom(
      minimumSize: const Size.square(44),
      maximumSize: const Size.square(44),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: selected ? scheme.secondaryContainer : null,
      foregroundColor: selected ? scheme.primary : null,
    );
    final buttons = <Widget>[
      // Icons only, to leave room for the screenshot; the tooltip names each
      // one on long press and for screen readers.
      for (final tool in AnnotationTool.values)
        IconButton(
          tooltip: tool.label,
          isSelected: _tool == tool,
          style: style(selected: _tool == tool),
          onPressed: () => setState(() => _tool = tool),
          icon: ToolIcon(ToolGlyph.of(tool)),
        ),
      IconButton(
        tooltip: _showColors ? 'Hide colours' : 'Colour',
        isSelected: _showColors,
        style: style(selected: _showColors),
        onPressed: () => setState(() => _showColors = !_showColors),
        icon: _swatch(scheme, _color, size: 20, selected: false),
      ),
      IconButton(
        tooltip: 'Undo',
        style: style(),
        onPressed: _shapes.isEmpty ? null : () => setState(_shapes.removeLast),
        icon: const ToolIcon(ToolGlyph.undo),
      ),
    ];
    final colours = [
      for (final color in reporterColors)
        Semantics(
          button: true,
          selected: color == _color,
          label: 'Colour ${rgba(color)}',
          child: GestureDetector(
            onTap: () => setState(() {
              _color = color;
              _showColors = false;
            }),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: _swatch(
                scheme,
                color,
                size: 28,
                selected: color == _color,
              ),
            ),
          ),
        ),
    ];
    const gap = 2.0;
    final natural = buttons.length * (44 + gap) - gap + 10;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxWidth < natural;
        return DecoratedBox(
          decoration: ShapeDecoration(
            color: scheme.surface,
            shape: StadiumBorder(side: BorderSide(color: scheme.outline)),
            shadows: [
              BoxShadow(
                color: tokens.shadow,
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(tight ? 2 : 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tight)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: buttons,
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: gap,
                    children: buttons,
                  ),
                if (_showColors)
                  Wrap(alignment: WrapAlignment.center, children: colours),
                if (full)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Text(
                      'Annotation limit reached',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _swatch(
    ColorScheme scheme,
    Color color, {
    required double size,
    required bool selected,
  }) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(
        width: selected ? 3 : 2,
        color: selected ? scheme.onSurface : scheme.surface,
      ),
      boxShadow: [BoxShadow(color: scheme.outline, spreadRadius: 1)],
    ),
  );

  /// The label being placed: the field, then Add and Discard. Beside the
  /// field normally; under it where large text or a narrow phone would
  /// squeeze the field.
  Widget _labelRow() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 20;
        final field = TextField(
          controller: _label,
          focusNode: _labelFocus,
          maxLength: maxTextLength,
          decoration: const InputDecoration(
            labelText: 'Label',
            counterText: '',
          ),
          onSubmitted: (_) => _commitLabel(),
        );
        final discard = TextButton(
          onPressed: _discardLabel,
          child: const Text('Discard'),
        );
        final add = TextButton(
          onPressed: _commitLabel,
          child: const Text('Add'),
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field,
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [discard, add],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            add,
            discard,
          ],
        );
      },
    ),
  );
}
