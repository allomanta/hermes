import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/widgets/stop_scroll_on_pointer_down.dart';
import 'package:material_ui/material_ui.dart';

Future<(ScrollController, List<int>)> _mount(
  WidgetTester tester, {
  required bool stopOnPointerDown,
}) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final taps = <int>[];
  final list = ListView.builder(
    controller: controller,
    itemCount: 500,
    itemBuilder: (context, i) => GestureDetector(
      onTap: () => taps.add(i),
      child: SizedBox(height: 60, child: Text('Item $i')),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: stopOnPointerDown
            ? StopScrollOnPointerDown(controller: controller, child: list)
            : list,
      ),
    ),
  );
  return (controller, taps);
}

Future<void> _trackpadFling(WidgetTester tester, Offset at) async {
  final pointer = TestPointer(2, PointerDeviceKind.trackpad);
  await tester.sendEventToBinding(pointer.panZoomStart(at));
  var pan = Offset.zero;
  for (var i = 1; i <= 10; i++) {
    pan += const Offset(0, -40);
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(
        at,
        pan: pan,
        timeStamp: Duration(milliseconds: 10 * i),
      ),
    );
  }
  await tester.sendEventToBinding(
    pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 110)),
  );
}

void main() {
  for (final stopOnPointerDown in [false, true]) {
    testWidgets('a click during a trackpad fling '
        '${stopOnPointerDown ? 'stops' : 'does not stop'} the scroll', (
      tester,
    ) async {
      final (controller, taps) = await _mount(
        tester,
        stopOnPointerDown: stopOnPointerDown,
      );
      await _trackpadFling(tester, const Offset(200, 300));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.position.isScrollingNotifier.value, isTrue);

      final click = await tester.startGesture(
        const Offset(200, 300),
        kind: PointerDeviceKind.mouse,
      );
      await click.up();
      await tester.pump();
      final afterClick = controller.offset;
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, hasLength(1));
      if (stopOnPointerDown) {
        expect(controller.offset, afterClick);
      } else {
        expect(controller.offset, greaterThan(afterClick));
      }
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a second finger does not interrupt a drag', (tester) async {
    final (controller, _) = await _mount(tester, stopOnPointerDown: true);
    final drag = await tester.startGesture(const Offset(200, 400));
    await drag.moveBy(const Offset(0, -50));
    await tester.pump();
    final second = await tester.startGesture(const Offset(100, 300));
    final before = controller.offset;
    await second.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(controller.offset, greaterThan(before));
    await second.up();
    await drag.up();
    await tester.pumpAndSettle();
  });
}
