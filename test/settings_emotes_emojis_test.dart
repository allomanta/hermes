import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/settings_emotes/settings_emotes.dart';
import 'package:hermes/pages/settings_emotes/sticker_emoji_dialog.dart';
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

Future<Client> _client() async => Client(
  'emotes test',
  database: await MatrixSdkDatabase.init(
    'emotes test',
    database: await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
    ),
  ),
);

Future<EmotesSettingsController> _mount(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final client = await _client();
  client.accountData['im.ponies.user_emotes'] = BasicEvent(
    type: 'im.ponies.user_emotes',
    content: {
      'images': {
        'joy': {'url': 'mxc://example.org/joy', 'body': '😂'},
        'joy_cat-joy': {'url': 'mxc://example.org/cat', 'body': '😹😂'},
        'waving': {'url': 'mxc://example.org/wave', 'body': 'Waving cat'},
        'custom-name': {'url': 'mxc://example.org/thumb', 'body': '👍'},
      },
    },
  );
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<MatrixState>.value(
      value: _Matrix(client),
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: const EmotesSettings(roomId: null),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  return tester.state<EmotesSettingsController>(find.byType(EmotesSettings));
}

void main() {
  testWidgets('rows show the emojis and offer the right actions', (
    tester,
  ) async {
    await _mount(tester);
    expect(find.text('😹 😂'), findsOneWidget);
    expect(find.text('Add emojis'), findsOneWidget);
    expect(find.text('Use emoji name'), findsOneWidget);
  });

  testWidgets('a custom name can go back to the emoji name in place', (
    tester,
  ) async {
    final controller = await _mount(tester);
    await tester.tap(find.text('Use emoji name'));
    await tester.pump();
    expect(controller.pack!.images.keys, [
      'joy',
      'joy_cat-joy',
      'waving',
      'thumbsup',
    ]);
    expect(controller.showSave, isTrue);
    expect(find.text('Use emoji name'), findsNothing);
  });

  testWidgets('changing the emojis renames a generated name', (tester) async {
    final controller = await _mount(tester);
    await tester.tap(find.text('😹 😂'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(StickerEmojiDialog), findsOneWidget);
    expect(find.text(':joy_cat-joy:'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('sticker_emoji_0')),
        matching: find.byType(Icon),
      ),
    );
    await tester.pump();
    expect(find.text(':joy:'), findsOneWidget);
    await tester.tap(find.text('Ok'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(controller.pack!.images.keys, [
      'joy',
      'joy-2',
      'waving',
      'custom-name',
    ]);
    expect(controller.pack!.images['joy-2']!.body, '😂');
  });

  testWidgets('a taken name gets a number instead of an error', (tester) async {
    final controller = await _mount(tester);
    final field = find.widgetWithText(TextField, 'waving');
    await tester.enterText(field, 'joy');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(controller.pack!.images.keys, [
      'joy',
      'joy_cat-joy',
      'joy-2',
      'custom-name',
    ]);
    expect(controller.pack!.images['joy-2']!.body, 'Waving cat');
  });

  testWidgets('the dialog picks up to three emojis and can be skipped', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = await _client();
    List<String>? result = const [];
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await showDialog<List<String>>(
                  context: context,
                  builder: (_) => StickerEmojiDialog(
                    image: Uri.parse('mxc://example.org/sticker'),
                    initial: const ['😹', '😂'],
                    skippable: true,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(':joy_cat-joy:'), findsOneWidget);

    final grid = find.descendant(
      of: find.byType(StickerEmojiDialog),
      matching: find.text('😀'),
    );
    await tester.tap(grid.first);
    await tester.pump();
    expect(find.text(':joy_cat-joy-grinning:'), findsOneWidget);
    await tester.tap(grid.first);
    await tester.pump();
    expect(find.byKey(const Key('sticker_emoji_3')), findsNothing);

    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(result, isNull);
  });
}
