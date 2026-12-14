import 'package:flutter/material.dart';
import 'package:meta/meta.dart';

/// The SDK's UI layer, drawn above the host app.
///
/// It sits above the host's `MaterialApp`/`CupertinoApp`/`WidgetsApp`, so it
/// cannot use the host's MediaQuery, Localizations, Overlay, Theme or tap
/// region surface: it provides its own. Built only while there is something
/// to show.
@internal
class ReportLayer extends StatelessWidget {
  /// Creates the layer.
  const ReportLayer({
    required this.reporterOpen,
    required this.showButton,
    required this.onOpen,
    required this.onClose,
    required this.reporter,
    this.verification,
    this.notice,
    super.key,
  });

  /// A short message at the bottom, such as "reporting is paused".
  final String? notice;

  /// The verification prompt, shown when the reporter is closed.
  final Widget? verification;

  /// The reporter shown while [reporterOpen].
  final Widget reporter;

  /// Whether the reporter is open.
  final bool reporterOpen;

  /// Whether to show the floating report button.
  final bool showButton;

  /// Called when the button is tapped.
  final VoidCallback onOpen;

  /// Called when the reporter is dismissed.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.fromView(
      view: View.of(context),
      child: Localizations(
        locale: const Locale('en'),
        delegates: const [
          DefaultWidgetsLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
        ],
        // Without a surface, TextField.onTapOutside never fires, and iOS has
        // no key that closes the keyboard.
        child: TapRegionSurface(
          child: Overlay.wrap(
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  if (reporterOpen)
                    Positioned.fill(child: reporter)
                  else ...[
                    if (verification != null)
                      Positioned.fill(child: verification!),
                    if (showButton) ReportButton(onPressed: onOpen),
                  ],
                  if (notice != null) NoticePill(text: notice!),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small draggable button that opens the reporter.
@internal
class ReportButton extends StatefulWidget {
  /// Creates the button.
  const ReportButton({required this.onPressed, super.key});

  /// Opens the reporter.
  final VoidCallback onPressed;

  /// Diameter in logical pixels.
  static const size = 48.0;

  @override
  State<ReportButton> createState() => _ReportButtonState();
}

class _ReportButtonState extends State<ReportButton> {
  // Kept for the process so the button stays where the tester dragged it.
  static Offset? _position;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final area = media.padding.deflateRect(Offset.zero & media.size);
    // Too small to place the button (tiny or minimised window, huge insets):
    // draw nothing rather than throw from clamp().
    if (area.width < ReportButton.size || area.height < ReportButton.size) {
      return const SizedBox.shrink();
    }
    Offset clamp(Offset p) => Offset(
      p.dx.clamp(area.left, area.right - ReportButton.size),
      p.dy.clamp(area.top, area.bottom - ReportButton.size),
    );
    final position = clamp(
      _position ?? Offset(area.right - ReportButton.size - 8, area.center.dy),
    );
    return Positioned(
      left: position.dx,
      top: position.dy,
      child: Semantics(
        button: true,
        label: 'Report a bug',
        child: GestureDetector(
          onTap: widget.onPressed,
          onPanUpdate: (d) =>
              setState(() => _position = clamp(position + d.delta)),
          child: const SizedBox.square(
            dimension: ReportButton.size,
            child: CustomPaint(painter: _BugGlyphPainter()),
          ),
        ),
      ),
    );
  }
}

/// A round button with a simple bug glyph; no icon font needed.
class _BugGlyphPainter extends CustomPainter {
  const _BugGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas
      ..drawCircle(c, r, Paint()..color = const Color(0xE6202124))
      ..drawCircle(
        c,
        r - 1,
        Paint()
          ..color = const Color(0x33FFFFFF)
          ..style = PaintingStyle.stroke,
      );
    final ink = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final body = Rect.fromCenter(
      center: c.translate(0, r * 0.1),
      width: r * 0.7,
      height: r * 0.95,
    );
    canvas
      ..drawOval(body, ink)
      ..drawCircle(c.translate(0, -r * 0.48), r * 0.2, ink);
    for (final dy in [-0.15, 0.1, 0.35]) {
      final y = c.dy + r * dy;
      canvas
        ..drawLine(Offset(body.left, y), Offset(body.left - r * 0.25, y), ink)
        ..drawLine(
          Offset(body.right, y),
          Offset(body.right + r * 0.25, y),
          ink,
        );
    }
  }

  @override
  bool shouldRepaint(_BugGlyphPainter oldDelegate) => false;
}

/// A message at the bottom of the screen that taps pass through.
@internal
class NoticePill extends StatelessWidget {
  /// Creates the pill.
  const NoticePill({required this.text, super.key});

  /// The message.
  final String text;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom + 32,
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xEE1F1F1F),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFAFAFA),
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
