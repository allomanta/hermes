// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/events/message.dart';
import 'package:hermes/pages/chat/events/message_timestamp.dart';
import 'package:hermes/utils/reply_swipe.dart';
import 'package:hermes/utils/sticker_history.dart';
import 'package:hermes/widgets/interface_scale.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Matrix extends Fake with Diagnosticable implements MatrixState {
  _Matrix(this.client);
  @override
  final Client client;
}

typedef _Allowed = ({bool pin, bool edit, bool redact});

class _Client extends Client {
  _Client(DatabaseApi database) : super('menu test', database: database);

  @override
  UserId? get userID => UserId('@me:example.org');

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async {
    accountData[type] = BasicEvent(type: type, content: content);
  }
}

Future<Client> _client() async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  return _Client(
    await MatrixSdkDatabase.init(
      'menu test',
      database: await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
      ),
    ),
  );
}

Widget _message(
  WidgetTester tester,
  Client client, {
  required _Allowed Function() allowedActions,
  void Function()? onEdit,
  void Function()? onReply,
  void Function(Event)? onInfoTab,
  bool Function()? hasTextSelection,
  String type = EventTypes.Message,
  Map<String, Object?> content = const {
    'msgtype': MessageTypes.Text,
    'body': 'Hello',
  },
}) {
  final room = Room(id: RoomId('!room:example.org'), client: client);
  final event = Event(
    content: content,
    type: type,
    eventId: EventId(r'$hello'),
    senderId: UserId('@alice:example.org'),
    originServerTs: DateTime(2026, 12, 4),
    room: room,
  );
  final timeline = Timeline(
    room: room,
    chunk: TimelineChunk(events: [event]),
  );
  addTearDown(timeline.cancelSubscriptions);
  return Message(
    event,
    bigEmojis: const {},
    onSelect: (_) {},
    onInfoTab: onInfoTab ?? (_) {},
    scrollToEventId: (_) {},
    onReply: onReply ?? () {},
    onForward: () {},
    onCopy: () {},
    onPin: () {},
    onRedact: () {},
    onEdit: onEdit ?? () {},
    allowedActions: allowedActions,
    onMention: () {},
    singleSelected: false,
    timeline: timeline,
    enterThread: null,
    hasTextSelection: hasTextSelection,
  );
}

Widget _app(Client client, Widget home) => Provider<MatrixState>.value(
  value: _Matrix(client),
  child: MaterialApp(
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: home,
  ),
);

void main() {
  testWidgets('sticker menus offer favorites and packs, not copy or edit', (
    tester,
  ) async {
    final client = await _client();
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      _app(
        client,
        Scaffold(
          body: _message(
            tester,
            client,
            type: EventTypes.Sticker,
            content: {
              'body': '😹',
              'url': 'mxc://example.org/cat',
              'info': {'w': 256, 'h': 256},
            },
            allowedActions: () => (pin: false, edit: true, redact: false),
          ),
        ),
      ),
    );
    await settle();
    Future<void> openMenu() async {
      await tester.tapAt(
        tester.getCenter(find.byType(Message)),
        buttons: kSecondaryButton,
      );
      await settle();
    }

    await openMenu();
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Add to pack'), findsOneWidget);
    await tester.tap(find.text('Add to favorites'));
    await settle();
    final favorite = favoriteStickers(client).single;
    expect(favorite.url.toString(), 'mxc://example.org/cat');
    expect(favorite.body, '😹');

    await openMenu();
    expect(find.text('Remove from favorites'), findsOneWidget);
    await tester.tap(find.text('Add to pack'));
    await settle();
    await tester.tap(find.text('My emojis and stickers'));
    await settle();
    expect(client.accountData['im.ponies.user_emotes']?.content['images'], {
      'joy_cat': {
        'url': 'mxc://example.org/cat',
        'body': '😹',
        'info': {'w': 256, 'h': 256},
      },
    });
    expect(
      find.text('1 image copied to My emojis and stickers'),
      findsOneWidget,
    );
  });

  testWidgets(
    'right clicking a message opens its menu unless text is selected',
    (tester) async {
      final client = await _client();
      var textSelected = false;
      await tester.pumpWidget(
        _app(
          client,
          Scaffold(
            body: SelectionArea(
              child: _message(
                tester,
                client,
                hasTextSelection: () => textSelected,
                allowedActions: () => (pin: false, edit: true, redact: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selectionMenu = find.textContaining(
        RegExp('select all', caseSensitive: false),
      );

      Future<void> rightClick() async {
        final click = await tester.startGesture(
          tester.getCenter(find.text('Hello')),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 200));
        await click.up();
        await tester.pumpAndSettle();
      }

      await rightClick();
      expect(find.text('Edit'), findsOneWidget);
      expect(selectionMenu, findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNothing);

      textSelected = true;
      await rightClick();
      expect(find.text('Edit'), findsNothing);
      expect(selectionMenu, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('message actions are checked when the menu opens', (
    tester,
  ) async {
    final client = await _client();
    var checks = 0;
    var allowed = (pin: false, edit: true, redact: false);
    var edits = 0;

    await tester.pumpWidget(
      _app(
        client,
        Scaffold(
          body: _message(
            tester,
            client,
            onEdit: () => edits++,
            allowedActions: () {
              checks++;
              return allowed;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(checks, 0);

    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(checks, 1);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Pin'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(edits, 1);

    allowed = (pin: true, edit: false, redact: true);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(checks, 2);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('message info is always offered and download only for files', (
    tester,
  ) async {
    final client = await _client();
    final infos = <String>[];
    Future<void> mount(Map<String, Object?> content) async {
      await tester.pumpWidget(
        _app(
          client,
          Scaffold(
            body: _message(
              tester,
              client,
              content: content,
              onInfoTab: (event) => infos.add(event.eventId),
              allowedActions: () => (pin: false, edit: false, redact: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount({'msgtype': MessageTypes.Text, 'body': 'Hello'});
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(find.text('Download file'), findsNothing);
    await tester.tap(find.text('Message info'));
    await tester.pumpAndSettle();
    expect(infos, [r'$hello']);

    await mount({
      'msgtype': MessageTypes.File,
      'body': 'notes.txt',
      'url': 'mxc://example.org/notes',
    });
    final bubble = find
        .ancestor(
          of: find.text('notes.txt'),
          matching: find.byWidgetPredicate(
            (widget) => widget is GestureDetector && widget.onTapUp != null,
          ),
        )
        .first;
    await tester.tapAt(tester.getRect(bubble).centerLeft - const Offset(4, 0));
    await tester.pumpAndSettle();
    expect(find.text('Download file'), findsOneWidget);
    expect(find.text('Message info'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  double keyboardTop(WidgetTester tester) =>
      (tester.view.physicalSize.height - tester.view.viewInsets.bottom) /
      tester.view.devicePixelRatio;

  double menuBottom(WidgetTester tester) => tester
      .getRect(
        find.ancestor(
          of: find.widgetWithText(ListTile, 'Reply'),
          matching: find.byType(ListView),
        ),
      )
      .bottom;

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(find.text('Reply'), findsOneWidget);
  }

  testWidgets('back closes the menu and leaving the chat removes it', (
    tester,
  ) async {
    final client = await _client();
    await tester.pumpWidget(_app(client, const Scaffold(body: Text('Chats'))));
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.text('Chats')));
    final chat = MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: _message(
          tester,
          client,
          allowedActions: () => (pin: false, edit: true, redact: true),
        ),
      ),
    );
    unawaited(navigator.push(chat));
    await tester.pumpAndSettle();

    await openMenu(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Hello'), findsOneWidget);

    await openMenu(tester);
    navigator.removeRoute(chat);
    await tester.pumpAndSettle();
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [0.8, 1.2]) {
    testWidgets('the menu stays above the keyboard at ${scale}x scale', (
      tester,
    ) async {
      final client = await _client();
      await AppSettings.interfaceScale.setItem(scale);
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        InterfaceScale(
          child: _app(
            client,
            Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: _message(
                  tester,
                  client,
                  allowedActions: () => (pin: true, edit: true, redact: true),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(menuBottom(tester), lessThanOrEqualTo(keyboardTop(tester)));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the menu follows the keyboard while it is open', (tester) async {
    final client = await _client();
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      _app(
        client,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: _message(
              tester,
              client,
              allowedActions: () => (pin: false, edit: true, redact: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openMenu(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();
    expect(menuBottom(tester), lessThanOrEqualTo(keyboardTop(tester)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping to reply moves the bubble but not the timestamp', (
    tester,
  ) async {
    final client = await _client();
    var replies = 0;
    await tester.pumpWidget(
      _app(
        client,
        Scaffold(
          body: _message(
            tester,
            client,
            onReply: () => replies++,
            allowedActions: () => (pin: false, edit: false, redact: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bubble = find.text('Hello');
    final timestamp = find.byType(MessageTimestamp);
    final bubbleStart = tester.getTopLeft(bubble);
    final timestampStart = tester.getTopLeft(timestamp);

    final gesture = await tester.startGesture(tester.getCenter(bubble));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump();
    }
    expect(tester.getTopLeft(bubble).dx, lessThan(bubbleStart.dx - 20));
    expect(tester.getTopLeft(timestamp), timestampStart);
    await gesture.moveBy(const Offset(-60, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(replies, 1);
    expect(tester.getTopLeft(bubble), bubbleStart);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe can start anywhere on the message row', (tester) async {
    final client = await _client();
    var replies = 0;
    await tester.pumpWidget(
      _app(
        client,
        Scaffold(
          body: _message(
            tester,
            client,
            onReply: () => replies++,
            allowedActions: () => (pin: false, edit: false, redact: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bubble = find.text('Hello');
    final timestamp = find.byType(MessageTimestamp);
    final bubbleStart = tester.getTopLeft(bubble);
    final timestampStart = tester.getTopLeft(timestamp);
    final emptySpace = Offset(
      tester.getTopRight(find.byType(ReplySwipe)).dx - 20,
      tester.getCenter(bubble).dy,
    );

    for (final start in [tester.getCenter(timestamp), emptySpace]) {
      final gesture = await tester.startGesture(start);
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-10, 0));
        await tester.pump();
      }
      expect(tester.getTopLeft(bubble).dx, lessThan(bubbleStart.dx - 20));
      expect(tester.getTopLeft(timestamp), timestampStart);
      final replyIcon = find.byIcon(Icons.reply_outlined);
      expect(
        find.ancestor(of: replyIcon, matching: find.byType(ReplySwipeOffset)),
        findsOneWidget,
      );
      expect(
        tester.getCenter(replyIcon).dy,
        moreOrLessEquals(tester.getCenter(bubble).dy, epsilon: 3),
      );
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bubble), bubbleStart);
    }
    expect(replies, 2);
    expect(tester.takeException(), isNull);
  });
}
