import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/settings_emotes/settings_emotes.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:hermes/widgets/avatar.dart';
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

class _Client extends Client {
  _Client(DatabaseApi database) : super('copy test', database: database);

  @override
  UserId? get userID => UserId('@me:example.org');

  final stateWrites = <(String, String, Map<String, Object?>)>[];

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async {
    accountData[type] = BasicEvent(type: type, content: content);
  }

  @override
  Future<EventId> setRoomStateWithKey(
    RoomId roomId,
    String eventType,
    String stateKey,
    Map<String, Object?> body,
  ) async {
    stateWrites.add((roomId, stateKey, body));
    return EventId('\$written');
  }
}

void main() {
  late _Client client;

  Future<void> mount(WidgetTester tester, {String? roomId}) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = _Client(
      await MatrixSdkDatabase.init(
        'copy test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    void room(
      String id,
      String name,
      int myPowerLevel, {
      Map? pack,
      String? avatar,
    }) {
      final room = Room(id: RoomId(id), client: client);
      Event state(String type, String stateKey, Map<String, Object?> content) =>
          Event(
            content: content,
            type: type,
            stateKey: stateKey,
            eventId: EventId('\$$id$type$stateKey'),
            senderId: UserId('@alice:example.org'),
            originServerTs: DateTime(2026, 12, 13),
            room: room,
          );
      room
        ..setState(state(EventTypes.RoomName, '', {'name': name}))
        ..setState(
          state(EventTypes.RoomPowerLevels, '', {
            'users': {'@me:example.org': myPowerLevel},
            'state_default': 50,
          }),
        );
      if (avatar != null) {
        room.setState(state(EventTypes.RoomAvatar, '', {'url': avatar}));
      }
      if (pack != null) {
        room.setState(
          state('im.ponies.room_emotes', 'cats', pack.cast<String, Object?>()),
        );
      }
      client.rooms.add(room);
    }

    room(
      '!b:example.org',
      'Cat room',
      100,
      avatar: 'mxc://example.org/cat-room',
      pack: {
        'pack': {'display_name': 'Cats'},
        'images': {
          'joy_cat': {'url': 'mxc://example.org/joy', 'body': '😹'},
          'mine': {'url': 'mxc://example.org/mine'},
        },
      },
    );
    room('!c:example.org', 'Read only room', 0);
    room('!d:example.org', 'Dog room', 100);
    client.accountData['im.ponies.user_emotes'] = BasicEvent(
      type: 'im.ponies.user_emotes',
      content: {
        'images': {
          'mine': {'url': 'mxc://example.org/mine'},
          'wave': {
            'url': 'mxc://example.org/wave',
            'usage': ['sticker'],
          },
        },
      },
    );
    client.accountData[enabledEmotePacksType] = BasicEvent(
      type: enabledEmotePacksType,
      content: {
        'rooms': {
          '!b:example.org': {'cats': {}},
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
          home: EmotesSettings(roomId: roomId),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String menuEntry) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuButton),
      ),
    );
    await settle(tester);
    await tester.tap(find.text(menuEntry));
    await settle(tester);
  }

  testWidgets('copying a pack into a new room pack keeps it whole', (
    tester,
  ) async {
    await mount(tester);
    await choose(tester, 'Copy to…');
    expect(find.text('Dog room'), findsOneWidget);
    tester.testTextInput.enterText('cat');
    await settle(tester);
    expect(find.text('Dog room'), findsNothing);
    expect(find.text('Cat room'), findsOneWidget);
    expect(find.text('Read only room'), findsNothing);
    expect(find.text('My emojis and stickers'), findsNothing);

    await tester.tap(find.text('Cat room'));
    await settle(tester);
    expect(find.text('Cats'), findsOneWidget);
    await tester.tap(find.text('New sticker pack'));
    await settle(tester);
    tester.testTextInput.enterText('Party Pack');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    final (roomId, stateKey, content) = client.stateWrites.single;
    expect((roomId, stateKey), ('!b:example.org', 'party_pack'));
    expect(content['pack'], {'display_name': 'Party Pack'});
    expect(content['images'], {
      'mine': {'url': 'mxc://example.org/mine'},
      'wave': {
        'url': 'mxc://example.org/wave',
        'usage': ['sticker'],
      },
    });
    expect(find.text('2 images copied to Party Pack'), findsOneWidget);
    expect(
      (client.accountData['im.ponies.user_emotes']!.content['images'] as Map)
          .length,
      2,
    );
  });

  testWidgets('moving a room pack empties it and moves its global use', (
    tester,
  ) async {
    await mount(tester, roomId: '!b:example.org');
    await choose(tester, 'Move to…');
    await tester.tap(find.text('My emojis and stickers'));
    await settle(tester);

    final images =
        client.accountData['im.ponies.user_emotes']!.content['images'] as Map;
    expect(images.keys, ['mine', 'wave', 'joy_cat']);
    expect(images['joy_cat'], {'url': 'mxc://example.org/joy', 'body': '😹'});

    final (roomId, stateKey, emptied) = client.stateWrites.single;
    expect((roomId, stateKey), ('!b:example.org', 'cats'));
    expect(emptied, {
      'pack': {'display_name': 'Cats'},
      'images': <String, Object?>{},
    });
    expect(enabledEmotePacks(client), isEmpty);
    expect(listedEmotePacks(client), isEmpty);
    expect(
      find.text('1 image copied to My emojis and stickers'),
      findsOneWidget,
    );
    expect(find.text('No emotes found. 😕'), findsOneWidget);
  });

  testWidgets('a new pack keeps the source room avatar as its thumbnail', (
    tester,
  ) async {
    await mount(tester, roomId: '!b:example.org');
    await choose(tester, 'Move to…');
    await tester.tap(find.text('Dog room'));
    await settle(tester);
    await tester.tap(find.text('New sticker pack'));
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    final [(created, _, newPack), (emptiedRoom, _, emptied)] =
        client.stateWrites;
    expect(created, '!d:example.org');
    expect(newPack['pack'], {
      'display_name': 'Cats',
      'avatar_url': 'mxc://example.org/cat-room',
    });
    expect(emptiedRoom, '!b:example.org');
    expect(emptied['pack'], {'display_name': 'Cats'});
  });

  testWidgets('editors can change the pack thumbnail above its name', (
    tester,
  ) async {
    await mount(tester, roomId: '!b:example.org');
    final thumbnail = tester.widget<Avatar>(
      find.byWidgetPredicate(
        (widget) => widget is Avatar && widget.onTap != null,
      ),
    );
    expect(thumbnail.mxContent.toString(), 'mxc://example.org/cat-room');
    expect(find.byTooltip('Change the pack thumbnail'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byTooltip('Change the pack thumbnail')).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(TextField, 'Cats')).dy),
    );

    await tester.pumpWidget(const SizedBox());
    await mount(tester, roomId: '!c:example.org');
    expect(find.byTooltip('Change the pack thumbnail'), findsNothing);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
