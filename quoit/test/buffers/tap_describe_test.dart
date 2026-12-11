import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit/src/annotate/widget_path.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit/src/buffers/tap_recorder.dart';
import 'package:quoit/src/redaction/redactor.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

class CheckoutPage extends StatelessWidget {
  const CheckoutPage({required this.body, super.key});

  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: body));
}

Future<RawTap?> _tapOn(
  WidgetTester tester,
  Widget body,
  Finder target, {
  Set<Type> maskSelectors = const {},
}) async {
  await tester.pumpWidget(MaterialApp(home: CheckoutPage(body: body)));
  final app = tester.element(find.byType(MaterialApp));
  return describeTap(
    app,
    app.findRenderObject()! as RenderBox,
    tester.getCenter(target),
    maskSelectors: maskSelectors,
  );
}

void main() {
  testWidgets('a button: its type, its text and the screen', (tester) async {
    final tap = await _tapOn(
      tester,
      ElevatedButton(onPressed: () {}, child: const Text('Pay now')),
      find.text('Pay now'),
    );
    expect(
      (tap?.target, tap?.label, tap?.screen),
      (
        'ElevatedButton',
        'Pay now',
        'CheckoutPage',
      ),
    );
  });

  testWidgets('an icon button is labelled by its tooltip, not the glyph', (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      IconButton(
        onPressed: () {},
        tooltip: 'Delete item',
        icon: const Icon(Icons.delete),
      ),
      find.byType(IconButton),
    );
    expect((tap?.target, tap?.label), ('IconButton', 'Delete item'));
  });

  testWidgets('a custom control on a detector: a tap, text not used', (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      GestureDetector(onTap: () {}, child: const Text('Jane Doe')),
      find.text('Jane Doe'),
    );
    expect(tap?.target, 'GestureDetector');
    expect(tap?.label, isNull, reason: 'its text is often user content');
  });

  testWidgets('a custom control can name itself with semantics', (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      Semantics(
        label: 'Apply coupon',
        child: GestureDetector(onTap: () {}, child: const Text('SPRING20')),
      ),
      find.text('SPRING20'),
    );
    expect((tap?.target, tap?.label), ('GestureDetector', 'Apply coupon'));
  });

  testWidgets("a list tile's text (a contact, an address) is not used", (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      Material(
        child: ListTile(onTap: () {}, title: const Text('Jane Doe')),
      ),
      find.text('Jane Doe'),
    );
    expect(tap?.target, 'ListTile');
    expect(tap?.label, isNull);
  });

  for (final key in ['7', '12', 'OK', '4 1', '#', '2 ABC', '٣٤٥', '１２３']) {
    testWidgets('keypad-like label "$key" is dropped', (tester) async {
      final tap = await _tapOn(
        tester,
        TextButton(onPressed: () {}, child: Text(key)),
        find.text(key),
      );
      expect(tap?.target, 'TextButton');
      expect(tap?.label, isNull);
    });
  }

  testWidgets('a text field: a tap, never a label or what was typed', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CheckoutPage(
          body: TextField(decoration: InputDecoration(labelText: 'Coupon')),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'SPRING20 secret');
    final app = tester.element(find.byType(MaterialApp));
    final tap = describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(find.byType(TextField)),
      maskSelectors: const {},
    );
    expect(tap?.target, 'TextField');
    expect(tap?.label, isNull);
  });

  testWidgets('a password field gives no label at all', (tester) async {
    final tap = await _tapOn(
      tester,
      const TextField(
        obscureText: true,
        decoration: InputDecoration(labelText: 'Password'),
      ),
      find.byType(TextField),
    );
    expect(tap?.target, 'TextField');
    expect(tap?.label, isNull);
  });

  testWidgets('inside QuoitMask: no label', (tester) async {
    final tap = await _tapOn(
      tester,
      QuoitMask(
        child: TextButton(onPressed: () {}, child: const Text('Balance 300')),
      ),
      find.text('Balance 300'),
    );
    expect(tap?.target, 'TextButton');
    expect(tap?.label, isNull);
  });

  testWidgets('nothing interactive under the finger: no breadcrumb', (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      const Text('Order summary'),
      find.text('Order summary'),
    );
    expect(tap, isNull);
  });

  testWidgets('hidden text is never a label', (tester) async {
    final tap = await _tapOn(
      tester,
      TextButton(
        onPressed: () {},
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Offstage(child: Text('Balance 12,345')),
            Text('Refresh'),
          ],
        ),
      ),
      find.text('Refresh'),
    );
    expect(tap?.label, 'Refresh');
  });

  testWidgets('while a password field has focus, no label at all', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutPage(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const TextField(obscureText: true),
              TextButton(onPressed: () {}, child: const Text('Next key')),
            ],
          ),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    final app = tester.element(find.byType(MaterialApp));
    final tap = describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(find.text('Next key')),
      maskSelectors: const {},
    );
    expect(tap?.target, 'TextButton');
    expect(tap?.label, isNull);
  });

  test('labels lose control and format characters', () {
    final tap = RawTap(
      DateTime(2026),
      target: 'TextButton',
      label: 'Pay\u202E now\u200B',
    );
    expect((tap.toContract(Redactor()) as c.TapLineV1).label, 'Pay now');
  });

  test('a label is redacted before it is shortened', () {
    final tap = RawTap(
      DateTime(2026),
      target: 'TextButton',
      label: '${'x' * 90} jane.doe@example.com',
    );
    final label = (tap.toContract(Redactor()) as c.TapLineV1).label!;
    expect(label, isNot(contains('jane')));
    expect(label.length, lessThanOrEqualTo(100));
  });

  testWidgets('a navigation bar: the destination tapped, not the first', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
            ],
          ),
        ),
      ),
    );
    final app = tester.element(find.byType(MaterialApp));
    final tap = describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(find.byIcon(Icons.search)),
      maskSelectors: const {},
    );
    expect((tap?.target, tap?.label), ('NavigationDestination', 'Search'));
  });

  testWidgets('a bottom navigation bar is never the target', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomNavigationBar(
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
              BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Find'),
            ],
          ),
        ),
      ),
    );
    final app = tester.element(find.byType(MaterialApp));
    final tap = describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(find.byIcon(Icons.search)),
      maskSelectors: const {},
    );
    expect(tap?.target, isNot('BottomNavigationBar'));
    expect(tap?.label, isNot('Home'));
  });

  testWidgets('a page-wide detector (tap to unfocus) is not a control', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GestureDetector(
          onTap: () {},
          child: Scaffold(
            body: Column(
              children: [
                const Text('Order summary'),
                TextButton(onPressed: () {}, child: const Text('Pay now')),
              ],
            ),
          ),
        ),
      ),
    );
    final app = tester.element(find.byType(MaterialApp));
    RawTap? at(Finder f) => describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(f),
      maskSelectors: const {},
    );
    expect(at(find.text('Order summary')), isNull);
    expect(at(find.text('Pay now'))?.label, 'Pay now');
  });

  testWidgets('controls are matched by type, so renamed ones still count', (
    tester,
  ) async {
    final tap = await _tapOn(
      tester,
      _RenamedButton(onPressed: () {}, child: const Text('Checkout')),
      find.text('Checkout'),
    );
    expect((tap?.target, tap?.label), ('_RenamedButton', 'Checkout'));
  });

  testWidgets('a menu item drawn through an overlay portal: no breadcrumb, '
      'no wrong one (known limit, sdk-dx review F15)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CheckoutPage(
          body: MenuAnchor(
            menuChildren: [
              MenuItemButton(onPressed: () {}, child: const Text('Export')),
            ],
            builder: (context, controller, _) => TextButton(
              onPressed: controller.open,
              child: const Text('More'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    final app = tester.element(find.byType(MaterialApp));
    final tap = describeTap(
      app,
      app.findRenderObject()! as RenderBox,
      tester.getCenter(find.text('Export')),
      maskSelectors: const {},
    );
    expect(tap, isNull);
  });

  testWidgets('pointer down stays cheap in a deep tree', (tester) async {
    Widget deep(int n) => n == 0
        ? TextButton(onPressed: () {}, child: const Text('Deep button'))
        : Padding(padding: EdgeInsets.zero, child: deep(n - 1));
    await tester.pumpWidget(MaterialApp(home: CheckoutPage(body: deep(400))));
    final app = tester.element(find.byType(MaterialApp));
    final host = app.findRenderObject()! as RenderBox;
    final point = tester.getCenter(find.text('Deep button'));
    final result = BoxHitTestResult();
    host.hitTest(result, position: point);
    final hit = deepestHit(result)!;
    final watch = Stopwatch()..start();
    for (var i = 0; i < 50; i++) {
      prepareTap(app, host, hit, maskSelectors: const {});
    }
    // Generous for a test machine; the quadratic version took far longer.
    expect(watch.elapsedMicroseconds / 50, lessThan(2000));
  });
}

class _RenamedButton extends TextButton {
  const _RenamedButton({required super.onPressed, required super.child});
}
