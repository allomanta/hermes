// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:matrix/matrix.dart';

class ReadNotificationClearer {
  ReadNotificationClearer(
    this.client, {
    FlutterLocalNotificationsPlugin? flutterLocalNotificationsPlugin,
    this.delay = const Duration(seconds: 1),
  }) : flutterLocalNotificationsPlugin =
           flutterLocalNotificationsPlugin ??
           FlutterLocalNotificationsPlugin() {
    _subscription = client.onSync.stream.listen(_onSync);
  }

  final Client client;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin;
  final Duration delay;
  late final StreamSubscription<SyncUpdate> _subscription;
  final _pendingRoomIds = <String>{};
  bool _clearAll = true;
  Timer? _timer;
  Future<void> _clearing = Future.value();

  void _onSync(SyncUpdate update) {
    final rooms = update.rooms;
    _pendingRoomIds
      ..addAll(rooms?.join?.keys ?? const [])
      ..addAll(rooms?.leave?.keys ?? const []);
    if (_clearAll || _pendingRoomIds.isNotEmpty) {
      _timer ??= Timer(delay, _clear);
    }
  }

  void clearAll() {
    _clearAll = true;
    _timer ??= Timer(delay, _clear);
  }

  Future<void> _clear() {
    _timer = null;
    final roomIds = _clearAll ? null : {..._pendingRoomIds};
    _clearAll = false;
    _pendingRoomIds.clear();
    return _clearing = _clearing.then(
      (_) => clearReadNotifications(
        client: client,
        roomIds: roomIds,
        flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
      ),
    );
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _subscription.cancel();
  }
}
