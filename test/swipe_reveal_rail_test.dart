import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/pages/chat_list/swipe_reveal_rail.dart';
import 'package:material_ui/material_ui.dart';

const _railWidth = 62.0;

Future<void> _mount(
  WidgetTester tester, {
  bool swipeToReveal = true,
  TextDirection direction = TextDirection.ltr,
  bool settle = true,
  double extraRailWidth = 0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: SwipeRevealRail(
            swipeToReveal: swipeToReveal,
            railWidth: _railWidth,
            rail: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  key: Key('rail'),
                  width: _railWidth,
                  height: 100,
                  child: ColoredBox(color: Colors.blue),
                ),
                SizedBox(width: extraRailWidth),
              ],
            ),
            child: ListView(
              key: const Key('chats'),
              children: [
                for (var i = 0; i < 50; i++)
                  SizedBox(height: 60, child: Text('Chat $i')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

double _revealed(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('swipe_reveal_rail'))).width;

Future<TestGesture> _drag(
  WidgetTester tester,
  double dx, {
  int steps = 10,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const Key('chats'))),
  );
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(dx / steps, 0));
    await tester.pump(const Duration(milliseconds: 50));
  }
  return gesture;
}

void main() {
  testWidgets('without swiping the rail is always shown', (tester) async {
    await _mount(tester, swipeToReveal: false);
    expect(find.byKey(const Key('swipe_reveal_rail')), findsNothing);
    expect(tester.getSize(find.byKey(const Key('rail'))).width, _railWidth);
    expect(tester.getTopLeft(find.byKey(const Key('chats'))).dx, _railWidth);
  });

  testWidgets('the rail follows the finger and a short swipe springs back', (
    tester,
  ) async {
    await _mount(tester);
    expect(_revealed(tester), 0);
    final gesture = await _drag(tester, 40);
    expect(_revealed(tester), greaterThan(10));
    expect(_revealed(tester), lessThan(_railWidth / 2));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);
  });

  testWidgets('a long swipe opens and a left swipe closes', (tester) async {
    await _mount(tester);
    var gesture = await _drag(tester, 120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);
    expect(tester.getTopLeft(find.byKey(const Key('chats'))).dx, _railWidth);

    gesture = await _drag(tester, 120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);

    gesture = await _drag(tester, -120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);
  });

  testWidgets('a quick flick opens it', (tester) async {
    await _mount(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('chats'))),
    );
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(
        const Offset(5, 0),
        timeStamp: Duration(milliseconds: 8 * i),
      );
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(_revealed(tester), lessThan(_railWidth / 2));
    await gesture.up(timeStamp: const Duration(milliseconds: 48));
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);
  });

  testWidgets('scrolling the chats does not move the rail', (tester) async {
    await _mount(tester);
    await tester.drag(find.byKey(const Key('chats')), const Offset(5, -300));
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);
    expect(find.text('Chat 0'), findsNothing);
  });

  testWidgets('right-to-left layouts swipe the other way', (tester) async {
    await _mount(tester, direction: TextDirection.rtl);
    var gesture = await _drag(tester, 120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);

    gesture = await _drag(tester, -120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);
  });

  testWidgets('opening a page closes the rail but a dialog does not', (
    tester,
  ) async {
    await _mount(tester);
    final gesture = await _drag(tester, 120);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);
    final context = tester.element(find.byKey(const Key('chats')));

    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(_revealed(tester), _railWidth);

    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Chat page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);
  });

  testWidgets('pinning and unpinning slides the rail and keeps the chats', (
    tester,
  ) async {
    await _mount(tester, swipeToReveal: false);
    final chats = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('chats')),
        matching: find.byType(Scrollable),
      ),
    );
    chats.position.jumpTo(300);
    double reveal() => SwipeRevealRail.revealOf(
      tester.element(find.byKey(const Key('chats'))),
    ).value;
    expect(reveal(), 1);

    await _mount(tester, swipeToReveal: true, settle: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_revealed(tester), inExclusiveRange(0, _railWidth));
    await tester.pumpAndSettle();
    expect(_revealed(tester), 0);
    expect(reveal(), 0);
    expect(chats.mounted, isTrue);
    expect(chats.position.pixels, 300);

    await _mount(tester, swipeToReveal: false, settle: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_revealed(tester), inExclusiveRange(0, _railWidth));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('swipe_reveal_rail')), findsNothing);
    expect(tester.getSize(find.byKey(const Key('rail'))).width, _railWidth);
    expect(reveal(), 1);
    expect(chats.position.pixels, 300);
  });

  testWidgets('a wider pinned rail slides in without overflowing', (
    tester,
  ) async {
    await _mount(tester, extraRailWidth: 1);
    await _mount(
      tester,
      swipeToReveal: false,
      extraRailWidth: 1,
      settle: false,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(const Key('rail'))).width, _railWidth);
  });
}
