// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/chat.dart';
import 'package:hermes/pages/chat/encryption_info.dart';
import 'package:hermes/pages/chat/events/message.dart';
import 'package:hermes/pages/chat/seen_by_row.dart';
import 'package:hermes/pages/chat/typing_indicators.dart';
import 'package:hermes/utils/account_config.dart';
import 'package:hermes/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/mxc_image_viewer.dart';
import 'package:hermes/widgets/stop_scroll_on_pointer_down.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../../config/app_config.dart';

class ChatEventList extends StatelessWidget {
  final ChatController controller;

  const ChatEventList({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final timeline = controller.timeline;

    if (controller.room.membership == .invite) {
      final room = controller.room;
      final inviteState = room.unsafeGetUserFromMemoryOrFallback(
        room.client.userID!,
      );
      final sender = room
          .unsafeGetUserFromMemoryOrFallback(inviteState.senderId)
          .calcDisplayname();
      final nameOrAlias = room.name.isNotEmpty
          ? room.name
          : room.canonicalAlias.isNotEmpty
          ? room.canonicalAlias
          : null;
      final roomAvatar = room.avatar;

      return Center(
        child: Container(
          padding: const EdgeInsets.all(32.0),
          alignment: .center,
          constraints: BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisAlignment: .center,
            crossAxisAlignment: .center,
            spacing: 16,
            children: [
              Avatar(
                mxContent: roomAvatar,
                name: room.getLocalizedDisplayname(),
                size: Avatar.defaultSize * 2.5,
                onTap: roomAvatar != null
                    ? () => showDialog(
                        context: context,
                        builder: (_) => MxcImageViewer(roomAvatar),
                      )
                    : null,
                borderRadius: room.isSpace
                    ? BorderRadius.circular(AppConfig.spaceBorderRadius * 2.5)
                    : null,
              ),
              Text(
                nameOrAlias == null
                    ? L10n.of(context).youInvitedBy(sender)
                    : room.isSpace
                    ? L10n.of(
                        context,
                      ).senderHasInvitedYouToTheSpace(sender, nameOrAlias)
                    : L10n.of(
                        context,
                      ).senderHasInvitedYouToTheChat(sender, nameOrAlias),
                textAlign: .center,
              ),
            ],
          ),
        ),
      );
    }

    if (timeline == null) {
      return const Center(child: CupertinoActivityIndicator());
    }

    final horizontalPadding = PantheonThemes.isColumnMode(context) ? 8.0 : 0.0;

    final events = timeline.events.filterByVisibleInGui(
      threadId: controller.activeThreadId,
    );

    // create a map of eventId --> index to greatly improve performance of
    // ListView's findChildIndexCallback
    final thisEventsKeyMap = <String, int>{};
    for (var i = 0; i < events.length; i++) {
      thisEventsKeyMap[events[i].eventId] = i;
    }

    final hasWallpaper =
        controller.room.client.applicationAccountConfig.wallpaperUrl != null;

    return SelectionArea(
      onSelectionChanged: (content) => controller.timelineHasTextSelection =
          content?.plainText.isNotEmpty == true,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(AppSettings.fontSizeFactor.value),
        ),
        child: StopScrollOnPointerDown(
          controller: controller.scrollController,
          child: ListView.custom(
            padding: EdgeInsets.only(
              top: 8 + MediaQuery.paddingOf(context).top,
              bottom: 8,
              left: horizontalPadding,
              right: horizontalPadding,
            ),
            reverse: true,
            controller: controller.scrollController,
            keyboardDismissBehavior: PlatformInfos.isIOS
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : ScrollViewKeyboardDismissBehavior.manual,
            childrenDelegate: SliverChildBuilderDelegate(
              (BuildContext context, int i) {
                // Footer to display typing indicator and read receipts:
                if (i == 0) {
                  if (timeline.canRequestFuture) {
                    return Center(
                      child: TextButton.icon(
                        onPressed: timeline.isRequestingFuture
                            ? null
                            : controller.requestFuture,
                        icon: timeline.isRequestingFuture
                            ? CircularProgressIndicator.adaptive(strokeWidth: 2)
                            : const Icon(Icons.arrow_downward_outlined),
                        label: Text(L10n.of(context).loadMore),
                      ),
                    );
                  }
                  return Column(
                    mainAxisSize: .min,
                    children: [
                      if (events.isNotEmpty)
                        SeenByRow(event: events.first, timeline: timeline),
                      TypingIndicators(controller),
                      EncryptionInfo(room: controller.room),
                    ],
                  );
                }

                // Request history button or progress indicator:
                if (i == events.length + 1) {
                  if (controller.activeThreadId != null ||
                      !timeline.canRequestHistory) {
                    return const SizedBox.shrink();
                  }
                  return Builder(
                    builder: (context) {
                      final visibleIndex = timeline.events.lastIndexWhere(
                        (event) =>
                            !event.isCollapsedState && event.isVisibleInGui,
                      );
                      if (visibleIndex > timeline.events.length - 50) {
                        WidgetsBinding.instance.addPostFrameCallback(
                          controller.requestHistory,
                        );
                      }
                      return Center(
                        child: TextButton.icon(
                          onPressed: timeline.isRequestingHistory
                              ? null
                              : controller.requestHistory,
                          icon: timeline.isRequestingHistory
                              ? CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                )
                              : const Icon(Icons.arrow_upward_outlined),
                          label: Text(L10n.of(context).loadMore),
                        ),
                      );
                    },
                  );
                }
                i--;

                // The message at this index:
                final event = events[i];
                final animateIn =
                    (event.transactionId ?? event.eventId) ==
                    controller.animateInEventId;

                final nextEvent = i + 1 < events.length ? events[i + 1] : null;
                final previousEvent = i > 0 ? events[i - 1] : null;

                // Collapsed state event
                final canExpand =
                    event.isCollapsedState &&
                    nextEvent?.isCollapsedState == true &&
                    previousEvent?.isCollapsedState != true;
                final isCollapsed =
                    event.isCollapsedState &&
                    previousEvent?.isCollapsedState == true &&
                    !controller.expandedEventIds.contains(event.eventId);

                return AutoScrollTag(
                  key: ValueKey(event.eventId),
                  index: i,
                  controller: controller.scrollController,
                  child: Message(
                    event,
                    bigEmojis: controller.bigEmojis,
                    animateIn: animateIn,
                    onReply: () => controller.replyAction(replyTo: event),
                    onForward: () => controller.forwardEventsAction([event]),
                    onPin: () => controller.pinEvent(event),
                    onRedact: () => controller.redactEventsAction([event]),
                    onEdit: () => controller.editEventAction(event),
                    allowedActions: () => (
                      pin: controller.canPinEvent(event),
                      edit: controller.canEditEvent(event),
                      redact: controller.canRedactEvent(event),
                    ),
                    onCopy: () => controller.copyEventsAction([event]),
                    onInfoTab: controller.showEventInfo,
                    onMention: () => controller.sendController.text +=
                        '${event.senderFromMemoryOrFallback.mention} ',
                    highlightMarker:
                        controller.scrollToEventIdMarker == event.eventId,
                    onSelect: controller.onSelectMessage,
                    hasTextSelection: () => controller.timelineHasTextSelection,
                    scrollToEventId: (String eventId) =>
                        controller.scrollToEventId(eventId),
                    longPressSelect: controller.selectedEvents.isNotEmpty,
                    selected: controller.selectedEvents.any(
                      (e) => e.eventId == event.eventId,
                    ),
                    singleSelected:
                        controller.selectedEvents.singleOrNull?.eventId ==
                        event.eventId,
                    timeline: timeline,
                    displayReadMarker:
                        i > 0 && controller.readMarkerEventId == event.eventId,
                    nextEvent: nextEvent,
                    previousEvent: previousEvent,
                    wallpaperMode: hasWallpaper,
                    isCollapsed: isCollapsed,
                    enterThread: controller.activeThreadId == null
                        ? controller.enterThread
                        : null,
                    onExpand: canExpand
                        ? () => controller.expandEventsFrom(
                            event,
                            !controller.expandedEventIds.contains(
                              event.eventId,
                            ),
                          )
                        : null,
                  ),
                );
              },
              childCount: events.length + 2,
              findChildIndexCallback: (key) =>
                  controller.findChildIndexCallback(key, thisEventsKeyMap),
            ),
          ),
        ),
      ),
    );
  }
}
