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

void main() {
  testWidgets('message actions are checked when the menu opens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = Client(
      'menu test',
      database: await MatrixSdkDatabase.init(
        'menu test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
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
    var checks = 0;
    var allowed = (pin: false, edit: true, redact: false);
    final edited = <String>[];

    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Message(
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
              onEdit: () => edited.add(event.eventId),
              allowedActions: () {
                checks++;
                return allowed;
              },
              onMention: () {},
              singleSelected: false,
              timeline: timeline,
              scrollController: ScrollController(),
              colors: const [],
              enterThread: null,
            ),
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
    expect(edited, [r'$hello']);

    allowed = (pin: true, edit: false, redact: true);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(checks, 2);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
