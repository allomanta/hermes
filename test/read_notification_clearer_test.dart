// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:hermes/utils/notifications/read_notification_clearer.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';

class _Room extends Fake implements Room {
  _Room(this.id, {this.isUnreadOrInvited = false});

  @override
  final RoomId id;

  @override
  bool isUnreadOrInvited;
}

class _Client extends Fake implements Client {
  _Client(this.roomList);

  final List<Room> roomList;
  var roomScans = 0;

  @override
  String get clientName => 'account';

  @override
  final onSync = CachedStreamController<SyncUpdate>();

  @override
  List<Room> get rooms {
    roomScans++;
    return roomList;
  }

  @override
  Room? getRoomById(String roomId) =>
      roomList.where((room) => room.id == roomId).firstOrNull;
}

class _Notifications extends Fake implements FlutterLocalNotificationsPlugin {
  final active = <ActiveNotification>[];
  final cancelled = <int>[];
  var enumerationCalls = 0;

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async {
    enumerationCalls++;
    return [...active];
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelled.add(id);
    active.removeWhere((notification) => notification.id == id);
  }
}

SyncUpdate _sync({
  List<String> joined = const [],
  List<String> left = const [],
}) => SyncUpdate(
  nextBatch: 'next',
  rooms: RoomsUpdate(
    join: {for (final id in joined) id: JoinedRoomUpdate()},
    leave: {for (final id in left) id: LeftRoomUpdate()},
  ),
);

void main() {
  const delay = Duration(milliseconds: 10);
  late _Client client;
  late _Notifications notifications;
  late ReadNotificationClearer clearer;
  final rooms = [
    _Room(RoomId('!read:x')),
    _Room(RoomId('!unread:x'), isUnreadOrInvited: true),
    _Room(RoomId('!left:x')),
    _Room(RoomId('!quiet:x')),
  ];

  Future<void> settle() => Future<void>.delayed(delay * 5);

  void notify() {
    notifications.active
      ..clear()
      ..addAll([
        for (final (i, room) in rooms.indexed)
          ActiveNotification(
            id: i,
            payload: HermesPushPayload(
              client.clientName,
              room.id,
              null,
            ).toString(),
          ),
      ]);
    notifications.cancelled.clear();
    notifications.enumerationCalls = 0;
    client.roomScans = 0;
  }

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    client = _Client(rooms);
    notifications = _Notifications();
    clearer = ReadNotificationClearer(
      client,
      flutterLocalNotificationsPlugin: notifications,
      delay: delay,
    );
    client.onSync.add(SyncUpdate(nextBatch: 'first'));
    await settle();
    notify();
  });
  tearDown(() {
    clearer.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test('syncs without newly read rooms do not look at notifications', () async {
    client.onSync.add(SyncUpdate(nextBatch: 'next'));
    client.onSync.add(_sync(joined: ['!unread:x']));
    await settle();
    expect(notifications.enumerationCalls, 0);
    expect(client.roomScans, 0);
  });

  test('clears read rooms from a burst of syncs in one pass', () async {
    client.onSync.add(_sync(joined: ['!read:x']));
    client.onSync.add(_sync(joined: ['!unread:x'], left: ['!left:x']));
    await settle();
    expect(notifications.enumerationCalls, 1);
    expect(notifications.cancelled, unorderedEquals([0, 2]));
    expect(client.roomScans, 0);
  });

  test('sweeps all rooms after the first sync', () async {
    clearer.dispose();
    clearer = ReadNotificationClearer(
      client,
      flutterLocalNotificationsPlugin: notifications,
      delay: delay,
    );
    await settle();
    expect(notifications.enumerationCalls, 0);

    client.onSync.add(SyncUpdate(nextBatch: 'next'));
    await settle();
    expect(notifications.cancelled, unorderedEquals([0, 2, 3]));
    expect(client.roomScans, 1);
  });

  test('clearAll sweeps all rooms', () async {
    clearer.clearAll();
    await settle();
    expect(notifications.cancelled, unorderedEquals([0, 2, 3]));
    expect(client.roomScans, 1);
  });

  test('stops after dispose', () async {
    client.onSync.add(_sync(joined: ['!read:x']));
    clearer.dispose();
    client.onSync.add(_sync(joined: ['!quiet:x']));
    await settle();
    expect(notifications.enumerationCalls, 0);
  });
}
