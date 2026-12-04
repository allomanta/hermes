// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/events/message.dart';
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

Future<Client> _client() async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  return Client(
    'menu test',
    database: await MatrixSdkDatabase.init(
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
}) {
  final room = Room(id: '!room:example.org', client: client);
  final event = Event(
    content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
    type: EventTypes.Message,
    eventId: r'$hello',
    senderId: '@alice:example.org',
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
    onInfoTab: (_) {},
    scrollToEventId: (_) {},
    onReply: () {},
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

  testWidgets(
    'the Android keyboard menu stays above the keyboard and closes with the chat',
    (tester) async {
      final client = await _client();
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      await tester.pumpWidget(
        _app(client, const Scaffold(body: Text('Chats'))),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Chats'))).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: _message(
              tester,
              client,
              allowedActions: () => (pin: false, edit: true, redact: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hello'));
      await tester.pumpAndSettle();
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final keyboardHeight =
          tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
      expect(find.text('Delete'), findsOneWidget);
      expect(
        tester.getRect(find.widgetWithText(ListTile, 'Delete')).bottom,
        lessThanOrEqualTo(screenHeight - keyboardHeight),
      );

      Navigator.of(tester.element(find.text('Hello'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Chats'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
      expect(tester.takeException(), isNull);
    },
  );
}
