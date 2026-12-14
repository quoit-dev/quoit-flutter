import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:meta/meta.dart';
import 'package:quoit/src/theme.dart';
import 'package:quoit/src/ui/reporter_theme.dart';
import 'package:quoit/src/verify/verification.dart';

/// The verification prompt (ADR-0014): a card at the bottom of the screen,
/// above the host app, that never blocks it. Offers a new build, or asks
/// "Is this fixed?" with the report's description and screenshot.
@internal
class VerificationCard extends StatefulWidget {
  /// Creates the card.
  const VerificationCard({
    required this.prompt,
    required this.onOpenBuild,
    required this.onLater,
    required this.onAnswer,
    this.onTryFirst,
    this.onInstallFix,
    this.thumbnail,
    this.brand = const QuoitTheme(),
    super.key,
  });

  /// The host's accent colour and corner radius.
  final QuoitTheme brand;

  /// Installs the code push patch with the fix (install prompt).
  final VoidCallback? onInstallFix;

  /// What to show.
  final VerificationPrompt prompt;

  /// The report's screenshot, decoded small (owned by the caller).
  final ui.Image? thumbnail;

  /// Opens the build link (install prompt).
  final VoidCallback onOpenBuild;

  /// Puts the prompt away for now.
  final VoidCallback onLater;

  /// Shrinks the question to a pill so the tester can try the fix first.
  final VoidCallback? onTryFirst;

  /// The tester's answer; `note` only with "still broken", unredacted.
  final void Function({required bool fixed, String? note}) onAnswer;

  @override
  State<VerificationCard> createState() => _VerificationCardState();
}

class _VerificationCardState extends State<VerificationCard>
    with SingleTickerProviderStateMixin {
  static final Map<(Brightness, QuoitTheme), ThemeData> _themes = {};

  /// "Still broken" was tapped: the note field is shown.
  bool _describing = false;
  final _note = TextEditingController();

  /// Fades the card in. Taps are ignored meanwhile: the card appears at a
  /// moment the app does not expect, where its own buttons may sit.
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  )..forward();

  @override
  void dispose() {
    _appear.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = MediaQuery.platformBrightnessOf(context);
    return Theme(
      data: _themes.putIfAbsent(
        (brightness, widget.brand),
        () => ReporterTokens.of(brightness).theme(brightness, widget.brand),
      ),
      // Above the host's WidgetsApp: text editing needs these on desktop.
      child: Shortcuts(
        shortcuts: WidgetsApp.defaultShortcuts,
        child: Actions(
          actions: WidgetsApp.defaultActions,
          child: DefaultTextEditingShortcuts(
            child: Align(
              alignment: Alignment.bottomCenter,
              // Above the keyboard while the note is typed.
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 100),
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: AnimatedBuilder(
                        animation: _appear,
                        builder: (context, child) => IgnorePointer(
                          ignoring: _appear.isAnimating,
                          child: Opacity(opacity: _appear.value, child: child),
                        ),
                        child: Builder(builder: _card),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    final prompt = widget.prompt;
    final description = _excerpt(prompt.fix.description);
    final thumbnail = widget.thumbnail;
    final radius = resolveRadius(widget.brand);
    final tokens = ReporterTokens.of(theme.brightness);
    return Card(
      elevation: 3,
      color: tokens.surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: tokens.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius + 4),
        side: BorderSide(color: tokens.line),
      ),
      // Scrolls when the card is taller than the screen (a small phone at a
      // large text size, or with the keyboard open).
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Never our product name: this is the customer's app, and
            // testers should not meet a third-party brand in it (owner,
            // 2026-12-09).
            Text(
              'Test feedback',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Semantics(
              header: true,
              child: Text(switch (prompt) {
                InstallBuildPrompt() ||
                InstallFixPrompt() => 'A fix for your report is ready',
                RestartPrompt() => 'Restart the app to apply the fix',
                AskFixedPrompt() => 'Is this fixed?',
              }, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (thumbnail != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Semantics(
                      image: true,
                      label: 'Your screenshot',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          math.min(radius, 8),
                        ),
                        child: RawImage(
                          image: thumbnail,
                          width: 64,
                          height: 112,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(switch (prompt) {
                    InstallBuildPrompt(:final url) =>
                      'Install the new build from ${url.host}, then open '
                          'the app again to tell us if it works. You '
                          'reported: "$description"',
                    InstallFixPrompt() =>
                      'Install it now; it applies the next time you open '
                          'the app. You reported: "$description"',
                    RestartPrompt() =>
                      'Close and reopen the app, then tell us if it works. '
                          'You reported: "$description"',
                    AskFixedPrompt() =>
                      'A fix for what you reported is ready: '
                          '"$description" Try it, then tell us if it works.',
                  }, style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
            if (_describing) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                autofocus: true,
                maxLength: 2000,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: 'What still goes wrong? (optional)',
                ),
              ),
            ],
            const SizedBox(height: 4),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: _actions(prompt),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions(VerificationPrompt prompt) {
    if (prompt is RestartPrompt) {
      return [FilledButton(onPressed: widget.onLater, child: const Text('OK'))];
    }
    if (prompt is InstallFixPrompt) {
      return [
        TextButton(onPressed: widget.onLater, child: const Text('Later')),
        FilledButton(
          onPressed: widget.onInstallFix,
          child: const Text('Install the fix'),
        ),
      ];
    }
    if (prompt is InstallBuildPrompt) {
      return [
        TextButton(onPressed: widget.onLater, child: const Text('Later')),
        FilledButton(
          onPressed: widget.onOpenBuild,
          child: const Text('Get the new build'),
        ),
      ];
    }
    if (_describing) {
      return [
        TextButton(
          onPressed: () => setState(() => _describing = false),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: () =>
              widget.onAnswer(fixed: false, note: _note.text.trim()),
          child: const Text('Send'),
        ),
      ];
    }
    // The two answers look alike: a highlighted "Fixed" invites a reflexive
    // tap, and a wrong "fixed" closes a bug that is still there.
    return [
      TextButton(
        onPressed: widget.onTryFirst ?? widget.onLater,
        child: Text(widget.onTryFirst == null ? 'Later' : 'Try it first'),
      ),
      FilledButton.tonal(
        onPressed: () => setState(() => _describing = true),
        child: const Text('Still broken'),
      ),
      FilledButton.tonal(
        onPressed: () => widget.onAnswer(fixed: true),
        child: const Text('Fixed'),
      ),
    ];
  }

  /// Control and bidi/format characters could make the server's text
  /// escape its quotes visually.
  static final _controls = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u061C\u180E\u200B-\u200F\u202A-\u202E'
    r'\u2060-\u2064\u2066-\u2069\uFEFF]',
  );

  /// One line of at most 140 characters, cut on a character boundary.
  static String _excerpt(String text) {
    final line = text
        .replaceAll(_controls, ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    final chars = line.characters;
    return chars.length <= 140 ? line : '${chars.take(139)}…';
  }
}

/// The "Is this fixed?" question while the tester tries the fix: a small
/// draggable pill at the screen edge, so the app stays usable. Tapping it
/// brings the question back.
@internal
class VerificationPill extends StatefulWidget {
  /// Creates the pill.
  const VerificationPill({
    required this.onPressed,
    this.brand = const QuoitTheme(),
    super.key,
  });

  /// The host's accent colour.
  final QuoitTheme brand;

  /// Brings the question back.
  final VoidCallback onPressed;

  /// The minimum height: the 44 pt touch target.
  static const minHeight = 44.0;

  /// The label.
  static const label = 'Is it fixed?';

  @override
  State<VerificationPill> createState() => _VerificationPillState();
}

class _VerificationPillState extends State<VerificationPill> {
  // Kept for the process so the pill stays where the tester dragged it.
  static Offset? _position;
  static final Map<(Brightness, QuoitTheme), ColorScheme> _schemes = {};
  static const _style = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  // The label's size per text scale: measured once, not on every frame (the
  // pill stays up while the host animates insets and the keyboard).
  TextScaler? _scaler;
  Size _label = Size.zero;

  Size _measure(TextScaler scaler) {
    if (scaler == _scaler) return _label;
    final text = TextPainter(
      text: const TextSpan(text: VerificationPill.label, style: _style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    _scaler = scaler;
    _label = text.size;
    text.dispose();
    return _label;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final area = MediaQuery.paddingOf(context).deflateRect(Offset.zero & size);
    final label = _measure(MediaQuery.textScalerOf(context));
    final h = math.max(VerificationPill.minHeight, label.height + 16);
    // The mark, a gap and the label; only the mark where that does not fit
    // (a narrow split view at a large text size), so it stays reachable.
    final full = _markSize + 6 + label.width + 32;
    final compact = area.width < full;
    final w = compact ? h : full;
    if (area.width < w || area.height < h) return const SizedBox.shrink();
    Offset clamp(Offset p) => Offset(
      p.dx.clamp(area.left, area.right - w),
      p.dy.clamp(area.top, area.bottom - h),
    );
    // Top right by default: bottom bars and primary buttons usually sit low.
    final position = clamp(
      _position ?? Offset(area.right - w - 8, area.top + 56),
    );
    final brightness = MediaQuery.platformBrightnessOf(context);
    final scheme = _schemes.putIfAbsent(
      (brightness, widget.brand),
      () => ReporterTokens.of(
        brightness,
      ).theme(brightness, widget.brand).colorScheme,
    );
    // Its own Stack: the layer fills the screen with whatever it is given.
    // Only the pill takes taps; the rest of the screen reaches the app.
    return Stack(
      children: [
        Positioned(
          left: position.dx,
          top: position.dy,
          child: Semantics(
            button: true,
            label: 'Is it fixed? Answer about your report',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: widget.onPressed,
              onPanUpdate: (d) =>
                  setState(() => _position = clamp(position + d.delta)),
              child: Material(
                elevation: 6,
                color: scheme.secondaryContainer,
                shape: const StadiumBorder(),
                child: SizedBox(
                  width: w,
                  height: h,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Mark(color: scheme.primary),
                      if (!compact) ...[
                        const SizedBox(width: 6),
                        Text(
                          VerificationPill.label,
                          maxLines: 1,
                          softWrap: false,
                          style: _style.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

const _markSize = 18.0;

/// A question mark in a ring, drawn without the Material icon font: the host
/// app may not bundle it.
class _Mark extends StatelessWidget {
  const _Mark({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: _markSize,
    height: _markSize,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 1.6),
    ),
    child: Text(
      '?',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: color,
        fontSize: 12,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
