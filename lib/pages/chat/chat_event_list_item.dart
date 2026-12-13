// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:hermes/pages/chat/chat.dart';
import 'package:hermes/pages/chat/events/message.dart';
import 'package:hermes/utils/account_config.dart';
import 'package:hermes/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

class ChatEventListItem extends StatelessWidget {
  final ChatController controller;
  final Timeline timeline;
  final List<Event> events;
  final int i;

  const ChatEventListItem({
    super.key,
    required this.controller,
    required this.timeline,
    required this.events,
    required this.i,
  });

  @override
  Widget build(BuildContext context) {
    final hasWallpaper =
        controller.room.client.applicationAccountConfig.wallpaperUrl != null;

    final event = events[i];
    final animateIn =
        (event.transactionId ?? event.eventId) == controller.animateInEventId;

    final nextEvent = i + 1 < events.length ? events[i + 1] : null;
    final previousEvent = i > 0 ? events[i - 1] : null;

    final canExpand =
        event.isCollapsedState &&
        nextEvent?.isCollapsedState == true &&
        previousEvent?.isCollapsedState != true;
    final isCollapsed =
        event.isCollapsedState &&
        previousEvent?.isCollapsedState == true &&
        !controller.expandedEventIds.contains(event.eventId);

    return AutoScrollTag(
      key: ValueKey(event.transactionId ?? event.eventId),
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
        highlightMarker: controller.scrollToEventIdMarker == event.eventId,
        onSelect: controller.onSelectMessage,
        hasTextSelection: () => controller.timelineHasTextSelection,
        scrollToEventId: controller.scrollToEventId,
        longPressSelect: controller.selectedEvents.isNotEmpty,
        selected: controller.selectedEvents.any(
          (e) => e.eventId == event.eventId,
        ),
        singleSelected:
            controller.selectedEvents.singleOrNull?.eventId == event.eventId,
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
                !controller.expandedEventIds.contains(event.eventId),
              )
            : null,
      ),
    );
  }
}
