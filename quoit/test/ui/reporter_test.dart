import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/annotate/canvas.dart';
import 'package:quoit/src/annotate/shapes.dart' show rgba;
import 'package:quoit/src/platform/platform.dart';
import 'package:quoit/src/quoit_widget.dart';
import 'package:quoit/src/report/draft.dart';
import 'package:quoit/src/runtime.dart';
import 'package:quoit/src/ui/reporter.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

import '../support/recording_platform.dart';
import '../support/reporter.dart';

const _key = 'pk_test_abcdefghijklmnop';

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int taps = 0;
  final field = TextEditingController(text: 'host');

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          TextButton(
            onPressed: () => setState(() => taps++),
            child: Text('taps $taps'),
          ),
          SizedBox(width: 300, child: TextField(controller: field)),
          // A distinctive area for the blur and widget-path tests.
          const SizedBox(
            width: 200,
            height: 200,
            child: ColoredBox(color: Color(0xFF123456)),
          ),
          // Fine detail (2 px checkerboard), like small text.
          const SizedBox(
            width: 200,
            height: 100,
            child: CustomPaint(painter: _Checker()),
          ),
        ],
      ),
    ),
  );
}

class _Checker extends CustomPainter {
  const _Checker();

  @override
  void paint(Canvas canvas, Size size) {
    final white = Paint()..color = const Color(0xFFFFFFFF);
    final black = Paint()..color = const Color(0xFF000000);
    for (var y = 0.0; y < size.height; y += 2) {
      for (var x = 0.0; x < size.width; x += 2) {
        canvas.drawRect(
          Rect.fromLTWH(x, y, 2, 2),
          ((x + y) ~/ 2).isEven ? white : black,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Checker oldDelegate) => false;
}

Widget _app() => const Quoit(
  projectKey: _key,
  endpoint: 'http://localhost:8787',
  options: QuoitOptions(shake: QuoitShake.off),
  child: _Host(),
);

late InMemorySubmitter submitter;

Future<void> _open(WidgetTester tester) async {
  Quoit.show();
  await waitForReporter(tester);
  expect(find.byType(ReporterScreen), findsOneWidget);
}

/// Screen point for a logical point of the screenshot.
Offset _screen(WidgetTester tester, Offset logical) {
  final canvas = tester.getRect(find.byType(AnnotationCanvas));
  final logicalSize = debugQuoitCapture()!.logicalSize;
  final fitted = AnnotationCanvas.fittedRect(logicalSize, canvas.size);
  final scale = fitted.width / logicalSize.width;
  return canvas.topLeft + fitted.topLeft + logical * scale;
}

Future<void> _tool(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip(label));
  await tester.pump();
}

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final a = _screen(tester, from);
  final gesture = await tester.startGesture(a);
  await gesture.moveBy(const Offset(20, 0)); // past the pan slop
  await gesture.moveTo(_screen(tester, to));
  await gesture.up();
  await tester.pump();
}

Future<void> _describe(WidgetTester tester, String text) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'What went wrong?'),
    text,
  );
  await tester.pump();
}

Future<void> _send(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Send'));
  await _waitPrepared(tester);
}

Future<void> _waitPrepared(WidgetTester tester) async {
  for (
    var i = 0;
    i < 100 && find.text('Report saved').evaluate().isEmpty;
    i++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

FilledButton _sendButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'));

void main() {
  setUp(() {
    QuoitRuntime.reset();
    resetQuoitForTest();
    submitter = InMemorySubmitter();
    quoitSubmitter = submitter.call;
  });
  tearDown(() => quoitSubmitter = null);

  testWidgets('every tool produces a contract-valid shape at the right place', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);

    await _tool(tester, 'Pen');
    await _drag(tester, const Offset(10, 10), const Offset(100, 60));
    await _tool(tester, 'Arrow');
    await _drag(tester, const Offset(20, 300), const Offset(200, 400));
    await _tool(tester, 'Box');
    // Over the distinctive ColoredBox (laid out below the button and field).
    final box = tester.getRect(find.byType(ColoredBox).last);
    await _drag(
      tester,
      box.topLeft + const Offset(10, 10),
      box.bottomRight - const Offset(10, 10),
    );
    await _tool(tester, 'Blur');
    await _drag(tester, box.topLeft, box.bottomRight);
    await _tool(tester, 'Text');
    await tester.tapAt(_screen(tester, const Offset(50, 500)));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'Label'),
      'total is wrong',
    );
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await _describe(tester, '  Checkout total is off by one  ');
    await _send(tester);
    expect(find.text('Report saved'), findsOneWidget);
    expect(find.textContaining('sent automatically'), findsOneWidget);
    // Saved on the device, not yet sent: never claim delivery.
    expect(
      find.textContaining(RegExp(r'\b[Ss]ent\b(?! automatically)')),
      findsNothing,
    );

    final draft = submitter.drafts.single;
    expect(draft.description, 'Checkout total is off by one');
    expect(draft.shapes.map((s) => s.runtimeType), [
      c.PenShape,
      c.ArrowShape,
      c.BoxShape,
      c.BlurShape,
      c.TextShape,
    ]);
    final size = draft.screenshotSize!;
    final arrow = draft.shapes[1] as c.ArrowShape;
    expect(arrow.from.x, closeTo(20 / size.width, 0.01));
    expect(arrow.from.y, closeTo(300 / size.height, 0.01));
    final boxShape = draft.shapes[2] as c.BoxShape;
    expect(boxShape.rect.x, closeTo((box.left + 10) / size.width, 0.01));
    expect(draft.widgetPath, isNotNull);
    expect(draft.widgetPath!.last, 'ColoredBox');
    expect(draft.widgetPath!.every((s) => !s.startsWith('_')), isTrue);

    final doc = c.AnnotationsDocumentV1(
      canvasAssetId: '3f6c1e2a-4b5d-4e8f-9a0b-1c2d3e4f5a6b',
      shapes: draft.shapes,
    );
    expect(
      c.AnnotationsDocumentV1.fromJson(doc.toJson()).toJson(),
      doc.toJson(),
    );
  });

  testWidgets('the blur area is burned into the uploaded PNG', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    // Measured before opening: the reporter has CustomPaints of its own.
    final checker = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is _Checker,
      ),
    );
    await _open(tester);
    final blurArea = Rect.fromLTWH(checker.left, checker.top, 120, 60);
    await _tool(tester, 'Blur');
    await _drag(tester, blurArea.topLeft, blurArea.bottomRight);
    await _describe(tester, 'blurred');
    await _send(tester);

    final png = submitter.drafts.single.screenshotPng!;
    final pixels = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      final w = frame.image.width;
      frame.image.dispose();
      return (data!, w);
    }))!;
    final (data, w) = pixels;
    int at(double x, double y) =>
        data.getUint32((y.floor() * w + x.floor()) * 4);
    const black = 0x000000FF;
    const white = 0xFFFFFFFF;
    // Inside: not a single original black or white pixel survives.
    final inside = <int>{
      for (var y = blurArea.top + 1; y < blurArea.bottom - 1; y++)
        for (var x = blurArea.left + 1; x < blurArea.right - 1; x++) at(x, y),
    };
    expect(inside.contains(black) || inside.contains(white), isFalse);
    // Outside (rest of the checkerboard): untouched detail.
    final outside = <int>{
      for (var x = checker.left + 150; x < checker.left + 160; x++)
        at(x, checker.top + 80),
    };
    expect(outside, containsAll(<int>[black, white]));
  });

  testWidgets('Send needs a description; whitespace does not count', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    expect(_sendButton(tester).onPressed, isNull);
    await _describe(tester, '   ');
    expect(_sendButton(tester).onPressed, isNull);
    await _describe(tester, 'x');
    expect(_sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('Undo removes the last shape', (tester) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    await _tool(tester, 'Box');
    await _drag(tester, const Offset(10, 10), const Offset(100, 100));
    await _drag(tester, const Offset(110, 110), const Offset(200, 200));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    await _describe(tester, 'one box');
    await _send(tester);
    expect(submitter.drafts.single.shapes, hasLength(1));
  });

  testWidgets('the palette opens from one swatch and folds after a pick', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    final yellow = find.bySemanticsLabel('Colour ${rgba(reporterColors[1])}');
    expect(yellow, findsNothing);

    await tester.tap(find.byTooltip('Colour'));
    await tester.pump();
    expect(yellow, findsOneWidget);
    await tester.tap(yellow);
    await tester.pump();
    expect(yellow, findsNothing);

    await _tool(tester, 'Box');
    await _drag(tester, const Offset(10, 10), const Offset(100, 100));
    await _describe(tester, 'yellow box');
    await _send(tester);
    final box = submitter.drafts.single.shapes.single as c.BoxShape;
    expect(box.color, rgba(reporterColors[1]));
  });

  testWidgets('the tools step aside while typing and the text survives', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    expect(find.byTooltip('Pen'), findsOneWidget);

    await _describe(tester, 'checkout total is 0');
    expect(find.byTooltip('Pen'), findsNothing);

    // A tap on the screenshot closes the keyboard (iOS has no key for it).
    // The reporter sits above the host's app, so this needs the layer's own
    // tap region surface.
    await tester.tapAt(tester.getCenter(find.byType(AnnotationCanvas)));
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot(
        'quoit-description',
      ),
    );
    expect(find.byTooltip('Pen'), findsOneWidget);
    expect(find.text('checkout total is 0'), findsOneWidget);
  });

  testWidgets(
    'tapping the field keeps the keyboard open on a small phone '
    '(the layout switches to a scrolling form while typing)',
    (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(640, 1136);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const Quoit(
          projectKey: _key,
          endpoint: 'http://localhost:8787',
          options: QuoitOptions(shake: QuoitShake.off),
          child: MaterialApp(home: Scaffold(body: Text('host'))),
        ),
      );
      await _open(tester);
      await tester.tap(find.widgetWithText(TextField, 'What went wrong?'));
      await tester.pump();
      // The keyboard slides up and the layout changes to the form alone.
      tester.view.viewInsets = const FakeViewPadding(bottom: 500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'quoit-description',
      );
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);
    },
  );

  testWidgets('the privacy policy link lines up with the note above it', (
    tester,
  ) async {
    await tester.pumpWidget(
      Quoit(
        projectKey: _key,
        endpoint: 'http://localhost:8787',
        options: QuoitOptions(
          shake: QuoitShake.off,
          privacyPolicyUrl: Uri.parse('https://example.com/privacy'),
        ),
        child: const MaterialApp(home: Scaffold(body: Text('host'))),
      ),
    );
    await _open(tester);
    final note = tester.getTopLeft(find.textContaining('Sent to the app'));
    final link = tester.getTopLeft(find.text('Privacy policy'));
    expect(link.dx, note.dx);
    // Still a comfortable touch target.
    final target = tester.getSize(
      find.widgetWithText(TextButton, 'Privacy policy'),
    );
    expect(target.height, greaterThanOrEqualTo(44));
  });

  testWidgets('Done closes the keyboard and brings the tools back', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    expect(find.widgetWithText(TextButton, 'Done'), findsNothing);

    await _describe(tester, 'checkout total is 0');
    expect(find.byTooltip('Pen'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Done'));
    await tester.pump();
    expect(find.byTooltip('Pen'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Done'), findsNothing);
    expect(find.text('checkout total is 0'), findsOneWidget);
  });

  testWidgets('the character counter shows only near the limit', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    await _describe(tester, 'short');
    expect(find.textContaining('/$maxDescriptionLength'), findsNothing);

    await _describe(tester, 'x' * (maxDescriptionLength - 10));
    expect(
      find.text('${maxDescriptionLength - 10}/$maxDescriptionLength'),
      findsOneWidget,
    );
  });

  testWidgets('a failed hand-over shows an error and allows retry', (
    tester,
  ) async {
    quoitSubmitter = (_) async => throw StateError('disk full');
    await tester.pumpWidget(_app());
    await _open(tester);
    await _describe(tester, 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    for (
      var i = 0;
      i < 50 && find.textContaining('could not be saved').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(_sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('taps never reach the host app while the reporter is open', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    final button = tester.getCenter(find.text('taps 0'));
    await _open(tester);
    await tester.tapAt(button);
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('taps 0'), findsOneWidget);
  });

  testWidgets('cancel releases the screenshot', (tester) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    final capture = debugQuoitCapture()!;
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump();
    expect(capture.image.debugDisposed, isTrue);
  });

  testWidgets(
    'desktop keyboard: backspace edits, Escape cancels, focus returns to '
    'the host',
    (tester) async {
      await tester.pumpWidget(_app());
      final hostField = find.byType(TextField);
      await tester.tap(hostField);
      await tester.pump();
      final hostFocus = FocusManager.instance.primaryFocus;

      await _open(tester);
      expect(FocusManager.instance.primaryFocus, isNot(hostFocus));
      final description = find.widgetWithText(TextField, 'What went wrong?');
      await tester.tap(description);
      await tester.pump();
      await tester.enterText(description, 'abc');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(
        tester.widget<TextField>(description).controller!.text,
        'ab',
      );
      final hostState = tester.state<_HostState>(find.byType(_Host));
      expect(hostState.field.text, 'host', reason: 'typing stayed in the SDK');

      // Escape with something typed asks first; Discard closes.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.textContaining('Discard this report?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);
      expect(FocusManager.instance.primaryFocus, hostFocus);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('the confirmation says sent once the report is acknowledged', (
    tester,
  ) async {
    final sent = ValueNotifier(false);
    addTearDown(sent.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ReporterScreen(
          capture: null,
          onCancel: () {},
          onSubmit: (_) async {},
          widgetPathAt: (_) => null,
          sent: sent,
        ),
      ),
    );
    await _describe(tester, 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Report saved'), findsOneWidget);
    sent.value = true;
    await tester.pump();
    expect(find.text('Report sent'), findsOneWidget);
    expect(find.textContaining('The team has received it'), findsOneWidget);
  });

  group('closing with unsaved input asks first', () {
    testWidgets('nothing typed or drawn: Cancel closes at once', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);
    });

    testWidgets('Cancel asks; Keep editing keeps the text', (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await _describe(tester, 'it crashed');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pump();
      expect(find.textContaining('Discard this report?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Keep editing'));
      await tester.pump();
      expect(find.textContaining('Discard this report?'), findsNothing);
      expect(find.byType(ReporterScreen), findsOneWidget);
      expect(find.text('it crashed'), findsOneWidget);
    });

    testWidgets('system back asks, back again keeps editing, Discard closes', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await _describe(tester, 'x');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.textContaining('Discard this report?'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.textContaining('Discard this report?'), findsNothing);
      expect(find.byType(ReporterScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);
    });
  });

  group('system back on Android', () {
    late List<bool> calls;
    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
              calls.add(call.arguments as bool);
            }
            return null;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    testWidgets(
      'handled by the framework while open, restored on close',
      (
        tester,
      ) async {
        await tester.pumpWidget(_app());
        calls.clear();
        await _open(tester);
        expect(calls, [true]);
        final handled = await tester.binding.handlePopRoute();
        await tester.pump();
        expect(handled, isTrue);
        expect(find.byType(ReporterScreen), findsNothing);
        // Root route: the host cannot pop, so back goes back to the engine.
        expect(calls, [true, false]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('untouched on iOS', (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(calls, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('while a draft is being handed over', () {
    late Completer<void> gate;
    late bool entered;
    setUp(() {
      gate = Completer<void>();
      entered = false;
      quoitSubmitter = (draft) async {
        entered = true;
        await gate.future;
        await submitter(draft);
      };
    });

    Future<void> startSend(WidgetTester tester) async {
      await _describe(tester, 'x');
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      for (var i = 0; i < 100 && !entered; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(entered, isTrue);
    }

    testWidgets('system back does not close the reporter', (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await startSend(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.byType(ReporterScreen), findsOneWidget);
      gate.complete();
      await _waitPrepared(tester);
      expect(find.text('Report saved'), findsOneWidget);
      expect(submitter.drafts, hasLength(1));
    });

    testWidgets('a slow save can be closed after a while, and still stores '
        'the report once', (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await startSend(tester);
      final close = find.widgetWithText(TextButton, 'Close');
      expect(close, findsNothing, reason: 'locked while saving normally');

      await tester.pump(slowSubmitAfter);
      expect(find.textContaining('Still saving'), findsOneWidget);
      expect(tester.widget<TextButton>(close).onPressed, isNotNull);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
        reason: 'no resend: it would duplicate the report',
      );

      // Back closes now, like Close.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.byType(ReporterScreen), findsNothing);

      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(submitter.drafts, hasLength(1));
      expect(tester.takeException(), isNull);
      expect(QuoitRuntime.instance.failures, isEmpty);
    });

    testWidgets('a slow save that finishes while open still says saved', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await startSend(tester);
      await tester.pump(slowSubmitAfter);
      gate.complete();
      await _waitPrepared(tester);
      expect(find.text('Report saved'), findsOneWidget);
      expect(submitter.drafts, hasLength(1));
    });

    testWidgets('unmounting is safe and releases the screenshot', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      final capture = debugQuoitCapture()!;
      await startSend(tester);
      await tester.pumpWidget(const SizedBox());
      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(QuoitRuntime.instance.failures, isEmpty);
      expect(capture.image.debugDisposed, isTrue);
    });

    testWidgets('a circuit-breaker trip is safe', (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await startSend(tester);
      QuoitRuntime.instance.disable('test');
      await tester.pump();
      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ReporterScreen), findsNothing);
    });
  });

  testWidgets('a description too long in UTF-16 units cannot be sent', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _open(tester);
    // 3000 characters, 6000 UTF-16 code units: the field's own counter
    // would accept it, the contract would not.
    await _describe(tester, '😀' * 3000);
    expect(_sendButton(tester).onPressed, isNull);
    expect(find.textContaining('Too long'), findsOneWidget);
  });

  test('the in-memory submitter keeps only the latest draft', () async {
    final s = InMemorySubmitter();
    const a = ReportDraft(description: 'a', shapes: [], maskedRegions: []);
    const b = ReportDraft(description: 'b', shapes: [], maskedRegions: []);
    await s(a);
    await s(b);
    expect(s.drafts, [b]);
  });

  testWidgets(
    'text tool focuses the label; Escape discards the label only',
    (tester) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await _tool(tester, 'Text');
      await tester.tapAt(_screen(tester, const Offset(50, 50)));
      await tester.pump();
      await tester.pump();
      final label = find.widgetWithText(TextField, 'Label');
      expect(tester.widget<TextField>(label).focusNode!.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(label, findsNothing);
      expect(find.byType(ReporterScreen), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  group('what is sent (GDPR Art. 13)', () {
    Widget app(QuoitOptions options) => Quoit(
      projectKey: _key,
      endpoint: 'http://localhost:8787',
      options: options,
      child: const _Host(),
    );

    testWidgets('the reporter says what goes with the report, and to whom', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(const QuoitOptions(shake: QuoitShake.off)),
      );
      await _open(tester);
      expect(
        find.text(
          "Sent to the app's developers with this screenshot, recent app logs "
          'and device details.',
        ),
        findsOneWidget,
      );
      expect(find.text('Privacy policy'), findsNothing);
    });

    testWidgets('network requests are named when the app records them', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const QuoitOptions(shake: QuoitShake.off, captureNetwork: true),
        ),
      );
      await _open(tester);
      expect(
        find.textContaining('network requests and device'),
        findsOneWidget,
      );
    });

    testWidgets("the privacy policy link opens the app's https policy", (
      tester,
    ) async {
      final previous = QuoitPlatform.instance;
      final platform = RecordingPlatform();
      QuoitPlatform.instance = platform;
      addTearDown(() => QuoitPlatform.instance = previous);
      final url = Uri.parse('https://example.com/privacy');
      await tester.pumpWidget(
        app(QuoitOptions(shake: QuoitShake.off, privacyPolicyUrl: url)),
      );
      await _open(tester);
      await tester.tap(find.text('Privacy policy'));
      await tester.pump();
      expect(platform.opened, [url]);
    });

    testWidgets('a policy link that is not https is not shown', (tester) async {
      await tester.pumpWidget(
        app(
          QuoitOptions(
            shake: QuoitShake.off,
            privacyPolicyUrl: Uri.parse('http://example.com/privacy'),
          ),
        ),
      );
      await _open(tester);
      expect(find.text('Privacy policy'), findsNothing);
    });

    testWidgets('the description asks for no passwords or personal details', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await tester.tap(find.widgetWithText(TextField, 'What went wrong?'));
      await tester.pump();
      expect(
        find.textContaining('No passwords or personal details'),
        findsOneWidget,
      );
    });

    testWidgets('it hides while the tester types, like the tools', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await _open(tester);
      await tester.tap(find.widgetWithText(TextField, 'What went wrong?'));
      await tester.pump();
      expect(find.textContaining("Sent to the app's developers"), findsNothing);
    });
  });
}
