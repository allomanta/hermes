import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/settings_emotes/emote_packs_overview.dart';
import 'package:hermes/utils/emote_pack_list.dart';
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
  _Client(DatabaseApi database) : super('packs test', database: database);

  @override
  UserId? get userID => UserId('@me:example.org');

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async {}
}

void main() {
  late _Client client;
  late GoRouter router;

  Future<void> mount(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = _Client(
      await MatrixSdkDatabase.init(
        'packs test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    Room room(
      String id,
      String stateKey,
      String name,
      int images, {
      bool space = false,
    }) {
      final room = Room(id: RoomId(id), client: client);
      if (space) {
        room.setState(
          Event(
            content: {'type': 'm.space'},
            type: EventTypes.RoomCreate,
            stateKey: '',
            eventId: EventId('\$${id}create'),
            senderId: UserId('@alice:example.org'),
            originServerTs: DateTime(2026, 12, 12),
            room: room,
          ),
        );
      }
      room.setState(
        Event(
          content: {
            'pack': {'display_name': name},
            'images': {
              for (var i = 0; i < images; i++)
                'image$i': {'url': 'mxc://example.org/$id$i'},
            },
          },
          type: 'im.ponies.room_emotes',
          stateKey: stateKey,
          eventId: EventId('\$$id$stateKey'),
          senderId: UserId('@alice:example.org'),
          originServerTs: DateTime(2026, 12, 12),
          room: room,
        ),
      );
      client.rooms.add(room);
      return room;
    }

    room('!a:example.org', '', 'Party', 2);
    room('!b:example.org', 'cats', 'Cats', 1);
    room('!s:example.org', '', 'Space pack', 1, space: true);
    client.accountData[enabledEmotePacksType] = BasicEvent(
      type: enabledEmotePacksType,
      content: {
        'rooms': {
          '!a:example.org': {'': {}},
        },
      },
    );
    client.accountData[knownEmotePacksType] = BasicEvent(
      type: knownEmotePacksType,
      content: {
        'rooms': {
          '!b:example.org': {'cats': {}},
          '!gone:example.org': {'': {}},
          '!s:example.org': {'': {}},
        },
      },
    );
    client.accountData['im.ponies.user_emotes'] = BasicEvent(
      type: 'im.ponies.user_emotes',
      content: {
        'images': {
          'mine': {'url': 'mxc://example.org/mine'},
        },
      },
    );

    router = GoRouter(
      initialLocation: '/rooms/settings/chat/emotes',
      routes: [
        GoRoute(
          path: '/rooms',
          builder: (_, state) =>
              Text('space ${state.uri.queryParameters['spaceId']}'),
        ),
        GoRoute(
          path: '/rooms/:roomid',
          builder: (_, state) => Text('chat ${state.pathParameters['roomid']}'),
        ),
        GoRoute(
          path: '/rooms/settings/chat/emotes',
          builder: (_, _) => const EmotePacksOverview(),
          routes: [
            GoRoute(path: 'mine', builder: (_, _) => const Text('mine page')),
            GoRoute(
              path: 'pack',
              builder: (_, state) => Text(
                'pack ${state.uri.queryParameters['room']} '
                '${state.uri.queryParameters['key']}',
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp.router(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder tile(String name) => find.widgetWithText(ListTile, name);

  Finder menuOf(String name) => find.descendant(
    of: tile(name),
    matching: find.byWidgetPredicate((widget) => widget is PopupMenuButton),
  );

  bool switchOf(WidgetTester tester, String name) => tester
      .widget<Switch>(
        find.descendant(of: tile(name), matching: find.byType(Switch)),
      )
      .value;

  testWidgets('lists enabled and earlier packs with their state', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('1 image'), findsOneWidget);
    expect(find.textContaining('· 1 image'), findsNWidgets(2));
    expect(find.textContaining('· 2 images'), findsOneWidget);
    expect(switchOf(tester, 'Party'), isTrue);
    expect(switchOf(tester, 'Cats'), isFalse);
    expect(
      find.descendant(
        of: tile('!gone:example.org'),
        matching: find.text('You are no longer participating in this chat'),
      ),
      findsOneWidget,
    );
    final names = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .whereType<String>()
        .toList();
    expect(names, [
      'My emojis and stickers',
      'Packs from rooms',
      '!gone:example.org',
      'Cats',
      'Party',
      'Space pack',
    ]);
  });

  testWidgets('toggling and removing update the list right away', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(
      find.descendant(of: tile('Cats'), matching: find.byType(Switch)),
    );
    await settle(tester);
    expect(switchOf(tester, 'Cats'), isTrue);
    expect(enabledEmotePacks(client), {
      (roomId: '!a:example.org', stateKey: ''),
      (roomId: '!b:example.org', stateKey: 'cats'),
    });

    await tester.tap(menuOf('Party'));
    await settle(tester);
    await tester.tap(find.text('Remove from list'));
    await settle(tester);
    expect(tile('Party'), findsNothing);
    expect(enabledEmotePacks(client), {
      (roomId: '!b:example.org', stateKey: 'cats'),
    });
  });

  testWidgets('packs open for editing', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Cats'));
    await settle(tester);
    expect(find.text('pack !b:example.org cats'), findsOneWidget);

    router.go('/rooms/settings/chat/emotes');
    await settle(tester);
    await tester.tap(find.text('!gone:example.org'));
    await settle(tester);
    expect(find.textContaining('pack '), findsNothing);

    await tester.tap(find.text('My emojis and stickers'));
    await settle(tester);
    expect(find.text('mine page'), findsOneWidget);
  });

  testWidgets('a pack can take you to its chat', (tester) async {
    await mount(tester);
    Future<void> openMenu(String name) async {
      await tester.tap(menuOf(name));
      await settle(tester);
    }

    await openMenu('!gone:example.org');
    expect(find.text('Open chat'), findsNothing);
    expect(find.text('Remove from list'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await settle(tester);

    await openMenu('Cats');
    await tester.tap(find.text('Open chat'));
    await settle(tester);
    expect(find.text('chat !b:example.org'), findsOneWidget);

    router.go('/rooms/settings/chat/emotes');
    await settle(tester);
    await openMenu('Space pack');
    expect(find.text('Open chat'), findsNothing);
    await tester.tap(find.text('Open space'));
    await settle(tester);
    expect(find.text('space !s:example.org'), findsOneWidget);
  });

  testWidgets('packs can be dragged into a saved order', (tester) async {
    await mount(tester);
    List<String> names() => [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        if ((tile.title as Text?)?.data case final String name) name,
    ].skip(2).toList();
    expect(names(), ['!gone:example.org', 'Cats', 'Party', 'Space pack']);

    final handle = find.descendant(
      of: tile('Space pack'),
      matching: find.byIcon(Icons.drag_handle),
    );
    final distance =
        tester.getCenter(tile('!gone:example.org')).dy -
        tester.getCenter(tile('Space pack')).dy -
        20;
    await tester.timedDrag(
      handle,
      Offset(0, distance),
      const Duration(milliseconds: 500),
    );
    await settle(tester);

    expect(names(), ['Space pack', '!gone:example.org', 'Cats', 'Party']);
    expect(emotePackOrder(client), [
      (roomId: '!s:example.org', stateKey: ''),
      (roomId: '!gone:example.org', stateKey: ''),
      (roomId: '!b:example.org', stateKey: 'cats'),
      (roomId: '!a:example.org', stateKey: ''),
    ]);
    expect(tester.takeException(), isNull);
  });
}
