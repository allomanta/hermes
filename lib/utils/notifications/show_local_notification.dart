// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/client_download_content_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:hermes/utils/notifications/notification_background_handler.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/widgets/hermes_app.dart';
import 'package:hermes/widgets/incoming_call_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/html.dart' as html;

final html.AudioElement _audioPlayer = html.AudioElement()
  ..src = 'assets/assets/sounds/notification.mp3'
  ..load();

Future<void> showLocalNotification(
  Event event, {
  required BuildContext context,
  required String? activeRoomId,
  required void Function(Client client) setActiveClient,
}) async {
  if (event.type == RtcNotificationContent.eventType &&
      event.tryParseRtcNotificationContent()?.notificationType == .ring) {
    final dialogContext =
        HermesApp.router.routerDelegate.navigatorKey.currentContext ??
        context;
    showDialog<bool>(
      context: dialogContext,
      builder: (_) => IncomingCallDialog(event: event),
    ).then((joinCall) {
      if (joinCall != true) return;
      if (!dialogContext.mounted) return;
      setActiveClient(event.room.client);
      HermesApp.router.go('/rooms/${event.room.id}?action=call');
    });
  }

  if (kIsWeb &&
      WebFlutterLocalNotificationsPlugin().permissionStatus != .granted) {
    return;
  }

  final l10n = L10n.of(context);
  final client = event.room.client;
  final roomId = event.room.id;
  if (activeRoomId == roomId) {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
  }

  final title = event.room.getLocalizedDisplayname(MatrixLocals(l10n));
  var body = event.calcLocalizedBody(
    MatrixLocals(l10n),
    plaintextBody: true,
    hideReply: true,
    hideEdit: true,
    removeMarkdown: true,
  );
  if (!event.room.isDirectChat) {
    final sender =
        await event.fetchSenderUser() ?? event.senderFromMemoryOrFallback;
    body = l10n.senderMessage(sender.calcDisplayname(), body);
  }
  final avatarUrl = event.room.avatar;

  const size = 128;
  const thumbnailMethod = ThumbnailMethod.crop;

  if (kIsWeb && avatarUrl != null) {
    // Pre-cache so that we can later just set the thumbnail uri as icon:
    try {
      await client.downloadMxcCached(
        avatarUrl,
        width: size,
        height: size,
        thumbnailMethod: thumbnailMethod,
        isThumbnail: true,
        rounded: true,
      );
    } catch (e, s) {
      Logs().d('Unable to pre-download avatar for web notification', e, s);
    }
  }

  final id = PlatformInfos.isMacOS || PlatformInfos.isIOS || PlatformInfos.isWeb
      ? '${client.clientName}_${roomId}_${event.eventId}'.hashCode
      : '${client.clientName}_$roomId'.hashCode;

  final unreadRooms = client.rooms.where((r) => r.isUnreadOrInvited).length;

  if (kIsWeb && AppSettings.webNotificationSound.value) _audioPlayer.play();

  await FlutterLocalNotificationsPlugin().show(
    id: id,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      linux: LinuxNotificationDetails(
        sound: ThemeLinuxSound('message-new-instant'),
        actions: switch (event.type) {
          EventTypes.Message || EventTypes.Encrypted || EventTypes.Sticker => [
            LinuxNotificationAction(
              key: HermesNotificationActions.markAsRead.name,
              label: l10n.markAsRead,
            ),
            LinuxNotificationAction(
              key: HermesNotificationActions.mute.name,
              label: l10n.mute,
            ),
          ],
          RtcNotificationContent.eventType => [
            LinuxNotificationAction(
              key: HermesNotificationActions.enterCall.name,
              label: l10n.enterCall,
            ),
          ],
          _ => [],
        },
      ),
      windows: WindowsNotificationDetails(timestamp: event.originServerTs),
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
        presentBadge: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
        badgeNumber: unreadRooms,
        threadIdentifier: '${client.clientName}_$roomId',
      ),
      web: WebNotificationDetails(
        renotify: true,
        iconUrl: kIsWeb
            ? await avatarUrl?.getThumbnailUri(
                client,
                width: size,
                height: size,
                method: thumbnailMethod,
              )
            : null,
        timestamp: event.originServerTs,
      ),
    ),
    payload: HermesPushPayload(
      client.clientName,
      event.room.id,
      event.eventId,
    ).toString(),
  );
  // Linux cannot enumerate delivered notifications, so remember them to be
  // able to clear them once the room has been read.
  if (PlatformInfos.isLinux) {
    trackedRoomNotifications[id] = (
      clientName: client.clientName,
      roomId: roomId,
      close: null,
    );
  }
}
