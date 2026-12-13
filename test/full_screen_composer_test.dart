import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/full_screen_composer.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Matrix extends Fake with Diagnosticable implements MatrixState {
  _Matrix(this.client);
  @override
  final Client client;
}

void main() {
  late TextEditingController text;
  late GlobalKey sourceKey;
  bool? result;
  final composer = find.byType(FullScreenComposer);

  Future<void> open(WidgetTester tester) async {
    text = TextEditingController(text: 'draft');
    addTearDown(text.dispose);
    sourceKey = GlobalKey();
    result = null;
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = Client(
      'composer test',
      database: await MatrixSdkDatabase.init(
        'composer test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    final room = Room(id: RoomId('!room:example.org'), client: client);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            transitionsBuilder: (context, animation, secondary, child) =>
                SlideTransition(
                  position: Tween(
                    begin: Offset.zero,
                    end: const Offset(-0.3, 0),
                  ).animate(secondary),
                  child: child,
                ),
            pageBuilder: (context, animation, secondary) => Scaffold(
              body: Builder(
                builder: (context) => Align(
                  alignment: Alignment.bottomCenter,
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(key: sourceKey, controller: text),
                      ),
                      IconButton(
                        icon: const Icon(Icons.open_in_full),
                        onPressed: () async {
                          result = await Navigator.of(context).push(
                            FullScreenComposerRoute(
                              sourceRect: () {
                                final box =
                                    sourceKey.currentContext!.findRenderObject()
                                        as RenderBox;
                                return box.localToGlobal(Offset.zero) &
                                    box.size;
                              },
                              color: Colors.white,
                              textController: text,
                              room: room,
                              fieldBuilder: (focusNode) => TextField(
                                key: const Key('composer_field'),
                                controller: text,
                                focusNode: focusNode,
                                autofocus: true,
                                expands: true,
                                maxLines: null,
                                scrollPhysics: FullScreenComposer.scrollPhysics,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.open_in_full));
    await tester.pump();
    await tester.pump();
    final clip = tester.widget<ClipRRect>(
      find.ancestor(of: composer, matching: find.byType(ClipRRect)).first,
    );
    final start = clip.clipper!.getClip(Size.zero);
    final source = tester.getRect(find.byKey(sourceKey));
    expect(start.outerRect.top, moreOrLessEquals(source.top, epsilon: 1));
    expect(start.outerRect.height, moreOrLessEquals(source.height, epsilon: 1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getRect(find.byKey(sourceKey)), source);
    expect(tester.getSize(find.byType(FullScreenComposer)).height, 600);
    await tester.pumpAndSettle();
  }

  testWidgets('edits the shared draft and survives the keyboard closing', (
    tester,
  ) async {
    await open(tester);
    expect(composer, findsOneWidget);
    await tester.enterText(find.byKey(const Key('composer_field')), 'longer');
    expect(text.text, 'longer');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(composer, findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('a short pull springs back and a long pull closes', (
    tester,
  ) async {
    await open(tester);
    final handle = find.byKey(const Key('composer_close'));
    await tester.drag(handle, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(composer, findsOneWidget);
    expect(tester.getTopLeft(composer).dy, 0);

    await tester.drag(handle, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(composer, findsNothing);
    expect(result, isFalse);
  });

  testWidgets('pulling down past the top of the text closes', (tester) async {
    await open(tester);
    await tester.timedDrag(
      find.byKey(const Key('composer_field')),
      const Offset(0, 300),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(composer, findsNothing);
    expect(result, isFalse);
  });

  testWidgets('send and ctrl+enter close the editor as sent', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('composer_send')));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    await open(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(composer, findsNothing);
  });

  testWidgets('formatting buttons wrap the selection and keep focus', (
    tester,
  ) async {
    await open(tester);
    text.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.tap(find.byTooltip('Bold text'));
    await tester.pump();
    expect(text.text, '**draft**');
    expect(text.selection, const TextSelection.collapsed(offset: 9));

    await tester.tap(find.byTooltip('Code'));
    await tester.pump();
    expect(text.text, '**draft**``');
    expect(text.selection, const TextSelection.collapsed(offset: 10));

    await tester.tap(find.byTooltip('Quote text'));
    await tester.pump();
    expect(text.text, '>> **draft**``');
    final field = tester.widget<TextField>(
      find.byKey(const Key('composer_field')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('the preview shows the message as it will be sent', (
    tester,
  ) async {
    await open(tester);
    text.text = 'Some **bold** text';
    await tester.tap(find.byKey(const Key('composer_preview')));
    await tester.pumpAndSettle();
    final preview = find.byKey(const Key('composer_preview_content'));
    expect(preview, findsOneWidget);
    expect(find.byKey(const Key('composer_formatting')), findsNothing);
    final rendered = find.descendant(
      of: preview,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText().contains('bold') &&
            !widget.text.toPlainText().contains('*'),
      ),
    );
    expect(rendered, findsWidgets);
    expect(find.byKey(const Key('composer_field')), findsNothing);

    await tester.tap(find.byKey(const Key('composer_preview')));
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(find.byKey(const Key('composer_field')), findsOneWidget);
    expect(text.text, 'Some **bold** text');
    expect(tester.takeException(), isNull);
  });
}
