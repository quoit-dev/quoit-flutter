import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quoit/src/annotate/widget_path.dart';

class CheckoutPage extends StatelessWidget {
  const CheckoutPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Checkout')),
    drawer: const Drawer(child: Center(child: Text('menu'))),
    body: Center(
      child: ElevatedButton(onPressed: () {}, child: const Text('Pay')),
    ),
  );
}

class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({super.key});

  @override
  Widget build(BuildContext context) => const AlertDialog(title: Text('Sure?'));
}

class FilterSheet extends StatelessWidget {
  const FilterSheet({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 300, child: Center(child: Text('filters')));
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('home')));
}

final _nav = GlobalKey<NavigatorState>();

WidgetLocation _at(WidgetTester tester, Finder target) {
  final app = tester.element(find.byWidgetPredicate((w) => w is WidgetsApp));
  return locateAt(
    app,
    app.findRenderObject()! as RenderBox,
    tester.getCenter(target),
  );
}

BuildContext _ctx(WidgetTester tester) =>
    tester.element(find.byType(CheckoutPage));

Future<void> _checkout(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(navigatorKey: _nav, home: const _HomePage()),
  );
  unawaited(
    _nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const CheckoutPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home: a private page class still names the screen', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _HomePage()));
    final at = _at(tester, find.text('home'));
    expect(at.screen, '_HomePage');
    expect(at.path!.first, '_HomePage');
    expect(at.path!.last, 'RichText');
  });

  testWidgets('a pushed page; the path starts at the screen', (tester) async {
    await _checkout(tester);
    final at = _at(tester, find.text('Pay'));
    expect(at.screen, 'CheckoutPage');
    expect(at.path!.first, 'CheckoutPage');
    expect(at.path, isNot(contains('Navigator')));
    expect(at.path, contains('ElevatedButton'));
  });

  testWidgets('an open drawer belongs to its page', (tester) async {
    await _checkout(tester);
    Scaffold.of(tester.element(find.text('Pay'))).openDrawer();
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('menu')).screen, 'CheckoutPage');
  });

  testWidgets('a dialog names the app dialog class', (tester) async {
    await _checkout(tester);
    unawaited(
      showDialog<void>(
        context: _ctx(tester),
        builder: (_) => const ConfirmDialog(),
      ),
    );
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('Sure?')).screen, 'ConfirmDialog');
  });

  testWidgets('a dialog built inline names the framework dialog', (
    tester,
  ) async {
    await _checkout(tester);
    unawaited(
      showDialog<void>(
        context: _ctx(tester),
        builder: (_) => const AlertDialog(title: Text('Inline')),
      ),
    );
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('Inline')).screen, 'AlertDialog');
  });

  testWidgets('a bottom sheet names the sheet content', (tester) async {
    await _checkout(tester);
    unawaited(
      showModalBottomSheet<void>(
        context: _ctx(tester),
        builder: (_) => const FilterSheet(),
      ),
    );
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('filters')).screen, 'FilterSheet');
  });

  testWidgets('a nested navigator names the inner page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Navigator(
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => const CheckoutPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('Pay')).screen, 'CheckoutPage');
  });

  testWidgets('a Cupertino page', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) => CupertinoButton(
            onPressed: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const FilterSheet()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(_at(tester, find.text('filters')).screen, 'FilterSheet');
  });

  test('only type names are sent (security review S1)', () {
    for (final ok in ['CheckoutPage', '_HomePage', 'Box<int>', 'a5']) {
      expect(isTypeName(ok), isTrue, reason: ok);
    }
    for (final bad in ['Fix here', '[x](https://e)', 'a\nb', '`x`', '']) {
      expect(isTypeName(bad), isFalse, reason: bad);
    }
  });

  testWidgets('no route at all: no screen, path as before', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: WidgetsApp(
          color: const Color(0xFF000000),
          builder: _plain,
        ),
      ),
    );
    final at = _at(tester, find.text('plain'));
    expect(at.screen, isNull);
    expect(at.path!.last, 'RichText');
  });
}

Widget _plain(BuildContext context, Widget? child) =>
    const Center(child: Text('plain'));
