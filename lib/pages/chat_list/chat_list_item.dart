import 'package:hermes/config/app_config.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/unread_bubble.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_decline_invite.dart';
import 'package:hermes/utils/room_status_extension.dart';
import 'package:hermes/utils/well_formed_text.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/hover_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import '../../utils/date_time_extension.dart';
import '../../widgets/avatar.dart';

class ChatListItem extends StatelessWidget {
  final Room room;
  final Room? space;
  final bool activeChat;
  final void Function(BuildContext context, Offset globalPosition)? onLongPress;
  final void Function()? onForget;
  final void Function() onTap;
  final String? filter;

  const ChatListItem(
    this.room, {
    this.activeChat = false,
    required this.onTap,
    this.onLongPress,
    this.onForget,
    this.filter,
    this.space,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final isMuted = room.pushRuleState != PushRuleState.notify;
    final typingText = wellFormedText(room.getLocalizedTypingText(context));
    final lastEvent = room.lastEvent;
    final ownMessage = lastEvent?.senderId == room.client.userID;
    final directChatMatrixId = room.directChatMatrixID;
    final isDirectChat = directChatMatrixId != null;
    final hasNotifications = room.notificationCount > 0;
    final backgroundColor = activeChat
        ? theme.colorScheme.secondaryContainer
        : null;
    final displayname = wellFormedText(
      room.getLocalizedDisplayname(MatrixLocals(L10n.of(context))),
    );
    final filter = this.filter;
    if (filter != null && !displayname.toLowerCase().contains(filter)) {
      return const SizedBox.shrink();
    }

    final needLastEventSender =
        lastEvent != null &&
        room.getState(EventTypes.RoomMember, lastEvent.senderId) == null;
    final space = this.space;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        clipBehavior: Clip.hardEdge,
        color: backgroundColor,
        child: FutureBuilder(
          future: room.name.isEmpty ? room.loadHeroUsers() : null,
          builder: (context, snapshot) => HoverBuilder(
            builder: (context, listTileHovered) => GestureDetector(
              onSecondaryTapUp: (details) =>
                  onLongPress?.call(context, details.globalPosition),
              onLongPressStart: (details) =>
                  onLongPress?.call(context, details.globalPosition),
              child: ListTile(
                visualDensity: const VisualDensity(vertical: -0.5),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                horizontalTitleGap: 8,
                leading: Builder(
                  builder: (avatarContext) {
                    void showAvatarMenu() {
                      final box = avatarContext.findRenderObject() as RenderBox;
                      onLongPress?.call(
                        context,
                        box.localToGlobal(box.size.center(Offset.zero)),
                      );
                    }

                    return SizedBox(
                      width: Avatar.defaultSize,
                      height: Avatar.defaultSize,
                      child: Stack(
                        children: [
                          if (space != null)
                            Positioned(
                              top: 0,
                              left: 0,
                              child: Avatar(
                                shapeBorder: RoundedSuperellipseBorder(
                                  side: BorderSide(
                                    width: 2,
                                    color:
                                        backgroundColor ??
                                        theme.colorScheme.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppConfig.spaceBorderRadius * 0.75,
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppConfig.borderRadius / 4,
                                ),
                                mxContent: space.avatar,
                                size: Avatar.defaultSize * 0.75,
                                name: wellFormedText(
                                  space.getLocalizedDisplayname(),
                                ),
                                onTap: showAvatarMenu,
                              ),
                            ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Avatar(
                              shapeBorder: space == null
                                  ? room.isSpace
                                        ? RoundedSuperellipseBorder(
                                            side: BorderSide(
                                              width: 1,
                                              color: theme.dividerColor,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              AppConfig.spaceBorderRadius,
                                            ),
                                          )
                                        : null
                                  : RoundedRectangleBorder(
                                      side: BorderSide(
                                        width: 2,
                                        color:
                                            backgroundColor ??
                                            theme.colorScheme.surface,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        Avatar.defaultSize,
                                      ),
                                    ),
                              borderRadius: room.isSpace
                                  ? BorderRadius.circular(
                                      AppConfig.borderRadius / 4,
                                    )
                                  : null,
                              mxContent: room.avatar,
                              size: space != null
                                  ? Avatar.defaultSize * 0.75
                                  : Avatar.defaultSize,
                              name: displayname,
                              presenceUserId: directChatMatrixId,
                              presenceBackgroundColor: backgroundColor,
                              onTap: showAvatarMenu,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                title: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          displayname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: TextStyle(
                            fontWeight: room.hasNewMessages
                                ? FontWeight.w500
                                : null,
                          ),
                        ),
                      ),
                      if (isMuted && constraints.maxWidth >= 48)
                        const Padding(
                          padding: EdgeInsets.only(left: 4.0),
                          child: Icon(
                            Icons.notifications_off_outlined,
                            size: 16,
                          ),
                        ),
                      if (room.isFavourite && constraints.maxWidth >= 48)
                        Padding(
                          padding: EdgeInsets.only(
                            right: hasNotifications ? 4.0 : 0.0,
                          ),
                          child: Icon(
                            Icons.push_pin,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      if (constraints.maxWidth >= 200 &&
                          !room.isSpace &&
                          room.membership != Membership.invite)
                        Padding(
                          padding: const EdgeInsets.only(left: 4.0),
                          child: Text(
                            room.latestEventReceivedTime.localizedTimeShort(
                              context,
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                subtitle: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (constraints.maxWidth >= 160 &&
                          typingText.isEmpty &&
                          ownMessage &&
                          room.lastEvent?.status.isSending == true) ...[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (constraints.maxWidth >= 160)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth / 3,
                          ),
                          child: AnimatedSize(
                            clipBehavior: Clip.hardEdge,
                            duration: PantheonThemes.animationDuration,
                            curve: PantheonThemes.animationCurve,
                            child: typingText.isNotEmpty
                                ? Padding(
                                    padding: const EdgeInsets.only(right: 4.0),
                                    child: Icon(
                                      Icons.edit_outlined,
                                      color: theme.colorScheme.secondary,
                                      size: 16,
                                    ),
                                  )
                                : room.lastEvent?.relationshipType ==
                                      RelationshipTypes.thread
                                ? Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: theme.colorScheme.outline,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppConfig.borderRadius,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8.0,
                                    ),
                                    margin: const EdgeInsets.only(right: 4.0),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.message_outlined,
                                          size: 12,
                                          color: theme.colorScheme.outline,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            L10n.of(context).thread,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: theme.colorScheme.outline,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      Expanded(
                        child:
                            room.isSpace && room.membership == Membership.join
                            ? Text(
                                L10n.of(
                                  context,
                                ).countChats(room.spaceChildren.length),
                                style: TextStyle(
                                  color: theme.colorScheme.outline,
                                ),
                              )
                            : typingText.isNotEmpty
                            ? Text(
                                typingText,
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                ),
                                maxLines: 1,
                                softWrap: false,
                              )
                            : FutureBuilder(
                                key: ValueKey(
                                  '${lastEvent?.eventId}_${lastEvent?.type}_${lastEvent?.redacted}',
                                ),
                                future: needLastEventSender
                                    ? lastEvent.calcLocalizedBody(
                                        MatrixLocals(L10n.of(context)),
                                        hideReply: true,
                                        hideEdit: true,
                                        plaintextBody: true,
                                        removeMarkdown: true,
                                        withSenderNamePrefix:
                                            (!isDirectChat ||
                                            directChatMatrixId !=
                                                room.lastEvent?.senderId),
                                      )
                                    : null,
                                initialData: lastEvent
                                    ?.calcLocalizedBodyFallback(
                                      MatrixLocals(L10n.of(context)),
                                      hideReply: true,
                                      hideEdit: true,
                                      plaintextBody: true,
                                      removeMarkdown: true,
                                      withSenderNamePrefix:
                                          (!isDirectChat ||
                                          directChatMatrixId !=
                                              room.lastEvent?.senderId),
                                    ),
                                builder: (context, snapshot) => Text(
                                  wellFormedText(
                                    room.membership == Membership.invite
                                        ? room
                                                  .getState(
                                                    EventTypes.RoomMember,
                                                    room.client.userID!,
                                                  )
                                                  ?.content
                                                  .tryGet<String>('reason') ??
                                              (isDirectChat
                                                  ? L10n.of(
                                                      context,
                                                    ).newChatRequest
                                                  : L10n.of(
                                                      context,
                                                    ).inviteGroupChat)
                                        : snapshot.data ??
                                              L10n.of(context).noMessagesYet,
                                  ),
                                  softWrap: false,
                                  maxLines: room.notificationCount >= 1 ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: room.hasNewMessages
                                        ? theme.colorScheme.onSurface
                                        : theme.colorScheme.outline,
                                    decoration: room.lastEvent?.redacted == true
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                      ),
                      SizedBox(width: constraints.maxWidth >= 16 ? 8 : 0),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              constraints.maxWidth -
                              (constraints.maxWidth >= 160
                                  ? constraints.maxWidth / 3 + 20
                                  : 0) -
                              (constraints.maxWidth >= 16 ? 8 : 0),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: UnreadBubble(room: room),
                        ),
                      ),
                    ],
                  ),
                ),
                onTap: onTap,
                trailing: onForget == null
                    ? room.membership == Membership.invite
                          ? IconButton(
                              tooltip: L10n.of(context).declineInvitation,
                              icon: const Icon(Icons.delete_forever_outlined),
                              color: theme.colorScheme.error,
                              onPressed: () async {
                                final consent = await showOkCancelAlertDialog(
                                  context: context,
                                  title: L10n.of(context).declineInvitation,
                                  message: L10n.of(context).areYouSure,
                                  okLabel: L10n.of(context).yes,
                                  isDestructive: true,
                                );
                                if (consent != OkCancelResult.ok) return;
                                if (!context.mounted) return;
                                await showFutureLoadingDialog(
                                  context: context,
                                  future: room.declineInvite,
                                );
                              },
                            )
                          : null
                    : IconButton(
                        icon: const Icon(Icons.delete_outlined),
                        onPressed: onForget,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
