import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/markdown_context_builder.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<TextEditingController> mount(WidgetTester tester, String text) async {
    final controller = TextEditingController(text: text);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: TextField(
                controller: controller,
                maxLines: null,
                contextMenuBuilder: (_, state) => MarkdownContextBuilder(
                  editableTextState: state,
                  controller: controller,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return controller;
  }

  Future<void> openMenu(
    WidgetTester tester,
    TextEditingController controller,
    TextSelection selection,
  ) async {
    await tester.tap(find.byType(TextField));
    await tester.pump(const Duration(milliseconds: 500));
    controller.selection = selection;
    await tester.pump();
    final click = await tester.startGesture(
      tester.getBottomRight(find.byType(TextField)) - const Offset(4, 4),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await click.up();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 300));
  }

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('formatting without a selection puts the cursor inside', (
    tester,
  ) async {
    final controller = await mount(tester, 'hello');
    await openMenu(
      tester,
      controller,
      const TextSelection.collapsed(offset: 5),
    );
    expect(find.text('Link'), findsNothing);
    await choose(tester, 'Bold text');
    expect(controller.text, 'hello****');
    expect(controller.selection, const TextSelection.collapsed(offset: 7));
    expect(find.text('Bold text'), findsNothing);
  }, variant: desktop);

  testWidgets('formatting a selection wraps it and moves past it', (
    tester,
  ) async {
    final controller = await mount(tester, 'hello world');
    await openMenu(
      tester,
      controller,
      const TextSelection(baseOffset: 0, extentOffset: 11),
    );
    expect(find.text('Link'), findsOneWidget);
    await choose(tester, 'Strikethrough');
    expect(controller.text, '~~hello world~~');
    expect(controller.selection, const TextSelection.collapsed(offset: 15));
  }, variant: desktop);

  testWidgets('quoting without a selection quotes the current line', (
    tester,
  ) async {
    final controller = await mount(tester, 'first\nsecond line');
    await openMenu(
      tester,
      controller,
      const TextSelection.collapsed(offset: 9),
    );
    await choose(tester, 'Quote text');
    expect(controller.text, 'first\n>> second line');
    expect(controller.selection, const TextSelection.collapsed(offset: 12));

    controller.text = 'start';
    await openMenu(
      tester,
      controller,
      const TextSelection.collapsed(offset: 0),
    );
    await choose(tester, 'Quote text');
    expect(controller.text, '>> start');
    expect(tester.takeException(), isNull);
  }, variant: desktop);
}
