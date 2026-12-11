import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quoit/src/annotate/canvas.dart';
import 'package:quoit/src/annotate/shapes.dart';
import 'package:quoit/src/capture/capture.dart';
import 'package:quoit/src/report/draft.dart';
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
    super.key,
  });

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
  bool get _busy => _phase == _Phase.sending || _phase == _Phase.slow;

  /// One theme per brightness: building it (colour scheme from a seed) is
  /// too costly to repeat on every rebuild.
  static final Map<Brightness, ThemeData> _themes = {};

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
        brightness,
        () => ThemeData(
          brightness: brightness,
          colorSchemeSeed: const Color(0xFF3F51B5),
        ),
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

  Widget _buildScaffold(BuildContext context) {
    final sending = _busy;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: 96,
        leading: TextButton(
          onPressed: _phase == _Phase.sending ? null : requestClose,
          child: Text(switch (_phase) {
            _Phase.prepared => 'Done',
            _Phase.slow => 'Close',
            _ => 'Cancel',
          }),
        ),
        title: const Text('Report a bug'),
        centerTitle: true,
        actions: [
          if (_phase != _Phase.prepared)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              // Rebuilt from the text controller alone: typing must not
              // rebuild (and repaint) the screenshot canvas.
              child: ListenableBuilder(
                listenable: _description,
                builder: (context, _) => FilledButton(
                  onPressed: _canSend ? _send : null,
                  child: sending
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send'),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _phase == _Phase.prepared
            ? _prepared(context)
            : _editor(context),
      ),
    );
  }

  // "Saved" until the server acknowledges the report (the upload may still be
  // waiting for a connection), then "sent".
  Widget _prepared(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ValueListenableBuilder<bool>(
        valueListenable: widget.sent ?? const AlwaysStoppedAnimation(false),
        builder: (context, sent, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sent ? 'Report sent' : 'Report saved',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              sent
                  ? 'The team has received it. Thank you!'
                  : 'It will be sent automatically, even if you close the app.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );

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

  Widget _editor(BuildContext context) {
    final capture = widget.capture;
    final full = _shapes.length >= maxShapes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_confirmDiscard) _discardBar(context),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: capture == null
                ? const Center(child: Text('No screenshot could be taken.'))
                : AnnotationCanvas(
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
        if (capture != null && !_descriptionFocus.hasFocus) _toolbar(full),
        if (_labelAt != null) _labelRow(),
        Padding(
          // Keyed: the rows above come and go (the toolbar hides while
          // typing), and without a key the field's state, focus included,
          // would move to another row.
          key: const ValueKey('quoit-description'),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: ListenableBuilder(
            listenable: _description,
            builder: (context, _) => TextField(
              controller: _description,
              focusNode: _descriptionFocus,
              // One line until the tester writes more: room for the
              // screenshot. Tapping outside closes the keyboard (iOS has no
              // key for it) and brings the tools back.
              minLines: 1,
              maxLines: 4,
              maxLength: maxDescriptionLength,
              onTapOutside: (_) => _descriptionFocus.unfocus(),
              // The counter only near the limit; a line saved otherwise.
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
              decoration: InputDecoration(
                labelText: 'What went wrong?',
                // Filled, with a hint: an empty one-line outline on a busy
                // screenshot was easy to miss (seen on an iPhone).
                // The warning is here, not in the "what is sent" line: that
                // line hides while typing, which is when it matters.
                hintText:
                    'What you expected and what happened. '
                    'No passwords or personal details, please.',
                hintMaxLines: 2,
                filled: true,
                border: const OutlineInputBorder(),
                // iOS has no key that closes the keyboard; tapping outside
                // works too, but a visible button is easier to find. Text,
                // not an icon: the host may not bundle the icon font.
                suffixIcon: _descriptionFocus.hasFocus
                    ? TextButton(
                        onPressed: _descriptionFocus.unfocus,
                        child: const Text('Done'),
                      )
                    : null,
                helperText: _phase == _Phase.slow
                    ? 'Still saving. You can close this: the report is kept '
                          'if saving finishes.'
                    : null,
                helperMaxLines: 2,
                errorText: _descriptionTooLong
                    ? 'Too long: shorten the description.'
                    : _phase == _Phase.failed
                    ? _failure
                    : null,
              ),
            ),
          ),
        ),
        if (!_descriptionFocus.hasFocus &&
            (_phase == _Phase.editing || _phase == _Phase.failed))
          _whatIsSent(capture != null),
      ],
    );
  }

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
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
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
                    visualDensity: VisualDensity.compact,
                    textStyle: theme.textTheme.bodySmall,
                  ),
                  child: const Text('Privacy policy'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _toolbar(bool full) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Wrap(
      spacing: 2,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Icons only, to leave room for the screenshot; the tooltip names
        // each one on long press and for screen readers.
        for (final tool in AnnotationTool.values)
          IconButton(
            tooltip: tool.label,
            isSelected: _tool == tool,
            style: IconButton.styleFrom(
              backgroundColor: _tool == tool
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
            ),
            onPressed: () => setState(() => _tool = tool),
            icon: ToolIcon(ToolGlyph.of(tool)),
          ),
        IconButton(
          tooltip: _showColors ? 'Hide colours' : 'Colour',
          isSelected: _showColors,
          onPressed: () => setState(() => _showColors = !_showColors),
          icon: _swatch(_color, size: 22, selected: false),
        ),
        if (_showColors)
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
                child: _swatch(color, size: 28, selected: color == _color),
              ),
            ),
        IconButton(
          tooltip: 'Undo',
          onPressed: _shapes.isEmpty
              ? null
              : () => setState(_shapes.removeLast),
          icon: const ToolIcon(ToolGlyph.undo),
        ),
        if (full) const Text('Annotation limit reached'),
      ],
    ),
  );

  Widget _swatch(Color color, {required double size, required bool selected}) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            width: selected ? 3 : 1,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      );

  Widget _labelRow() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _label,
            focusNode: _labelFocus,
            maxLength: maxTextLength,
            decoration: const InputDecoration(
              labelText: 'Label',
              counterText: '',
            ),
            onSubmitted: (_) => _commitLabel(),
          ),
        ),
        TextButton(onPressed: _commitLabel, child: const Text('Add')),
        TextButton(onPressed: _discardLabel, child: const Text('Discard')),
      ],
    ),
  );
}
