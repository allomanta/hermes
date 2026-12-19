// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/chat.dart';
import 'package:hermes/pages/chat/chat_emoji_picker.dart';
import 'package:hermes/pages/chat/sticker_picker_dialog.dart';
import 'package:hermes/utils/sticker_history.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ChatController extends ChatController {
  _ChatController(this.room);
  @override
  final Room room;
}

class _Database extends Fake implements DatabaseApi {
  final reads = <Uri, int>{};
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII=',
  );

  @override
  Future<Uint8List?> getFile(Uri uri) async {
    reads.update(uri, (count) => count + 1, ifAbsent: () => 1);
    return bytes;
  }
}

var _clients = 0;

class _Client extends Fake implements Client {
  @override
  bool isLogged() => true;

  @override
  final clientName = 'client ${_clients++}';

  @override
  final homeserver = Uri.parse('https://example.org');

  @override
  UserId? get userID => UserId('@me:example.org');

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async {}

  @override
  final _Database database = _Database();
  @override
  final Map<String, BasicEvent> accountData = {};
}

class _Room extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {
    'im.ponies.room_emotes': {
      for (var pack = 0; pack < 3; pack++)
        'pack-$pack': StrippedStateEvent(
          type: 'im.ponies.room_emotes',
          stateKey: 'pack-$pack',
          senderId: UserId('@me:example.org'),
          content: {
            'pack': {
              'display_name': 'Pack $pack',
              'avatar_url': 'https://example.org/avatar-$pack.png',
            },
            'images': {
              for (var image = 0; image < (pack == 2 ? 1 : 300); image++)
                'sticker-$pack-$image': {
                  'url': 'mxc://example.org/sticker-$pack-$image',
                },
            },
          },
        ),
    },
  };
}

class _EmojiRoom extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {
    'im.ponies.room_emotes': {
      '': StrippedStateEvent(
        type: 'im.ponies.room_emotes',
        stateKey: '',
        senderId: UserId('@me:example.org'),
        content: {
          'pack': {
            'display_name': 'Mixed',
            'avatar_url': 'https://example.org/avatar.png',
          },
          'images': {
            for (final (name, body) in [
              ('rofl', '🤣'),
              ('sad', '😢'),
              ('joy', '😂'),
              ('described', 'Laughing 😂'),
            ])
              name: {'url': 'mxc://example.org/$name', 'body': body},
          },
        },
      ),
    },
  };
}

class _OrderRoom extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {
    'im.ponies.room_emotes': {
      '': StrippedStateEvent(
        type: 'im.ponies.room_emotes',
        stateKey: '',
        senderId: UserId('@me:example.org'),
        content: {
          'pack': {
            'display_name': 'Order',
            'avatar_url': 'https://example.org/avatar.png',
          },
          'images': {
            for (final (name, body) in [
              ('related', '🤣😿'),
              ('joy', '😂'),
              ('reordered', '😂😹'),
              ('ordered', '😹😂'),
              ('pizza', '🍕'),
            ])
              name: {'url': 'mxc://example.org/$name', 'body': body},
          },
        },
      ),
    },
  };
}

class _TwoPackRoom extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {
    'im.ponies.room_emotes': {
      for (final (key, name, body) in [
        ('a', 'joyful', '😂'),
        ('b', 'furious', '😂😠'),
      ])
        key: StrippedStateEvent(
          type: 'im.ponies.room_emotes',
          stateKey: key,
          senderId: UserId('@me:example.org'),
          content: {
            'pack': {
              'display_name': 'Pack $key',
              'avatar_url': 'https://example.org/avatar.png',
            },
            'images': {
              name: {'url': 'mxc://example.org/$name', 'body': body},
            },
          },
        ),
    },
  };
}

class _NoAvatarRoom extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  Uri? get avatar => null;
  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {
    'im.ponies.room_emotes': {
      'plain': StrippedStateEvent(
        type: 'im.ponies.room_emotes',
        stateKey: 'plain',
        senderId: UserId('@me:example.org'),
        content: {
          'pack': {'display_name': 'Plain'},
          'images': {
            for (final name in ['first', 'second'])
              name: {'url': 'mxc://example.org/$name'},
          },
        },
      ),
    },
  };
}

Future<void> _mountPicker(
  WidgetTester tester,
  Room room, {
  double width = 400,
  double height = 400,
  void Function(ImagePackImageContent)? onSelected,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: height,
          child: StickerPickerDialog(
            room: room,
            onSelected: onSelected ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'opening animation keeps the first pack below the pinned header',
    (tester) async {
      final open = ValueNotifier(false);
      addTearDown(open.dispose);
      final room = _Room();
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatController(room)..emojiPickerIndex = 1;
      addTearDown(controller.scrollController.dispose);
      addTearDown(controller.sendController.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(appBarTheme: const AppBarTheme(toolbarHeight: 72)),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Align(
            alignment: Alignment.bottomCenter,
            child: ValueListenableBuilder(
              valueListenable: open,
              builder: (context, isOpen, _) {
                controller.showEmojiPicker = isOpen;
                return SizedBox(width: 400, child: ChatEmojiPicker(controller));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      open.value = true;
      await tester.pump();
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      final scroll = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(scroll.controller!.offset, 0);
      expect(
        tester.getTopLeft(find.widgetWithText(ListTile, 'Pack 0')).dy,
        closeTo(tester.getBottomLeft(find.byType(AppBar)).dy, 0.1),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('desktop focuses sticker search when the picker opens', (
    tester,
  ) async {
    await _mountPicker(tester, _Room());
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode?.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large packs load visible stickers and reuse them on return', (
    tester,
  ) async {
    final room = _Room();
    await _mountPicker(tester, room);
    final stickers = find.byWidgetPredicate(
      (widget) => widget is MxcImage && !widget.isThumbnail,
    );
    expect(stickers.evaluate().length, lessThan(40));
    expect(
      room.client.database.reads.containsKey(
        Uri.parse('mxc://example.org/sticker-0-100'),
      ),
      isFalse,
    );

    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    scroll.controller!.jumpTo(1500);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mxc://example.org/sticker-0-0')),
      findsNothing,
    );
    expect(stickers.evaluate().length, lessThan(70));
    scroll.controller!.jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      room.client.database.reads[Uri.parse('mxc://example.org/sticker-0-0')],
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening the picker reuses loaded stickers', (tester) async {
    final room = _Room();
    await _mountPicker(tester, room);
    final sticker = Uri.parse('mxc://example.org/sticker-0-0');
    expect(room.client.database.reads[sticker], 1);

    await tester.pumpWidget(const SizedBox());
    await _mountPicker(tester, room);
    expect(room.client.database.reads[sticker], 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pack jumps align headers, including after resizing and search', (
    tester,
  ) async {
    final room = _Room();
    await _mountPicker(tester, room);
    final headerTop = tester
        .getTopLeft(find.widgetWithText(ListTile, 'Pack 0'))
        .dy;
    for (final pack in [1, 2, 0]) {
      await tester.tap(find.byTooltip('Pack $pack'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.widgetWithText(ListTile, 'Pack $pack')).dy,
        closeTo(headerTop, 0.1),
      );
    }

    await _mountPicker(tester, room, width: 260);
    await tester.enterText(find.byType(TextField), 'no matches');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pack 2'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(
      tester.getTopLeft(find.widgetWithText(ListTile, 'Pack 2')).dy,
      closeTo(headerTop, 0.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'search still filters stickers and selection preserves the body',
    (tester) async {
      ImagePackImageContent? selected;
      await _mountPicker(
        tester,
        _Room(),
        onSelected: (image) => selected = image,
      );
      await tester.enterText(find.byType(TextField), 'sticker-0-123');
      await tester.pumpAndSettle();
      final stickers = find.byWidgetPredicate(
        (widget) => widget is MxcImage && !widget.isThumbnail,
      );
      expect(
        tester.widget<MxcImage>(stickers.first).uri.toString(),
        'mxc://example.org/sticker-0-123',
      );
      await tester.tap(
        find.byKey(const ValueKey('mxc://example.org/sticker-0-123')),
      );
      expect(selected?.body, 'sticker-0-123');
      expect(selected?.url.toString(), 'mxc://example.org/sticker-0-123');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('searching an emoji shows exact then related stickers', (
    tester,
  ) async {
    await _mountPicker(tester, _EmojiRoom());
    await tester.enterText(find.byType(TextField), '😂');
    await tester.pumpAndSettle();
    final shown = [
      for (final image in tester.widgetList<MxcImage>(
        find.byWidgetPredicate(
          (widget) => widget is MxcImage && !widget.isThumbnail,
        ),
      ))
        image.uri.toString(),
    ];
    expect(shown, [
      'mxc://example.org/joy',
      'mxc://example.org/described',
      'mxc://example.org/rofl',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('packs without an avatar show their first sticker', (
    tester,
  ) async {
    await _mountPicker(tester, _NoAvatarRoom());
    final avatars = tester.widgetList<Avatar>(find.byType(Avatar));
    expect(avatars.map((avatar) => avatar.mxContent.toString()), [
      'mxc://example.org/first',
      'mxc://example.org/first',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several emojis match in any order, typed order first', (
    tester,
  ) async {
    await _mountPicker(tester, _OrderRoom());
    await tester.enterText(find.byType(TextField), '😹 😂');
    await tester.pumpAndSettle();
    final shown = [
      for (final image in tester.widgetList<MxcImage>(
        find.byWidgetPredicate(
          (widget) => widget is MxcImage && !widget.isThumbnail,
        ),
      ))
        image.uri.toString(),
    ];
    expect(shown, [
      'mxc://example.org/ordered',
      'mxc://example.org/reordered',
      'mxc://example.org/joy',
      'mxc://example.org/related',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing an emoji name finds stickers tagged with it', (
    tester,
  ) async {
    await _mountPicker(tester, _OrderRoom());
    await tester.enterText(find.byType(TextField), 'cat');
    await tester.pumpAndSettle();
    final shown = [
      for (final image in tester.widgetList<MxcImage>(
        find.byWidgetPredicate(
          (widget) => widget is MxcImage && !widget.isThumbnail,
        ),
      ))
        image.uri.toString(),
    ];
    expect(shown, [
      'mxc://example.org/related',
      'mxc://example.org/reordered',
      'mxc://example.org/ordered',
      'mxc://example.org/joy',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('favorites and recent stickers show above the packs', (
    tester,
  ) async {
    final room = _Room();
    Map<String, Object?> sticker(String name) => {
      'url': 'mxc://example.org/$name',
      'body': name,
    };
    room.client.accountData[favoriteStickersType] = BasicEvent(
      type: favoriteStickersType,
      content: {
        'stickers': [sticker('sticker-0-5')],
      },
    );
    room.client.accountData[recentStickersType] = BasicEvent(
      type: recentStickersType,
      content: {
        'stickers': [
          sticker('sticker-0-5'),
          for (var i = 0; i < 9; i++) sticker('sticker-1-$i'),
        ],
      },
    );
    Finder recent(String name) =>
        find.byKey(ValueKey('recent mxc://example.org/$name'));

    await _mountPicker(tester, room, width: 260, height: 900);
    expect(
      find.byKey(const ValueKey('favorite mxc://example.org/sticker-0-5')),
      findsOneWidget,
    );
    expect(recent('sticker-0-5'), findsNothing);
    for (var i = 0; i < 9; i++) {
      expect(recent('sticker-1-$i'), i < 6 ? findsOneWidget : findsNothing);
    }
    final favoritesTop = tester.getTopLeft(find.text('Favorites')).dy;
    final recentTop = tester.getTopLeft(find.text('Recently used')).dy;
    final packTop = tester
        .getTopLeft(find.widgetWithText(ListTile, 'Pack 0'))
        .dy;
    expect(favoritesTop, lessThan(recentTop));
    expect(recentTop, lessThan(packTop));

    await _mountPicker(tester, room, width: 1000, height: 900);
    for (var i = 0; i < 9; i++) {
      expect(recent('sticker-1-$i'), findsOneWidget);
    }

    await tester.enterText(find.byType(TextField), 'sticker');
    await tester.pumpAndSettle();
    expect(find.text('Favorites'), findsNothing);
    expect(find.text('Recently used'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sticker menu adds and removes favorites', (tester) async {
    final room = _Room();
    await _mountPicker(tester, room, height: 900);
    const sticker = ValueKey('mxc://example.org/sticker-0-0');
    await tester.longPress(find.byKey(sticker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Favorites'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('favorite mxc://example.org/sticker-0-0')),
      findsOneWidget,
    );
    expect(favoriteStickers(room.client).single.body, 'sticker-0-0');

    await tester.tap(find.byKey(sticker), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Favorites'), findsNothing);
    expect(favoriteStickers(room.client), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search ranks full matches across packs before partial ones', (
    tester,
  ) async {
    await _mountPicker(tester, _TwoPackRoom());
    await tester.enterText(find.byType(TextField), 'joy angry');
    await tester.pumpAndSettle();
    final shown = [
      for (final image in tester.widgetList<MxcImage>(
        find.byWidgetPredicate(
          (widget) => widget is MxcImage && !widget.isThumbnail,
        ),
      ))
        image.uri.toString(),
    ];
    expect(shown, ['mxc://example.org/furious', 'mxc://example.org/joyful']);
    expect(find.text('Pack a'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
