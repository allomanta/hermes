// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/services.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/settings_emotes/copy_to_emote_pack.dart';
import 'package:hermes/utils/adaptive_bottom_sheet.dart';
import 'package:hermes/utils/date_time_extension.dart';
import 'package:hermes/utils/file_description.dart';
import 'package:hermes/utils/localized_exception_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:hermes/utils/reply_swipe.dart';
import 'package:hermes/utils/sticker_history.dart';
import 'package:hermes/utils/sticker_names.dart';
import 'package:hermes/utils/string_color.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/emoji_search_view.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:hermes/widgets/member_actions_popup_menu_button.dart';
import 'package:hermes/widgets/secondary_click_detector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../config/app_config.dart';
import '../sticker_picker_dialog.dart';
import 'message_content.dart';
import 'message_reactions.dart';
import 'message_timestamp.dart';
import 'reply_content.dart';
import 'state_message.dart';

enum _MessageAction {
  reply,
  copy,
  forward,
  pin,
  edit,
  favorite,
  addToPack,
  download,
  info,
  redact,
}

class Message extends StatelessWidget {
  final Event event;
  final Event? nextEvent;
  final Event? previousEvent;
  final bool displayReadMarker;
  final void Function(Event) onSelect;
  final void Function(Event) onInfoTab;
  final void Function(String) scrollToEventId;
  final void Function() onReply;
  final void Function() onForward;
  final void Function() onCopy;
  final void Function() onPin;
  final void Function() onRedact;
  final void Function() onMention;
  final void Function() onEdit;
  final ({bool pin, bool edit, bool redact}) Function() allowedActions;
  final void Function(EventId eventId)? enterThread;
  final bool longPressSelect;
  final bool selected;
  final bool Function()? hasTextSelection;
  final bool singleSelected;
  final Timeline timeline;
  final bool highlightMarker;
  final bool animateIn;
  final bool wallpaperMode;
  final void Function()? onExpand;
  final bool isCollapsed;
  final Set<String> bigEmojis;

  const Message(
    this.event, {
    this.nextEvent,
    this.previousEvent,
    this.displayReadMarker = false,
    this.longPressSelect = false,
    required this.bigEmojis,
    required this.onSelect,
    required this.onInfoTab,
    required this.scrollToEventId,
    required this.onReply,
    required this.onForward,
    required this.onCopy,
    required this.onPin,
    required this.onRedact,
    this.selected = false,
    required this.onEdit,
    required this.allowedActions,
    required this.singleSelected,
    required this.timeline,
    this.highlightMarker = false,
    this.animateIn = false,
    this.wallpaperMode = false,
    required this.onMention,
    this.onExpand,
    required this.enterThread,
    this.isCollapsed = false,
    this.hasTextSelection,
    super.key,
  });

  ImagePackImageContent? _stickerContent() {
    if (event.type != EventTypes.Sticker) return null;
    final url = event.content.tryGet<String>('url');
    if (url == null) return null;
    return ImagePackImageContent.fromJson({
      'url': url,
      'body': ?event.content.tryGet<String>('body'),
      'info': ?event.content.tryGetMap<String, Object?>('info'),
    });
  }

  Future<void> _toggleFavorite(
    BuildContext context,
    ImagePackImageContent sticker,
    bool favorite,
  ) async {
    try {
      await setFavoriteSticker(event.room.client, sticker, favorite);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
    }
  }

  Future<void> _addToPack(
    BuildContext context,
    ImagePackImageContent sticker,
  ) => copyToEmotePack(
    context,
    client: event.room.client,
    source: ImagePackContent.fromJson({
      'images': {stickerNameFor(sticker.body): sticker.toJson()},
    }),
  );

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox?;
    if (overlay == null) return;

    final local = overlay.globalToLocal(globalPosition);
    final l10n = L10n.of(context);
    final allowed = allowedActions();
    final sticker = _stickerContent();
    final favorite =
        sticker != null && isFavoriteSticker(event.room.client, sticker.url);

    final menuActions = <_ContextMenuAction>[
      _ContextMenuAction(
        action: _MessageAction.reply,
        icon: Icons.reply_outlined,
        label: l10n.reply,
      ),
      if (sticker == null)
        _ContextMenuAction(
          action: _MessageAction.copy,
          icon: Icons.copy_outlined,
          label: l10n.copy,
        ),
      _ContextMenuAction(
        action: _MessageAction.forward,
        icon: Icons.forward,
        label: l10n.forward,
      ),
      if (allowed.pin)
        _ContextMenuAction(
          action: _MessageAction.pin,
          icon: Icons.push_pin_outlined,
          label: event.room.pinnedEventIds.contains(event.eventId)
              ? l10n.unpin
              : l10n.pin,
        ),
      if (allowed.edit && sticker == null)
        _ContextMenuAction(
          action: _MessageAction.edit,
          icon: Icons.edit_outlined,
          label: l10n.edit,
        ),
      if (sticker != null) ...[
        _ContextMenuAction(
          action: _MessageAction.favorite,
          icon: favorite ? Icons.star : Icons.star_outline,
          label: favorite ? l10n.removeFromFavorites : l10n.addToFavorites,
        ),
        _ContextMenuAction(
          action: _MessageAction.addToPack,
          icon: Icons.library_add_outlined,
          label: l10n.addToPack,
        ),
      ],
      if ({
        MessageTypes.Video,
        MessageTypes.Image,
        MessageTypes.Sticker,
        MessageTypes.Audio,
        MessageTypes.File,
      }.contains(event.messageType))
        _ContextMenuAction(
          action: _MessageAction.download,
          icon: Icons.download_outlined,
          label: l10n.downloadFile,
        ),
      _ContextMenuAction(
        action: _MessageAction.info,
        icon: Icons.info_outlined,
        label: l10n.messageInfo,
      ),
      if (allowed.redact)
        _ContextMenuAction(
          action: _MessageAction.redact,
          icon: Icons.delete_outlined,
          label: l10n.delete,
          isDestructive: true,
        ),
    ];

    final route = _ContextMenuRoute(
      position: local,
      actions: menuActions,
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
    );
    ModalRoute.of(context)?.popped.whenComplete(() {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    if (!context.mounted) return;
    switch (result) {
      case _MessageAction.reply:
        onReply();
        break;
      case _MessageAction.copy:
        onCopy();
        break;
      case _MessageAction.forward:
        onForward();
        break;
      case _MessageAction.pin:
        onPin();
        break;
      case _MessageAction.edit:
        onEdit();
        break;
      case _MessageAction.favorite:
        unawaited(_toggleFavorite(context, sticker!, !favorite));
        break;
      case _MessageAction.addToPack:
        unawaited(_addToPack(context, sticker!));
        break;
      case _MessageAction.download:
        unawaited(event.saveFile(context));
        break;
      case _MessageAction.info:
        onInfoTab(event);
        break;
      case _MessageAction.redact:
        onRedact();
        break;
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (!{
      EventTypes.Message,
      EventTypes.Sticker,
      EventTypes.CallInvite,
      PollEventContent.startType,
    }.contains(event.type)) {
      if (event.type.startsWith('m.call.')) {
        return const SizedBox.shrink();
      }
      return StateMessage(event, onExpand: onExpand, isCollapsed: isCollapsed);
    }

    if (event.type == EventTypes.Message &&
        event.messageType == EventTypes.KeyVerificationRequest) {
      return StateMessage(event);
    }

    final client = Matrix.of(context).client;
    final ownMessage = event.senderId == client.userID;
    final alignment = ownMessage ? Alignment.topRight : Alignment.topLeft;

    var color = theme.colorScheme.surfaceContainerHigh;
    final displayDate =
        nextEvent == null ||
        !event.originServerTs.sameDay(nextEvent!.originServerTs);
    final nextEventSameSender =
        nextEvent != null &&
        {EventTypes.Message, EventTypes.Sticker}.contains(nextEvent!.type) &&
        nextEvent!.senderId == event.senderId &&
        nextEvent!.originServerTs.sameEnvironment(event.originServerTs);

    final previousEventSameSender =
        previousEvent != null &&
        {
          EventTypes.Message,
          EventTypes.Sticker,
        }.contains(previousEvent!.type) &&
        previousEvent!.senderId == event.senderId &&
        previousEvent!.originServerTs.sameEnvironment(event.originServerTs);

    final textColor = ownMessage
        ? theme.onBubbleColor
        : theme.colorScheme.onSurface;

    final linkColor = ownMessage
        ? theme.brightness == Brightness.light
              ? theme.colorScheme.primaryFixed
              : theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.primary;

    final rowMainAxisAlignment = ownMessage
        ? MainAxisAlignment.end
        : MainAxisAlignment.start;

    final displayEvent = event.getDisplayEvent(timeline);
    const hardCorner = Radius.circular(4);
    const roundedCorner = Radius.circular(AppConfig.borderRadius);
    final borderRadius = BorderRadius.only(
      topLeft: !ownMessage && nextEventSameSender ? hardCorner : roundedCorner,
      topRight: ownMessage && nextEventSameSender ? hardCorner : roundedCorner,
      bottomLeft: !ownMessage && previousEventSameSender
          ? hardCorner
          : roundedCorner,
      bottomRight: ownMessage ? hardCorner : roundedCorner,
    );
    const avatarSize = Avatar.defaultSize;
    final noBubble =
        ({
              MessageTypes.Video,
              MessageTypes.Image,
              MessageTypes.Sticker,
            }.contains(event.messageType) &&
            event.fileDescription == null &&
            !event.redacted) ||
        (event.messageType == MessageTypes.Text &&
            event.relationshipType == null &&
            event.onlyEmotes &&
            event.numberEmotes > 0 &&
            event.numberEmotes <= 3);

    if (ownMessage) {
      color = displayEvent.status.isError
          ? Colors.redAccent
          : ((event.status == EventStatus.sending)
                ? theme.bubbleColor.withAlpha(160)
                : theme.bubbleColor);
    }

    final sentReactions = <String>{};
    if (singleSelected) {
      sentReactions.addAll(
        event
            .aggregatedEvents(timeline, RelationshipTypes.reaction)
            .where(
              (event) =>
                  event.senderId == event.room.client.userID &&
                  event.type == 'm.reaction',
            )
            .map(
              (event) => event.content
                  .tryGetMap<String, Object?>('m.relates_to')
                  ?.tryGet<String>('key'),
            )
            .whereType<String>(),
      );
    }

    final hasReactions = event.hasAggregatedEvents(
      timeline,
      RelationshipTypes.reaction,
    );

    final threadChildren = event.aggregatedEvents(
      timeline,
      RelationshipTypes.thread,
    );
    final isEdited = event.hasAggregatedEvents(
      timeline,
      RelationshipTypes.edit,
    );

    final showReactionPicker =
        singleSelected && event.room.canSendDefaultMessages;

    final enterThread = this.enterThread;
    final sender = event.senderFromMemoryOrFallback;

    final wallpaperTextShadow = !wallpaperMode
        ? null
        : [
            Shadow(
              offset: Offset(0.0, 0.0),
              blurRadius: 2,
              color: theme.colorScheme.surface,
            ),
          ];
    final eventStateTextColor = theme.colorScheme.onSurface;

    return Center(
      child: Container(
        constraints: const BoxConstraints(
          maxWidth: PantheonThemes.maxTimelineWidth,
        ),
        padding: EdgeInsets.only(
          left: 8.0,
          right: 8.0,
          top: nextEventSameSender ? 1.0 : 8.0,
          bottom: previousEventSameSender || previousEvent == null ? 1.0 : 8.0,
        ),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: ownMessage ? .end : .start,
          children: <Widget>[
            if (displayDate)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Center(
                  child: Material(
                    borderRadius: BorderRadius.circular(
                      AppConfig.borderRadius * 2,
                    ),
                    color: theme.colorScheme.surface.withAlpha(128),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 2.0,
                      ),
                      child: Text(
                        event.originServerTs.localizedDate(
                          context,
                          alwaysShowYear: true,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            SecondaryClickDetector(
              enabled: hasTextSelection == null
                  ? null
                  : () => !hasTextSelection!(),
              onSecondaryTapUp: (details) =>
                  _showContextMenu(context, details.globalPosition),
              child: ReplySwipe(
                key: ValueKey(event.transactionId ?? event.eventId),
                rightToLeft: AppSettings.swipeRightToLeftToReply.value,
                onReply: onReply,
                translateChild: false,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: InkWell(
                        hoverColor: longPressSelect ? Colors.transparent : null,
                        enableFeedback: !selected,
                        onLongPress: () => onSelect(event),
                        onTapUp: longPressSelect
                            ? (_) => onSelect(event)
                            : (details) => _showContextMenu(
                                context,
                                details.globalPosition,
                              ),
                        borderRadius: BorderRadius.circular(
                          AppConfig.borderRadius / 2,
                        ),
                        child: Material(
                          borderRadius: BorderRadius.circular(
                            AppConfig.borderRadius / 2,
                          ),
                          color: selected || highlightMarker
                              ? theme.colorScheme.secondaryContainer.withAlpha(
                                  128,
                                )
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: .start,
                      mainAxisAlignment: rowMainAxisAlignment,
                      children: [
                        if (longPressSelect && !event.redacted)
                          SizedBox(
                            height: avatarSize,
                            width: avatarSize,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: L10n.of(context).select,
                              icon: Icon(
                                selected
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                              ),
                              onPressed: () => onSelect(event),
                            ),
                          )
                        else if (nextEventSameSender || ownMessage)
                          SizedBox(width: avatarSize)
                        else
                          FutureBuilder<User?>(
                            future: event.fetchSenderUser(),
                            builder: (context, snapshot) {
                              final user = snapshot.data ?? sender;
                              return Avatar(
                                mxContent: user.avatarUrl,
                                name: user.calcDisplayname(),
                                onTap: () => showMemberActionsPopupMenu(
                                  context: context,
                                  user: user,
                                  onMention: onMention,
                                ),
                                size: avatarSize,
                                presenceUserId: user.stateKey,
                                presenceBackgroundColor: wallpaperMode
                                    ? Colors.transparent
                                    : null,
                              );
                            },
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisSize: .min,
                            children: [
                              Padding(
                                padding: EdgeInsets.only(left: 8.0),
                                child: Row(
                                  mainAxisAlignment: ownMessage ? .end : .start,
                                  children: [
                                    if (sender.powerLevel.role !=
                                            PowerLevelRole.user &&
                                        !nextEventSameSender &&
                                        !ownMessage &&
                                        !event.room.isDirectChat)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 2.0,
                                        ),
                                        child: Icon(
                                          sender.powerLevel.role ==
                                                  PowerLevelRole.moderator
                                              ? Icons.add_moderator_outlined
                                              : Icons.admin_panel_settings,
                                          size: 14,
                                          color: theme
                                              .colorScheme
                                              .onPrimaryContainer,
                                        ),
                                      ),
                                    if ((!nextEventSameSender) && !ownMessage)
                                      FutureBuilder<User?>(
                                        future: event.fetchSenderUser(),
                                        builder: (context, snapshot) {
                                          final displayname =
                                              snapshot.data
                                                  ?.calcDisplayname() ??
                                              sender.calcDisplayname();
                                          return ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxWidth: 200,
                                            ),
                                            child: Text(
                                              displayname,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: event.room.isDirectChat
                                                    ? Colors.transparent
                                                    : (theme.brightness ==
                                                              Brightness.light
                                                          ? displayname
                                                                .colorScheme
                                                                .primary
                                                          : displayname
                                                                .colorScheme
                                                                .primaryContainer),
                                                fontSize: 11,
                                                shadows: event.room.isDirectChat
                                                    ? null
                                                    : wallpaperTextShadow,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),

                              ReplySwipeOffset(
                                child: Container(
                                  alignment: alignment,
                                  padding: const EdgeInsets.only(left: 8),
                                  child: GestureDetector(
                                    onTapUp: longPressSelect
                                        ? (_) => onSelect(event)
                                        : (details) => _showContextMenu(
                                            context,
                                            details.globalPosition,
                                          ),
                                    onDoubleTap:
                                        AppSettings.doubleTapToReact.value &&
                                            event.room.canSendDefaultMessages
                                        ? () {
                                            HapticFeedback.lightImpact();
                                            final emoji = AppSettings
                                                .doubleTapReaction
                                                .value;
                                            final existingReaction = event
                                                .aggregatedEvents(
                                                  timeline,
                                                  RelationshipTypes.reaction,
                                                )
                                                .firstWhereOrNull(
                                                  (e) =>
                                                      e.senderId ==
                                                          event
                                                              .room
                                                              .client
                                                              .userID &&
                                                      e.content
                                                              .tryGetMap<
                                                                String,
                                                                Object?
                                                              >('m.relates_to')
                                                              ?.tryGet<String>(
                                                                'key',
                                                              ) ==
                                                          emoji,
                                                );
                                            if (existingReaction != null) {
                                              existingReaction.redactEvent();
                                            } else {
                                              event.room.sendReaction(
                                                event.eventId,
                                                emoji,
                                              );
                                            }
                                          }
                                        : null,
                                    onLongPress: longPressSelect
                                        ? null
                                        : () {
                                            HapticFeedback.heavyImpact();
                                            onSelect(event);
                                          },
                                    child: _AnimateIn(
                                      key: ValueKey(
                                        event.transactionId ?? event.eventId,
                                      ),
                                      animateIn: animateIn,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: noBubble
                                              ? Colors.transparent
                                              : color,
                                          borderRadius: borderRadius,
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              AppConfig.borderRadius,
                                            ),
                                          ),
                                          constraints: const BoxConstraints(
                                            maxWidth:
                                                PantheonThemes.columnWidth *
                                                1.5,
                                          ),
                                          child: Column(
                                            mainAxisSize: .min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              if (event.inReplyToEventId(
                                                    includingFallback: false,
                                                  ) !=
                                                  null)
                                                FutureBuilder<Event?>(
                                                  future: event.getReplyEvent(
                                                    timeline,
                                                  ),
                                                  builder:
                                                      (
                                                        BuildContext context,
                                                        snapshot,
                                                      ) {
                                                        final replyEvent =
                                                            snapshot.hasData
                                                            ? snapshot.data!
                                                            : Event(
                                                                eventId:
                                                                    event
                                                                        .inReplyToEventId() ??
                                                                    EventId(
                                                                      '\$fake_event_id',
                                                                    ),
                                                                content: {
                                                                  'msgtype':
                                                                      'm.text',
                                                                  'body': '...',
                                                                },
                                                                senderId: event
                                                                    .senderId,
                                                                type:
                                                                    'm.room.message',
                                                                room:
                                                                    event.room,
                                                                status:
                                                                    EventStatus
                                                                        .sent,
                                                                originServerTs:
                                                                    DateTime.now(),
                                                              );
                                                        return Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                left: 16,
                                                                right: 16,
                                                                top: 8,
                                                              ),
                                                          child: Material(
                                                            color: Colors
                                                                .transparent,
                                                            borderRadius:
                                                                ReplyContent
                                                                    .borderRadius,
                                                            child: InkWell(
                                                              borderRadius:
                                                                  ReplyContent
                                                                      .borderRadius,
                                                              onTap: () =>
                                                                  scrollToEventId(
                                                                    replyEvent
                                                                        .eventId,
                                                                  ),
                                                              child: AbsorbPointer(
                                                                child: ReplyContent(
                                                                  replyEvent,
                                                                  ownMessage:
                                                                      ownMessage,
                                                                  timeline:
                                                                      timeline,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        );
                                                      },
                                                ),
                                              MessageContent(
                                                displayEvent,
                                                textColor: textColor,
                                                linkColor: linkColor,
                                                onInfoTab: onInfoTab,
                                                borderRadius: borderRadius,
                                                timeline: timeline,
                                                selected: selected,
                                                bigEmojis: bigEmojis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              AnimatedSize(
                                duration: PantheonThemes.animationDuration,
                                curve: PantheonThemes.animationCurve,
                                alignment: Alignment.bottomCenter,
                                child: !hasReactions
                                    ? const SizedBox.shrink()
                                    : Container(
                                        alignment: ownMessage
                                            ? Alignment.centerRight
                                            : Alignment.centerLeft,
                                        padding: EdgeInsets.only(
                                          top: 1.0,
                                          left: 8.0,
                                          right: ownMessage ? 0 : 12.0,
                                        ),
                                        child: MessageReactions(
                                          event,
                                          timeline,
                                        ),
                                      ),
                              ),
                              Row(
                                mainAxisAlignment: ownMessage ? .end : .start,
                                children: [
                                  const SizedBox(width: 8),
                                  if (event.status.isSent &&
                                      (!previousEventSameSender || selected))
                                    MessageTimestamp(
                                      event: event,
                                      timeline: timeline,
                                      detailed: selected,
                                      color: eventStateTextColor,
                                      shadows: wallpaperTextShadow,
                                    ),
                                  if (isEdited) ...[
                                    Text(' ', style: TextStyle(fontSize: 11)),
                                    Text(
                                      L10n.of(context).edited,
                                      style: TextStyle(
                                        color: eventStateTextColor,
                                        fontSize: 11,
                                        shadows: wallpaperTextShadow,
                                      ),
                                    ),
                                  ],
                                  if (event.status == EventStatus.error) ...[
                                    Text(' ', style: TextStyle(fontSize: 11)),
                                    Text(
                                      L10n.of(context).couldNotBeSent,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: theme.colorScheme.error,
                                        shadows: wallpaperTextShadow,
                                      ),
                                    ),
                                    Text(' ', style: TextStyle(fontSize: 11)),
                                    Icon(
                                      Icons.error_outlined,
                                      size: 14,
                                      color: theme.colorScheme.error,
                                      shadows: wallpaperTextShadow,
                                    ),
                                  ],
                                  if (event.status == EventStatus.sending &&
                                      (!previousEventSameSender ||
                                          selected)) ...[
                                    Text(
                                      switch (event.fileSendingStatus) {
                                        null => L10n.of(context).sending,
                                        FileSendingStatus.generatingThumbnail =>
                                          L10n.of(context).generatingThumbnail,
                                        FileSendingStatus.encrypting => L10n.of(
                                          context,
                                        ).encrypting,
                                        FileSendingStatus.uploading => L10n.of(
                                          context,
                                        ).uploading,
                                      },
                                      style: TextStyle(
                                        color: eventStateTextColor,
                                        fontSize: 11,
                                        shadows: wallpaperTextShadow,
                                      ),
                                    ),
                                    Text(' ', style: TextStyle(fontSize: 11)),
                                    SizedBox.square(
                                      dimension: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Align(
                                alignment: ownMessage
                                    ? Alignment.bottomRight
                                    : Alignment.bottomLeft,
                                child: AnimatedSize(
                                  duration: PantheonThemes.animationDuration,
                                  curve: PantheonThemes.animationCurve,
                                  child: showReactionPicker
                                      ? Padding(
                                          padding: const EdgeInsets.all(4.0),
                                          child: Material(
                                            elevation: 4,
                                            borderRadius: BorderRadius.circular(
                                              AppConfig.borderRadius,
                                            ),
                                            shadowColor: theme
                                                .colorScheme
                                                .surface
                                                .withAlpha(128),
                                            child: SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                mainAxisSize: .min,
                                                children: [
                                                  ...AppConfig.defaultReactions.map(
                                                    (emoji) => IconButton(
                                                      padding: EdgeInsets.zero,
                                                      icon: Center(
                                                        child: Opacity(
                                                          opacity:
                                                              sentReactions
                                                                  .contains(
                                                                    emoji,
                                                                  )
                                                              ? 0.33
                                                              : 1,
                                                          child: Text(
                                                            emoji,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 20,
                                                                ),
                                                            textAlign: TextAlign
                                                                .center,
                                                          ),
                                                        ),
                                                      ),
                                                      onPressed:
                                                          sentReactions
                                                              .contains(emoji)
                                                          ? null
                                                          : () {
                                                              onSelect(event);
                                                              event.room
                                                                  .sendReaction(
                                                                    event
                                                                        .eventId,
                                                                    emoji,
                                                                  );
                                                            },
                                                    ),
                                                  ),
                                                  IconButton(
                                                    icon: const Icon(
                                                      Icons
                                                          .add_reaction_outlined,
                                                    ),
                                                    tooltip: L10n.of(
                                                      context,
                                                    ).customReaction,
                                                    onPressed: () async {
                                                      final emoji = await showAdaptiveBottomSheet<String>(
                                                        context: context,
                                                        builder: (context) => Scaffold(
                                                          appBar: AppBar(
                                                            title: Text(
                                                              L10n.of(
                                                                context,
                                                              ).customReaction,
                                                            ),
                                                            leading: CloseButton(
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    context,
                                                                  ).pop(null),
                                                            ),
                                                          ),
                                                          body: SizedBox(
                                                            height:
                                                                double.infinity,
                                                            child: DefaultTabController(
                                                              length: 2,
                                                              child: Column(
                                                                children: [
                                                                  TabBar(
                                                                    tabs: [
                                                                      Tab(
                                                                        text: L10n.of(
                                                                          context,
                                                                        ).emojis,
                                                                      ),
                                                                      Tab(
                                                                        text: L10n.of(
                                                                          context,
                                                                        ).stickers,
                                                                      ),
                                                                    ],
                                                                  ),
                                                                  Expanded(
                                                                    child: TabBarView(
                                                                      children: [
                                                                        EmojiPicker(
                                                                          onEmojiSelected:
                                                                              (
                                                                                _,
                                                                                emoji,
                                                                              ) =>
                                                                                  Navigator.of(
                                                                                    context,
                                                                                  ).pop(
                                                                                    emoji.emoji,
                                                                                  ),
                                                                          config: Config(
                                                                            locale: Localizations.localeOf(
                                                                              context,
                                                                            ),
                                                                            emojiViewConfig: const EmojiViewConfig(
                                                                              backgroundColor: Colors.transparent,
                                                                            ),
                                                                            bottomActionBarConfig: const BottomActionBarConfig(
                                                                              enabled: false,
                                                                            ),
                                                                            searchViewConfig: SearchViewConfig(
                                                                              customSearchView: EmojiSearchView.new,
                                                                              backgroundColor: theme.colorScheme.surface,
                                                                              buttonIconColor: theme.colorScheme.primary,
                                                                              hintText: L10n.of(
                                                                                context,
                                                                              ).search,
                                                                            ),
                                                                            categoryViewConfig: CategoryViewConfig(
                                                                              extraTab: CategoryExtraTab.SEARCH,
                                                                              initCategory: Category.SMILEYS,
                                                                              backspaceColor: theme.colorScheme.primary,
                                                                              iconColor: theme.colorScheme.primary.withAlpha(
                                                                                128,
                                                                              ),
                                                                              iconColorSelected: theme.colorScheme.primary,
                                                                              indicatorColor: theme.colorScheme.primary,
                                                                              backgroundColor: theme.colorScheme.surface,
                                                                            ),
                                                                            skinToneConfig: SkinToneConfig(
                                                                              dialogBackgroundColor: Color.lerp(
                                                                                theme.colorScheme.surface,
                                                                                theme.colorScheme.primaryContainer,
                                                                                0.75,
                                                                              )!,
                                                                              indicatorColor: theme.colorScheme.onSurface,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        StickerPickerDialog(
                                                                          room:
                                                                              event.room,
                                                                          usage:
                                                                              ImagePackUsage.emoticon,
                                                                          onSelected:
                                                                              (
                                                                                sticker,
                                                                              ) =>
                                                                                  Navigator.of(
                                                                                    context,
                                                                                  ).pop(
                                                                                    sticker.url.toString(),
                                                                                  ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                      if (emoji == null) {
                                                        return;
                                                      }
                                                      if (sentReactions
                                                          .contains(emoji)) {
                                                        return;
                                                      }
                                                      onSelect(event);

                                                      await event.room
                                                          .sendReaction(
                                                            event.eventId,
                                                            emoji,
                                                          );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (enterThread != null)
              AnimatedSize(
                duration: PantheonThemes.animationDuration,
                curve: PantheonThemes.animationCurve,
                alignment: Alignment.bottomCenter,
                child: threadChildren.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(
                          top: 2.0,
                          bottom: 8.0,
                          left: avatarSize + 8,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: PantheonThemes.columnWidth * 1.5,
                          ),
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              foregroundColor:
                                  theme.colorScheme.onSecondaryContainer,
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                            ),
                            onPressed: () => enterThread(event.eventId),
                            icon: const Icon(Icons.message),
                            label: Text(
                              '${L10n.of(context).countReplies(threadChildren.length)} | ${L10n.of(context).senderMessage(threadChildren.first.senderId == event.room.client.userID ? L10n.of(context).you : threadChildren.first.senderFromMemoryOrFallback.calcDisplayname(), threadChildren.first.calcLocalizedBody(MatrixLocals(L10n.of(context))))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
              ),
            if (displayReadMarker)
              Row(
                children: [
                  Expanded(
                    child: Divider(
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 16.0,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        AppConfig.borderRadius / 3,
                      ),
                      color: theme.colorScheme.surface.withAlpha(128),
                    ),
                    child: Text(
                      L10n.of(context).readUpToHere,
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  Expanded(
                    child: Divider(
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ContextMenuAction {
  final _MessageAction action;
  final IconData icon;
  final String label;
  final bool isDestructive;

  const _ContextMenuAction({
    required this.action,
    required this.icon,
    required this.label,
    this.isDestructive = false,
  });
}

class _ContextMenuRoute extends PopupRoute<_MessageAction> {
  final Offset position;
  final List<_ContextMenuAction> actions;

  _ContextMenuRoute({
    required this.position,
    required this.actions,
    required this.barrierLabel,
  }) : super(requestFocus: false);

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  final String? barrierLabel;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final theme = Theme.of(context);
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = math.max(
      0.0,
      MediaQuery.sizeOf(context).height - keyboardHeight - 16,
    );

    return CustomSingleChildLayout(
      delegate: _ContextMenuLayoutDelegate(
        position: position,
        keyboardHeight: keyboardHeight,
      ),
      child: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.surface,
        clipBehavior: Clip.hardEdge,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 200,
            maxWidth: 280,
            maxHeight: maxHeight,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final action in actions)
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: Icon(
                    action.icon,
                    color: action.isDestructive
                        ? theme.colorScheme.error
                        : null,
                  ),
                  title: Text(
                    action.label,
                    maxLines: 1,
                    style: action.isDestructive
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                  onTap: () => Navigator.of(context).pop(action.action),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContextMenuLayoutDelegate extends SingleChildLayoutDelegate {
  final Offset position;
  final double keyboardHeight;

  _ContextMenuLayoutDelegate({
    required this.position,
    required this.keyboardHeight,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.loose(constraints.biggest);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const padding = 8.0;
    final keyboardTop = size.height - keyboardHeight - padding;
    var dx = position.dx;
    var dy = position.dy;

    if (dx + childSize.width > size.width - padding) {
      dx = size.width - padding - childSize.width;
    }
    if (dx < padding) {
      dx = padding;
    }
    if (dy + childSize.height > keyboardTop) {
      dy = keyboardTop - childSize.height;
    }
    if (dy < padding) {
      dy = padding;
    }
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _ContextMenuLayoutDelegate oldDelegate) =>
      position != oldDelegate.position ||
      keyboardHeight != oldDelegate.keyboardHeight;
}

class _AnimateIn extends StatefulWidget {
  final bool animateIn;
  final Widget child;
  const _AnimateIn({required this.animateIn, required this.child, super.key});

  @override
  State<_AnimateIn> createState() => __AnimateInState();
}

class __AnimateInState extends State<_AnimateIn> {
  bool _animationFinished = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.animateIn) return widget.child;
    if (!_animationFinished) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _animationFinished = true;
        });
      });
    }

    return AnimatedSize(
      duration: PantheonThemes.animationDuration,
      curve: PantheonThemes.animationCurve,
      child: _animationFinished ? widget.child : const SizedBox.shrink(),
    );
  }
}
