import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/widgets/secondary_click_detector.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<(List<Offset>, List<String>)> mount(
    WidgetTester tester, {
    bool Function()? enabled,
  }) async {
    final rightClicks = <Offset>[];
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionArea(
            child: Center(
              child: SecondaryClickDetector(
                enabled: enabled,
                onSecondaryTapUp: (details) =>
                    rightClicks.add(details.globalPosition),
                child: GestureDetector(
                  onTap: () => taps.add('tap'),
                  child: const Text('Hello there'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return (rightClicks, taps);
  }

  Future<void> rightClick(
    WidgetTester tester, {
    Duration hold = Duration.zero,
  }) async {
    final click = await tester.startGesture(
      tester.getCenter(find.text('Hello there')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump(hold);
    await click.up();
    await tester.pump(const Duration(milliseconds: 300));
  }

  final selectionMenu = find.textContaining(
    RegExp('select all|copy', caseSensitive: false),
  );

  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    testWidgets(
      'a right click opens our menu instead of the selection menu on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        final (rightClicks, taps) = await mount(tester);

        await rightClick(tester);
        await rightClick(tester, hold: const Duration(milliseconds: 400));
        expect(rightClicks, hasLength(2));
        expect(selectionMenu, findsNothing);
        expect(taps, isEmpty);

        await tester.tap(find.text('Hello there'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(taps, ['tap']);
        expect(rightClicks, hasLength(2));
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets('selected text keeps the selection menu', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final (rightClicks, _) = await mount(tester, enabled: () => false);
    await rightClick(tester);
    expect(rightClicks, isEmpty);
    expect(selectionMenu, findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
