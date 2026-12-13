// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/space_view.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:matrix/src/utils/space_child.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Room extends Fake implements Room {
  _Room(this.id, this.name, this.client, {this.isSpace = false});

  @override
  final RoomId id;
  @override
  final String name;
  @override
  final _Client client;
  @override
  final bool isSpace;
  @override
  Membership get membership => Membership.join;
  @override
  Uri? get avatar => null;
  @override
  Map<String, Map<String, StrippedStateEvent>> get states => {};
  @override
  PushRuleState get pushRuleState => PushRuleState.notify;
  @override
  bool get isUnread => false;
  @override
  bool get isUnreadOrInvited => isUnread || membership == Membership.invite;
  @override
  bool get hasNewMessages => false;
  @override
  bool get markedUnread => false;
  @override
  int get notificationCount => 0;
  @override
  int get highlightCount => 0;
  @override
  bool canChangeStateEvent(String type) => false;
  @override
  Future<void> postLoad() async {}
  @override
  String getLocalizedDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) => name;
  @override
  List<SpaceChild> get spaceChildren => isSpace
      ? client.rooms
            .where((room) => room.id != id)
            .map(
              (room) => SpaceChild.fromState(
                StrippedStateEvent(
                  type: EventTypes.SpaceChild,
                  stateKey: room.id,
                  senderId: UserId('@me:example.org'),
                  content: {
                    'via': ['example.org'],
                  },
                ),
              ),
            )
            .toList()
      : [];
}

class _Client extends Fake implements Client {
  @override
  bool isLogged() => true;

  @override
  late final rooms = <Room>[
    _Room(RoomId('!pinned:example.org'), 'Pinned', this),
    _Room(RoomId('!recent1:example.org'), 'Recent One', this),
    _Room(RoomId('!recent2:example.org'), 'Recent Two', this),
    _Room(RoomId('!missing:example.org'), 'Missing Recent', this),
    _Room(RoomId('!older1:example.org'), 'Older One', this),
    _Room(RoomId('!older2:example.org'), 'Older Two', this),
    _Room(RoomId('!space:example.org'), 'Example Space', this, isSpace: true),
  ];

  @override
  final onSync = CachedStreamController<SyncUpdate>();

  @override
  Room? getRoomById(String roomId) {
    for (final room in rooms) {
      if (room.id == roomId) return room;
    }
    return null;
  }

  @override
  Future<GetSpaceHierarchyResponse> getSpaceHierarchy(
    String roomId, {
    bool? suggestedOnly,
    int? limit,
    int? maxDepth,
    String? from,
  }) async => GetSpaceHierarchyResponse(
    rooms: [
      for (final room in rooms.where(
        (room) => room.id != roomId && room.id != '!missing:example.org',
      ))
        SpaceRoomsChunk$2(
          guestCanJoin: false,
          numJoinedMembers: 1,
          roomId: room.id,
          worldReadable: false,
          childrenState: [],
          name: (room as _Room).name,
        ),
    ],
  );
}

class _Matrix extends Fake with Diagnosticable implements MatrixState {
  _Matrix(this.client, this.store);

  @override
  final _Client client;
  @override
  final SharedPreferences store;
}

void main() {
  testWidgets(
    'space shows locally joined rooms omitted by hierarchy in chat order',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final client = _Client();
      addTearDown(client.onSync.close);

      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: _Matrix(client, store),
          child: MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: SpaceView(
              spaceId: '!space:example.org',
              activeChat: null,
              onBack: () {},
              setActiveSpace: (_) {},
              onUnreadChanged: () {},
              onChatTab: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final names = [
        'Pinned',
        'Recent One',
        'Recent Two',
        'Missing Recent',
        'Older One',
        'Older Two',
      ];
      final positions = names
          .map((name) => tester.getTopLeft(find.text(name)).dy)
          .toList();
      expect(positions, orderedEquals([...positions]..sort()));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('right clicking a room in a space opens its menu there', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    final client = _Client();
    addTearDown(client.onSync.close);
    final opened = <String>[];

    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client, store),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: SpaceView(
            spaceId: '!space:example.org',
            activeChat: null,
            onBack: () {},
            setActiveSpace: (_) {},
            onUnreadChanged: () {},
            onChatTab: (room) => opened.add(room.id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final at = tester.getCenter(find.text('Recent One'));
    final click = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await click.up();
    await tester.pumpAndSettle();
    expect(find.text('Leave'), findsOneWidget);
    expect(opened, isEmpty);
    final menu = tester.getRect(
      find
          .ancestor(of: find.text('Leave'), matching: find.byType(Material))
          .first,
    );
    expect(
      [menu.left, menu.right].map((x) => (x - at.dx).abs()).reduce(min),
      lessThan(1),
    );

    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recent One'));
    await tester.pumpAndSettle();
    expect(opened, ['!recent1:example.org']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the menu opens a room or subspace in its settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    final client = _Client();
    client.rooms.add(
      _Room(RoomId('!sub:example.org'), 'Sub Space', client, isSpace: true),
    );
    addTearDown(client.onSync.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => SpaceView(
            spaceId: '!space:example.org',
            activeChat: null,
            onBack: () {},
            setActiveSpace: (_) {},
            onUnreadChanged: () {},
            onChatTab: (_) {},
          ),
        ),
        GoRoute(
          path: '/rooms/:roomid/details',
          builder: (_, state) =>
              Text('details ${state.pathParameters['roomid']}'),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client, store),
        child: MaterialApp.router(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> rightClick(String name) async {
      final click = await tester.startGesture(
        tester.getCenter(find.text(name)),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await click.up();
      await tester.pumpAndSettle();
    }

    await rightClick('Sub Space');
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Chat details'), findsNothing);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();

    await rightClick('Recent One');
    expect(find.text('Settings'), findsNothing);
    await tester.tap(find.text('Chat details'));
    await tester.pumpAndSettle();
    expect(find.text('details !recent1:example.org'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
