import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/input_bar.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:hermes/widgets/mxc_image.dart';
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
  late TextEditingController controller;
  late List<ImagePackImageContent> sent;
  late List<String> submitted;

  Future<void> mount(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = Client(
      'suggestions test',
      database: await MatrixSdkDatabase.init(
        'suggestions test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    final room = Room(id: RoomId('!room:example.org'), client: client);
    void pack(String stateKey, List<String> usage, Map<String, Object> images) {
      room.setState(
        Event(
          content: {
            'pack': {'usage': usage},
            'images': images,
          },
          type: 'im.ponies.room_emotes',
          stateKey: stateKey,
          eventId: EventId('\$$stateKey'),
          senderId: UserId('@alice:example.org'),
          originServerTs: DateTime(2026, 12, 12),
          room: room,
        ),
      );
    }

    pack(
      'cats',
      ['sticker'],
      {
        'joy_cat-joy': {'url': 'mxc://example.org/cat', 'body': '😹😂'},
        'rofl': {'url': 'mxc://example.org/rofl', 'body': '🤣'},
        'joy': {'url': 'mxc://example.org/joy', 'body': '😂'},
        'thumbsup': {'url': 'mxc://example.org/thumb', 'body': '👍'},
        'waving': {'url': 'mxc://example.org/wave', 'body': 'Waving 😂'},
      },
    );
    pack(
      'emotes',
      ['emoticon'],
      {
        'laugh': {'url': 'mxc://example.org/laugh', 'body': '😂'},
        'party': {'url': 'mxc://example.org/party'},
        'rage': {'url': 'mxc://example.org/rage', 'body': '😂😠'},
      },
    );

    controller = TextEditingController();
    addTearDown(controller.dispose);
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    sent = [];
    submitted = [];
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: 400,
                child: InputBar(
                  room: room,
                  controller: controller,
                  focusNode: focusNode,
                  suggestionEmojis: const [],
                  decoration: const InputDecoration(),
                  autofocus: false,
                  onSubmitted: submitted.add,
                  onChanged: (_) {},
                  onStickerSelected: sent.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 100));
  }

  List<String> shownStickers(WidgetTester tester) => [
    for (final image in tester.widgetList<MxcImage>(find.byType(MxcImage)))
      image.uri.toString(),
  ];

  testWidgets('a lone emoji suggests the stickers tagged with it', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, '😂');
    expect(shownStickers(tester), [
      'mxc://example.org/cat',
      'mxc://example.org/joy',
      'mxc://example.org/wave',
      'mxc://example.org/rofl',
    ]);

    await type(tester, '🤣');
    expect(shownStickers(tester), [
      'mxc://example.org/rofl',
      'mxc://example.org/cat',
      'mxc://example.org/joy',
      'mxc://example.org/wave',
    ]);

    await type(tester, '👍🏽');
    expect(shownStickers(tester), ['mxc://example.org/thumb']);
  });

  testWidgets('choosing a sticker sends it and clears the input', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, '😂');
    await tester.tap(find.byType(MxcImage).at(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent.single.url.toString(), 'mxc://example.org/joy');
    expect(controller.text, isEmpty);
    expect(find.byType(MxcImage), findsNothing);
  });

  testWidgets('other text gets no sticker suggestions', (tester) async {
    await mount(tester);
    for (final text in ['hi 😂', '😂😂', 'a', '🫨']) {
      await type(tester, text);
      expect(find.byType(MxcImage), findsNothing, reason: text);
    }
    expect(sent, isEmpty);
  });

  testWidgets('submitting a lone emoji still sends the emoji', (tester) async {
    await mount(tester);
    await type(tester, '😂');
    expect(find.byType(MxcImage), findsWidgets);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, isEmpty);
    expect(submitted, isNotEmpty);
    expect(submitted, everyElement('😂'));
  });

  testWidgets('a backslash suggests commands and a slash does not', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, '/pla');
    expect(find.textContaining('plain'), findsNothing);
    await type(tester, r'\pla');
    final plain = find.textContaining(r'\plain');
    expect(plain, findsOneWidget);
    await tester.tap(plain);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.text, r'\plain ');
  });

  testWidgets('emote suggestions show a large image and its emojis only', (
    tester,
  ) async {
    await mount(tester);
    Finder row(String url) => find.ancestor(
      of: find.byWidgetPredicate(
        (widget) => widget is MxcImage && widget.uri.toString() == url,
      ),
      matching: find.byType(InkWell),
    );

    await type(tester, ':laug');
    final laugh = row('mxc://example.org/laugh');
    expect(laugh, findsOneWidget);
    expect(
      tester.getSize(
        find.descendant(of: laugh, matching: find.byType(MxcImage)),
      ),
      const Size(120, 120),
    );
    expect(tester.getSize(laugh).width, lessThanOrEqualTo(280));
    expect(
      find.descendant(of: laugh, matching: find.text('😂')),
      findsOneWidget,
    );
    expect(find.textContaining('laugh'), findsNothing);
    expect(find.textContaining('emotes'), findsNothing);

    await type(tester, ':part');
    final party = row('mxc://example.org/party');
    expect(party, findsOneWidget);
    expect(
      find.descendant(of: party, matching: find.byType(Text)),
      findsNothing,
    );
  });

  testWidgets('a :name suggestion in an empty message sends the sticker', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, ':laug');
    await tester.tap(find.byType(MxcImage).first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent.single.url.toString(), 'mxc://example.org/laugh');
    expect(controller.text, isEmpty);
  });

  testWidgets('a :name suggestion after other text is inserted', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, 'hi :laug');
    await tester.tap(find.byType(MxcImage).first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, isEmpty);
    expect(controller.text, 'hi :laugh: ');
  });

  testWidgets('an empty message also suggests sticker-only packs by name', (
    tester,
  ) async {
    await mount(tester);
    List<String> shown() => [
      for (final image in tester.widgetList<MxcImage>(find.byType(MxcImage)))
        image.uri.toString(),
    ];
    await type(tester, ':thumbs');
    expect(shown(), ['mxc://example.org/thumb']);
    await type(tester, 'hi :thumbs');
    expect(shown(), isEmpty);
  });

  testWidgets('a :name search with several words ranks full matches first', (
    tester,
  ) async {
    await mount(tester);
    await type(tester, 'hi :joy_angry');
    expect(shownStickers(tester), [
      'mxc://example.org/rage',
      'mxc://example.org/laugh',
    ]);
  });
}
