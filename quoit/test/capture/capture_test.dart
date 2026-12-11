import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/annotate/canvas.dart';
import 'package:quoit/src/capture/capture.dart';
import 'package:quoit/src/capture/host_stack.dart';
import 'package:quoit/src/capture/masking.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/ui/report_layer.dart';
import 'package:quoit/src/ui/reporter.dart';
import 'package:quoit_contracts/quoit_contracts.dart';

import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';
const _bg = Color(0xFF00FF00);
const _plain = Color(0xFF0000FF);

class _Secret extends StatelessWidget {
  const _Secret();

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.red);
}

/// Known, integer-aligned rects (logical px) on a solid background.
const _passwordRect = Rect.fromLTWH(20, 20, 200, 60);
const _maskRect = Rect.fromLTWH(20, 120, 100, 40);
const _secretRect = Rect.fromLTWH(20, 200, 100, 40);
const _cardRect = Rect.fromLTWH(20, 280, 200, 60);
const _plainRect = Rect.fromLTWH(250, 120, 100, 40);

Widget _positioned(Rect r, Widget child) =>
    Positioned.fromRect(rect: r, child: child);

Widget _page() => Scaffold(
  backgroundColor: _bg,
  body: Stack(
    children: [
      _positioned(_passwordRect, const TextField(obscureText: true)),
      _positioned(
        _maskRect,
        const QuoitMask(child: ColoredBox(color: Colors.red)),
      ),
      _positioned(_secretRect, const _Secret()),
      _positioned(
        _cardRect,
        const TextField(autofillHints: [AutofillHints.creditCardNumber]),
      ),
      _positioned(_plainRect, const ColoredBox(color: _plain)),
    ],
  ),
);

Widget _app({bool showButton = false}) => Quoit(
  projectKey: _key,
  endpoint: 'http://localhost:8787',
  options: QuoitOptions(
    shake: QuoitShake.off,
    showButton: showButton,
    maskSelectors: const {_Secret},
  ),
  child: MaterialApp(debugShowCheckedModeBanner: false, home: _page()),
);

Future<Capture> _capture(WidgetTester tester) async {
  final stack = tester.renderObject<RenderHostStack>(find.byType(HostStack));
  Element? host;
  tester
      .element(find.byType(HostStack))
      .visitChildElements(
        (e) => host ??= e,
      );
  final capture = await tester.runAsync(
    () => captureMasked(
      stack: stack,
      hostElement: host!,
      selectors: const {_Secret},
      devicePixelRatio: tester.view.devicePixelRatio,
    ),
  );
  addTearDown(capture!.dispose);
  return capture;
}

Future<ByteData> _pixels(WidgetTester tester, ui.Image image) async =>
    (await tester.runAsync(
      () => image.toByteData(),
    ))!;

Color _at(ByteData data, Capture c, Offset logical) {
  final x = (logical.dx * c.pixelRatio).floor();
  final y = (logical.dy * c.pixelRatio).floor();
  final i = (y * c.image.width + x) * 4;
  return Color.fromARGB(
    data.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

const _black = Color(0xFF000000);

void main() {
  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
  });

  testWidgets('masks password, QuoitMask, selector and sensitive autofill '
      'areas; leaves the rest untouched', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final c = await _capture(tester);
    final px = await _pixels(tester, c.image);

    for (final r in [_maskRect, _secretRect]) {
      // Well inside (no antialiasing), and just outside.
      expect(_at(px, c, r.center), _black);
      expect(_at(px, c, r.deflate(2).topLeft), _black);
      expect(_at(px, c, r.bottomRight.translate(3, 3)), _bg);
    }
    final password = tester.getRect(find.byType(EditableText).first);
    expect(_at(px, c, password.center), _black);
    // The margin covers the cursor, which paints just outside the field.
    expect(
      _at(px, c, password.topLeft.translate(1, -textFieldMaskMargin + 1)),
      _black,
    );
    expect(
      _at(px, c, password.bottomRight.translate(-1, textFieldMaskMargin - 1)),
      _black,
    );
    final card = tester.getRect(find.byType(EditableText).last);
    expect(_at(px, c, card.center), _black);

    expect(_at(px, c, _plainRect.center), _plain, reason: 'not masked');
    expect(_at(px, c, const Offset(600, 500)), _bg, reason: 'background');
  });

  testWidgets('records contract-valid regions with the right reasons', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final c = await _capture(tester);

    expect(c.regions.map((r) => r.reason), [
      MaskReason.obscureText,
      MaskReason.bugloopMask,
      MaskReason.sensitiveWidget,
      MaskReason.sensitiveWidget,
    ]);
    final size = c.logicalSize;
    final mask = c.regions[1].rect;
    expect(mask.x, closeTo(_maskRect.left / size.width, 1e-9));
    expect(mask.y, closeTo(_maskRect.top / size.height, 1e-9));
    expect(mask.width, closeTo(_maskRect.width / size.width, 1e-9));
    expect(mask.height, closeTo(_maskRect.height / size.height, 1e-9));
    for (final r in c.regions) {
      expect(MaskedRegion.fromJson(r.toJson()).toJson(), r.toJson());
    }
  });

  testWidgets("the SDK's own button is not in the screenshot", (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(showButton: true));
    await tester.pump(); // the remote config applies after the first frame
    final button = tester.getRect(find.byType(ReportButton));
    final c = await _capture(tester);
    final px = await _pixels(tester, c.image);
    expect(_at(px, c, button.center), _bg);
  });

  testWidgets('fields on a route covered by another route are not masked', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(backgroundColor: _plain),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final c = await _capture(tester);
    final px = await _pixels(tester, c.image);
    expect(c.regions, isEmpty);
    expect(_at(px, c, _maskRect.center), _plain, reason: 'no stray black');
  });

  testWidgets('also under a route with no transition (only the overlay '
      'knows the page below is unpainted)', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const ColoredBox(color: _plain),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final c = await _capture(tester);
    final px = await _pixels(tester, c.image);
    expect(c.regions, isEmpty);
    expect(_at(px, c, _maskRect.center), _plain);
  });

  testWidgets('pixel ratio is capped at 2', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final c = await _capture(tester);
    expect(c.pixelRatio, 2);
    expect(c.image.width, (c.logicalSize.width * 2).round());
  });

  test('more than 100 regions: the rest merge into one bounding region', () {
    final targets = [
      for (var i = 0; i < 150; i++)
        MaskTarget(
          Rect.fromLTWH(i.toDouble(), i.toDouble(), 1, 1),
          MaskReason.bugloopMask,
        ),
    ];
    final capped = capRegions(targets);
    expect(capped, hasLength(maxMaskedRegions));
    expect(capped.last.rect, const Rect.fromLTRB(99, 99, 150, 150));
  });

  test('normalised regions are clamped into the unit square', () {
    final r = toMaskedRegion(
      const MaskTarget(
        Rect.fromLTRB(-5, 90, 120, 100.0000001),
        MaskReason.obscureText,
      ),
      const Size(100, 100),
    );
    expect(r.rect.x, 0);
    expect(r.rect.x + r.rect.width, lessThanOrEqualTo(1));
    expect(r.rect.y + r.rect.height, lessThanOrEqualTo(1));
    expect(MaskedRegion.fromJson(r.toJson()).toJson(), r.toJson());
  });

  group('through Quoit', () {
    testWidgets('opening captures a screenshot; closing releases it', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      Quoit.show();
      await waitForReporter(tester);
      final capture = debugQuoitCapture();
      expect(capture, isNotNull);
      expect(capture!.regions, hasLength(4));
      expect(find.byType(AnnotationCanvas), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump();
      expect(capture.image.debugDisposed, isTrue);
    });

    testWidgets('unmounting releases the screenshot', (tester) async {
      await tester.pumpWidget(_app());
      Quoit.show();
      await waitForReporter(tester);
      final capture = debugQuoitCapture()!;
      await tester.pumpWidget(const SizedBox());
      expect(capture.image.debugDisposed, isTrue);
    });

    testWidgets('show() during a build is deferred, not run mid-frame', (
      tester,
    ) async {
      final callDuringBuild = ValueNotifier(false);
      addTearDown(callDuringBuild.dispose);
      await tester.pumpWidget(
        Quoit(
          projectKey: _key,
          endpoint: 'http://localhost:8787',
          options: const QuoitOptions(shake: QuoitShake.off),
          child: ValueListenableBuilder(
            valueListenable: callDuringBuild,
            builder: (context, call, _) {
              if (call) Quoit.show();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pump(); // the remote config applies after the first frame
      callDuringBuild.value = true;
      await tester.pump();
      await waitForReporter(tester);
      expect(find.byType(ReporterScreen), findsOneWidget);
      expect(QuoitRuntime.instance.failures, isEmpty);
    });
  });
}
