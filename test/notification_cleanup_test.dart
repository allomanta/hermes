// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:matrix/matrix.dart';

class _Room extends Fake implements Room {
  _Room(this.id, {this.isUnreadOrInvited = true});

  @override
  final RoomId id;

  @override
  bool isUnreadOrInvited;

  @override
  Event? lastEvent;

  @override
  late Client client;
}

class _Event extends Fake implements Event {
  _Event(this.eventId, [this._room]);

  @override
  final EventId eventId;

  final Room? _room;

  @override
  Room get room => _room!;
}

class _Database extends Fake implements DatabaseApi {
  final seen = <String>{r'$event', r'$new'};

  @override
  Future<Event?> getEventById(String eventId, Room room) async =>
      seen.contains(eventId) ? _Event(EventId(eventId)) : null;
}

class _Client extends Fake implements Client {
  @override
  bool isLogged() => true;

  _Client(this._rooms) {
    for (final room in _rooms) {
      (room as _Room).client = this;
    }
  }

  @override
  String get clientName => 'account';

  @override
  final _Database database = _Database();

  final List<Room> _rooms;
  var roomScans = 0;

  @override
  List<Room> get rooms {
    roomScans++;
    return _rooms;
  }

  @override
  Room? getRoomById(String roomId) =>
      _rooms.where((room) => room.id == roomId).firstOrNull;
}

class _Notifications extends Fake implements FlutterLocalNotificationsPlugin {
  final active = <ActiveNotification>[];
  final cancelled = <int>[];
  final shown = <int>[];
  var enumerationCalls = 0;
  void Function()? onEnumerate;

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async {
    enumerationCalls++;
    onEnumerate?.call();
    return [...active];
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelled.add(id);
    active.removeWhere((notification) => notification.id == id);
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown.add(id);
    summaryLines.add(
      (notificationDetails?.android?.styleInformation as InboxStyleInformation?)
              ?.lines ??
          const [],
    );
  }

  final summaryLines = <List<String>>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    trackedRoomNotifications.clear();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    trackedRoomNotifications.clear();
  });

  test('macOS identifies delivered notifications by their payload', () async {
    final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
    final client = _Client([room]);
    final notifications = _Notifications()
      ..active.addAll([
        ActiveNotification(
          id: 1,
          payload: HermesPushPayload(
            client.clientName,
            room.id,
            r'$event',
          ).toString(),
        ),
        ActiveNotification(
          id: 2,
          payload: HermesPushPayload(
            'otherAccount',
            room.id,
            r'$event',
          ).toString(),
        ),
      ]);

    await clearReadNotifications(
      client: client,
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, [1]);
  });

  test(
    'a new unread update during enumeration keeps the notification',
    () async {
      final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
      final client = _Client([room]);
      final notifications = _Notifications()
        ..onEnumerate = () {
          room.isUnreadOrInvited = true;
        }
        ..active.add(
          ActiveNotification(
            id: 1,
            payload: HermesPushPayload(
              client.clientName,
              room.id,
              r'$new',
            ).toString(),
          ),
        );

      await clearReadNotifications(
        client: client,
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(notifications.cancelled, isEmpty);
    },
  );

  test('Linux clears tracked notifications without enumerating', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
    final client = _Client([room]);
    final notifications = _Notifications()
      ..active.add(const ActiveNotification(id: 1));
    trackedRoomNotifications[1] = (
      clientName: client.clientName,
      roomId: room.id,
    );

    await clearReadNotifications(
      client: client,
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, [1]);
    expect(trackedRoomNotifications, isEmpty);
    expect(notifications.enumerationCalls, 0);
  });

  test('Windows does not look for notifications to clear', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
    final client = _Client([room]);
    final notifications = _Notifications()
      ..active.add(const ActiveNotification(id: 1));

    await clearReadNotifications(
      client: client,
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, isEmpty);
    expect(notifications.enumerationCalls, 0);
    expect(client.roomScans, 0);
  });

  test(
    'iOS receives only the current account and eligible rooms for APNs cleanup',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('im.hermes/notifications');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => calls.add(call));
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      final readRoom = _Room(
        RoomId('!read:example.org'),
        isUnreadOrInvited: false,
      );
      final unreadRoom = _Room(RoomId('!unread:example.org'));
      final client = _Client([readRoom, unreadRoom]);
      final notifications = _Notifications();

      await clearReadNotifications(
        client: client,
        flutterLocalNotificationsPlugin: notifications,
      );
      await clearReadNotifications(
        client: client,
        openedRoomId: unreadRoom.id,
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(
        calls.map((call) => call.method),
        everyElement('clearRoomNotifications'),
      );
      expect(calls.map((call) => call.arguments), [
        {
          'clientName': client.clientName,
          'roomIds': [readRoom.id],
        },
        {
          'clientName': client.clientName,
          'roomIds': [unreadRoom.id],
        },
      ]);
      expect(notifications.enumerationCalls, 0);
    },
  );

  test('opening a room clears both push IDs for that account only', () async {
    final room = _Room(RoomId('!opened:example.org'));
    final otherRoom = _Room(
      RoomId('!other:example.org'),
      isUnreadOrInvited: false,
    );
    final client = _Client([room, otherRoom]);
    final notifications = _Notifications()
      ..active.addAll([
        ActiveNotification(
          id: '${client.clientName}_${room.id}'.hashCode,
          groupKey: client.clientName,
        ),
        ActiveNotification(id: room.id.hashCode, groupKey: client.clientName),
        ActiveNotification(
          id: '${client.clientName}_${otherRoom.id}'.hashCode,
          groupKey: client.clientName,
        ),
        ActiveNotification(
          id: 'anotherAccount_${room.id}'.hashCode,
          groupKey: 'anotherAccount',
        ),
      ]);

    await clearReadNotifications(
      client: client,
      openedRoomId: room.id,
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, [
      '${client.clientName}_${room.id}'.hashCode,
      room.id.hashCode,
    ]);
    expect(notifications.active, hasLength(2));
  });

  test(
    'general cleanup follows read updates and preserves unread rooms',
    () async {
      final room = _Room(RoomId('!room:example.org'));
      final client = _Client([room]);
      final id = '${client.clientName}_${room.id}'.hashCode;
      final notifications = _Notifications()
        ..active.add(ActiveNotification(id: id, groupKey: client.clientName));

      await clearReadNotifications(
        client: client,
        flutterLocalNotificationsPlugin: notifications,
      );
      expect(notifications.cancelled, isEmpty);

      room.isUnreadOrInvited = false;
      await clearReadNotifications(
        client: client,
        flutterLocalNotificationsPlugin: notifications,
      );
      expect(notifications.cancelled, [id]);
    },
  );

  test('only the given rooms are checked', () async {
    final read = _Room(RoomId('!read:example.org'), isUnreadOrInvited: false);
    final other = _Room(RoomId('!other:example.org'), isUnreadOrInvited: false);
    final unread = _Room(RoomId('!unread:example.org'));
    final client = _Client([read, other, unread]);
    final notifications = _Notifications()
      ..active.addAll([
        for (final (i, room) in [read, other, unread].indexed)
          ActiveNotification(
            id: i,
            payload: HermesPushPayload(
              client.clientName,
              room.id,
              null,
            ).toString(),
          ),
      ]);

    await clearReadNotifications(
      client: client,
      roomIds: [unread.id, '!unknown:example.org'],
      flutterLocalNotificationsPlugin: notifications,
    );
    expect(notifications.enumerationCalls, 0);

    await clearReadNotifications(
      client: client,
      roomIds: [read.id, unread.id],
      flutterLocalNotificationsPlugin: notifications,
    );
    expect(notifications.cancelled, [0]);
    expect(client.roomScans, 0);
  });

  test('the Android summary is skipped without searching the rooms', () async {
    final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
    final client = _Client([room]);
    final notifications = _Notifications()
      ..active.add(
        ActiveNotification(
          id: client.clientName.hashCode,
          groupKey: client.clientName,
        ),
      );

    await clearReadNotifications(
      client: client,
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, isEmpty);
    expect(client.roomScans, 1);
  });

  test('summary is kept while a chat notification remains', () async {
    const clientName = 'account';
    final notifications = _Notifications()
      ..active.addAll([
        ActiveNotification(id: clientName.hashCode, groupKey: clientName),
        const ActiveNotification(id: 1, groupKey: clientName),
      ]);

    await updateSummaryNotification(
      clientName: clientName,
      l10n: await L10n.delegate.load(const Locale('en')),
      flutterLocalNotificationsPlugin: notifications,
    );

    expect(notifications.cancelled, isEmpty);
    expect(notifications.shown, [clientName.hashCode]);
  });

  group('on Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    ActiveNotification chat(Room room, String eventId, {String? body}) =>
        ActiveNotification(
          id: 'account_${room.id}'.hashCode,
          groupKey: 'account',
          body: body,
          payload: HermesPushPayload('account', room.id, eventId).toString(),
        );

    test(
      'a notification for a message that has not synced yet is kept',
      () async {
        final synced = _Room(
          RoomId('!synced:example.org'),
          isUnreadOrInvited: false,
        );
        final behind = _Room(
          RoomId('!behind:example.org'),
          isUnreadOrInvited: false,
        );
        final latest = _Room(
          RoomId('!latest:example.org'),
          isUnreadOrInvited: false,
        )..lastEvent = _Event(EventId(r'$latest'));
        final client = _Client([synced, behind, latest]);
        final notifications = _Notifications()
          ..active.addAll([
            chat(synced, r'$event'),
            chat(behind, r'$not-synced-yet'),
            chat(latest, r'$latest'),
          ]);

        await clearReadNotifications(
          client: client,
          l10n: await L10n.delegate.load(const Locale('en')),
          flutterLocalNotificationsPlugin: notifications,
        );

        expect(notifications.cancelled, [
          'account_${synced.id}'.hashCode,
          'account_${latest.id}'.hashCode,
        ]);

        client.database.seen.add(r'$not-synced-yet');
        await clearReadNotifications(
          client: client,
          l10n: await L10n.delegate.load(const Locale('en')),
          flutterLocalNotificationsPlugin: notifications,
        );
        expect(
          notifications.cancelled,
          contains('account_${behind.id}'.hashCode),
        );
      },
    );

    test('opening a chat clears it even before its message syncs', () async {
      final room = _Room(RoomId('!room:example.org'));
      final client = _Client([room]);
      final notifications = _Notifications()
        ..active.add(chat(room, r'$not-synced-yet'));

      await clearReadNotifications(
        client: client,
        openedRoomId: room.id,
        l10n: await L10n.delegate.load(const Locale('en')),
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(notifications.cancelled.first, 'account_${room.id}'.hashCode);
    });

    test(
      'the summary is rebuilt from what is left, not a fresh list',
      () async {
        final read = _Room(
          RoomId('!read:example.org'),
          isUnreadOrInvited: false,
        );
        final unread = _Room(RoomId('!unread:example.org'));
        final client = _Client([read, unread]);
        final summaryId = client.clientName.hashCode;
        final notifications = _Notifications()
          ..active.addAll([
            ActiveNotification(id: summaryId, groupKey: client.clientName),
            chat(read, r'$event', body: 'read message'),
            chat(unread, r'$event', body: 'unread message'),
          ]);
        final stale = [...notifications.active];
        notifications.onEnumerate = () {
          if (notifications.enumerationCalls > 1) {
            notifications.active
              ..clear()
              ..addAll(stale);
          }
        };

        await clearReadNotifications(
          client: client,
          l10n: await L10n.delegate.load(const Locale('en')),
          flutterLocalNotificationsPlugin: notifications,
        );

        expect(notifications.cancelled, ['account_${read.id}'.hashCode]);
        expect(notifications.shown, [summaryId]);
        expect(notifications.summaryLines.single, ['unread message']);
      },
    );

    test('the summary is removed with the last chat notification', () async {
      final room = _Room(RoomId('!room:example.org'), isUnreadOrInvited: false);
      final client = _Client([room]);
      final summaryId = client.clientName.hashCode;
      final notifications = _Notifications()
        ..active.addAll([
          ActiveNotification(id: summaryId, groupKey: client.clientName),
          chat(room, r'$event'),
        ]);
      final stale = [...notifications.active];
      notifications.onEnumerate = () {
        if (notifications.enumerationCalls > 1) {
          notifications.active
            ..clear()
            ..addAll(stale);
        }
      };

      await clearReadNotifications(
        client: client,
        l10n: await L10n.delegate.load(const Locale('en')),
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(notifications.cancelled, [
        'account_${room.id}'.hashCode,
        summaryId,
      ]);
      expect(notifications.shown, isEmpty);
    });

    test('a summary left on its own is removed on the next pass', () async {
      final client = _Client([
        _Room(RoomId('!read:example.org'), isUnreadOrInvited: false),
      ]);
      final summaryId = client.clientName.hashCode;
      final notifications = _Notifications()
        ..active.add(
          ActiveNotification(id: summaryId, groupKey: client.clientName),
        );

      await clearReadNotifications(
        client: client,
        l10n: await L10n.delegate.load(const Locale('en')),
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(notifications.cancelled, [summaryId]);
    });

    test('a chat notification posted meanwhile stays in the summary', () async {
      final read = _Room(RoomId('!read:example.org'), isUnreadOrInvited: false);
      final fresh = _Room(RoomId('!fresh:example.org'));
      final client = _Client([read, fresh]);
      final summaryId = client.clientName.hashCode;
      final notifications = _Notifications()
        ..active.addAll([
          ActiveNotification(id: summaryId, groupKey: client.clientName),
          chat(read, r'$event', body: 'read message'),
        ]);
      notifications.onEnumerate = () {
        if (notifications.enumerationCalls == 2) {
          notifications.active.add(
            chat(fresh, r'$brand-new', body: 'new message'),
          );
        }
      };

      await clearReadNotifications(
        client: client,
        l10n: await L10n.delegate.load(const Locale('en')),
        flutterLocalNotificationsPlugin: notifications,
      );

      expect(notifications.cancelled, ['account_${read.id}'.hashCode]);
      expect(notifications.summaryLines.single, ['new message']);
    });
  });

  test('a push only counts as read once its message is known', () async {
    final read = _Room(RoomId('!read:example.org'), isUnreadOrInvited: false)
      ..lastEvent = _Event(EventId(r'$my-later-reply'));
    final unread = _Room(RoomId('!unread:example.org'));
    _Client([read, unread]);

    expect(await isPushAlreadyRead(_Event(EventId(r'$event'), read)), isTrue);
    expect(
      await isPushAlreadyRead(_Event(EventId(r'$my-later-reply'), read)),
      isTrue,
    );
    expect(
      await isPushAlreadyRead(_Event(EventId(r'$not-synced-yet'), read)),
      isFalse,
    );
    expect(
      await isPushAlreadyRead(_Event(EventId(r'$event'), unread)),
      isFalse,
    );
  });
}
