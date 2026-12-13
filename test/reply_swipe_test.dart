import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/reply_swipe.dart';
import 'package:material_ui/material_ui.dart';

Future<List<String>> _swipe(
  WidgetTester tester, {
  required double dx,
  TextDirection direction = TextDirection.ltr,
  bool rightToLeft = false,
  bool cancel = false,
}) async {
  final replies = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Center(
          child: ReplySwipe(
            rightToLeft: rightToLeft,
            onReply: () => replies.add('reply'),
            child: const SizedBox(width: 300, height: 60, child: Text('msg')),
          ),
        ),
      ),
    ),
  );
  final gesture = await tester.startGesture(tester.getCenter(find.text('msg')));
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(Offset(dx / 10, 0));
    await tester.pump();
  }
  if (cancel) {
    await gesture.cancel();
  } else {
    await gesture.up();
  }
  await tester.pumpAndSettle();
  return replies;
}

void main() {
  testWidgets('swiping towards the end replies in LTR', (tester) async {
    expect(await _swipe(tester, dx: 90), ['reply']);
  });

  testWidgets('swiping the wrong way does not reply', (tester) async {
    expect(await _swipe(tester, dx: -90), isEmpty);
  });

  testWidgets('direction is mirrored in RTL locales', (tester) async {
    expect(await _swipe(tester, dx: -90, direction: TextDirection.rtl), [
      'reply',
    ]);
    expect(await _swipe(tester, dx: 90, direction: TextDirection.rtl), isEmpty);
  });

  testWidgets('rightToLeft setting swipes from the end', (tester) async {
    expect(await _swipe(tester, dx: -90, rightToLeft: true), ['reply']);
    expect(
      await _swipe(
        tester,
        dx: 90,
        rightToLeft: true,
        direction: TextDirection.rtl,
      ),
      ['reply'],
    );
  });

  testWidgets('a cancelled drag does not reply and snaps back', (tester) async {
    expect(await _swipe(tester, dx: 90, cancel: true), isEmpty);
    expect(
      tester.getCenter(find.text('msg')),
      tester.getCenter(find.byType(Center).last),
    );
  });

  testWidgets('a new swipe during the snap back continues from there', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ReplySwipe(
            onReply: () {},
            child: const SizedBox(width: 300, height: 60, child: Text('msg')),
          ),
        ),
      ),
    );
    final rest = tester.getCenter(find.text('msg'));
    var gesture = await tester.startGesture(rest);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(9, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 60));
    final midway = tester.getCenter(find.text('msg')).dx;
    expect(midway, greaterThan(rest.dx));

    gesture = await tester.startGesture(tester.getCenter(find.text('msg')));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(2, 0));
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(tester.getCenter(find.text('msg')).dx, greaterThan(midway));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('msg')), rest);
    expect(tester.takeException(), isNull);
  });
}
