// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/space_actions.dart';
import 'package:hermes/pages/chat_list/space_list_item.dart';
import 'package:hermes/utils/localized_exception_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_decline_invite.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_force_read.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:hermes/utils/position_from_build_context.dart';
import 'package:hermes/utils/stream_extension.dart';
import 'package:hermes/widgets/adaptive_dialogs/public_room_dialog.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';

enum SpaceChildAction {
  mute,
  unmute,
  markAsUnread,
  markAsRead,
  details,
  openSpace,
  removeFromSpace,
  leave,
}

class SpaceView extends StatefulWidget {
  final String spaceId;
  final void Function() onBack;
  final void Function() onUnreadChanged;
  final void Function(Room room) onChatTab;
  final void Function(RoomId spaceId) setActiveSpace;
  final String? activeChat;

  const SpaceView({
    required this.spaceId,
    required this.onBack,
    required this.onUnreadChanged,
    required this.onChatTab,
    required this.activeChat,
    required this.setActiveSpace,
    super.key,
  });

  @override
  State<SpaceView> createState() => _SpaceViewState();
}

class _SpaceState {
  List<SpaceRoomsChunk$2> children = [];
  String? nextBatch;
  bool noMoreRooms = false;
  bool isLoading = false;
  bool isExpanded = false;
}

class _SpaceViewState extends State<SpaceView> {
  final Map<String, _SpaceState> _spaceState = {};
  final TextEditingController _filterController = TextEditingController();

  StreamSubscription? _childStateSub;

  @override
  void initState() {
    _loadHierarchy();
    _childStateSub = Matrix.of(context).client.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.rooms?.join?[widget.spaceId]?.timeline?.events?.any(
                (event) => event.type == EventTypes.SpaceChild,
              ) ??
              false,
        )
        .listen((_) => _loadHierarchy());
    super.initState();
  }

  @override
  void dispose() {
    _childStateSub?.cancel();
    _filterController.dispose();
    super.dispose();
  }

  List<TreeSliverNode<SpaceRoomsChunk$2?>> _buildTree(
    String spaceId, [
    Set<String> ancestors = const {},
  ]) {
    final filter = _filterController.text.trim().toLowerCase();
    // Space hierarchies may contain cycles:
    final path = {...ancestors, spaceId};
    return [
      ..._children(spaceId)
          .where((child) => !path.contains(child.roomId))
          .where(
            (child) => (child.name ?? child.canonicalAlias ?? '')
                .toLowerCase()
                .contains(filter),
          )
          .map(
            (child) => TreeSliverNode(
              child,
              expanded: _spaceState[child.roomId]?.isExpanded == true,
              children: child.roomType == 'm.space'
                  ? _buildTree(child.roomId, path)
                  : null,
            ),
          ),
      if (_spaceState[spaceId]?.noMoreRooms != true ||
          _spaceState[spaceId]?.isLoading == true ||
          Matrix.of(context).client
                  .getRoomById(RoomId(spaceId))
                  ?.canChangeStateEvent(EventTypes.SpaceChild) ==
              true)
        TreeSliverNode(null),
    ];
  }

  List<SpaceRoomsChunk$2> _children(String spaceId) {
    final client = Matrix.of(context).client;
    final childrenById = {
      for (final child in _spaceState[spaceId]?.children ?? const [])
        child.roomId: child,
    };
    final space = client.getRoomById(RoomId(spaceId));
    for (final child in space?.spaceChildren ?? const []) {
      final id = child.roomId;
      if (id == null || childrenById.containsKey(id)) continue;
      final joinedRoom = client.getRoomById(RoomId(id));
      if (joinedRoom == null || joinedRoom.membership == Membership.leave) {
        continue;
      }
      childrenById[id] = SpaceRoomsChunk$2(
        guestCanJoin: false,
        numJoinedMembers: 0,
        roomId: id,
        worldReadable: false,
        childrenState: [],
        name: joinedRoom.getLocalizedDisplayname(),
        avatarUrl: joinedRoom.avatar,
        roomType: joinedRoom.isSpace ? 'm.space' : null,
      );
    }
    final roomOrder = {
      for (final (i, room) in client.rooms.indexed)
        if (room.membership != Membership.leave) room.id: i,
    };
    final children = childrenById.values.indexed.toList()
      ..sort(
        (a, b) => (roomOrder[a.$2.roomId] ?? client.rooms.length + a.$1)
            .compareTo(roomOrder[b.$2.roomId] ?? client.rooms.length + b.$1),
      );
    return [for (final (_, child) in children) child];
  }

  Future<void> _loadHierarchy([RoomId? spaceId]) async {
    spaceId ??= RoomId(widget.spaceId);
    final matrix = Matrix.of(context);
    if (spaceId == widget.spaceId) {
      final space = matrix.client.getRoomById(spaceId);
      if (space == null) return;
      if (space.membership != Membership.join) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onBack();
        });
        return;
      }
    }

    final currentSpaceState = _spaceState[spaceId] ??= _SpaceState();

    final cacheKey = 'spaces_history_cache$spaceId';
    List<String>? cachedChildren;
    if (currentSpaceState.children.isEmpty) {
      cachedChildren = matrix.store.getStringList(cacheKey);
      if (cachedChildren != null) {
        try {
          currentSpaceState.children.addAll(
            cachedChildren.map(
              (jsonString) =>
                  SpaceRoomsChunk$2.fromJson(jsonDecode(jsonString)),
            ),
          );
        } catch (e, s) {
          Logs().e('Unable to json decode spaces hierarchy cache!', e, s);
          matrix.store.remove(cacheKey);
        }
      }
    }

    setState(() {
      currentSpaceState.isExpanded = true;
      currentSpaceState.isLoading = true;
    });

    try {
      final hierarchy = await matrix.client.getSpaceHierarchy(
        spaceId,
        suggestedOnly: false,
        maxDepth: 1,
        from: currentSpaceState.nextBatch,
      );
      if (!mounted) return;
      setState(() {
        if (currentSpaceState.nextBatch == null) {
          currentSpaceState.children.clear();
        }
        currentSpaceState.nextBatch = hierarchy.nextBatch;
        if (hierarchy.nextBatch == null) {
          currentSpaceState.noMoreRooms = true;
        }
        currentSpaceState.children.addAll(
          hierarchy.rooms.where((room) => room.roomId != spaceId),
        );
        currentSpaceState.isLoading = false;
      });

      if (currentSpaceState.nextBatch == null || cachedChildren == null) {
        matrix.store.setStringList(
          cacheKey,
          currentSpaceState.children
              .map((child) => jsonEncode(child.toJson()))
              .toList(),
        );
      }
    } catch (e, s) {
      Logs().w('Unable to load hierarchy', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
      setState(() {
        currentSpaceState.isLoading = false;
      });
    }
  }

  void _joinChildRoom(SpaceRoomsChunk$2 item, RoomId spaceId) =>
      showAdaptiveDialog(
        context: context,
        barrierDismissible: true,
        builder: (c) => PublicRoomDialog(
          roomAlias: item.canonicalAlias,
          via: Matrix.of(context).client
              .getRoomById(spaceId)
              ?.spaceChildren
              .firstWhereOrNull((c) => c.roomId == item.roomId)
              ?.via,
          chunk: PublishedRoomsChunk.fromJson(item.toJson()),
        ),
      );

  Future<void> _showSpaceChildEditMenu(
    BuildContext posContext,
    RoomId roomId,
    RoomId spaceId, [
    Offset? globalPosition,
  ]) async {
    final client = Matrix.of(context).client;
    final space = client.getRoomById(spaceId);
    final room = client.getRoomById(roomId);

    final action = await showMenu<SpaceChildAction>(
      context: posContext,
      position: globalPosition != null
          ? posContext.positionAt(globalPosition)
          : posContext.position,
      items: [
        if (room?.isSpace == true)
          PopupMenuItem(
            value: SpaceChildAction.openSpace,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(Icons.arrow_outward_outlined),
                const SizedBox(width: 12),
                Text(L10n.of(context).open),
              ],
            ),
          ),
        if (room != null && room.membership == Membership.join) ...[
          PopupMenuItem(
            value: SpaceChildAction.details,
            child: Row(
              mainAxisSize: .min,
              children: [
                const Icon(Icons.settings_outlined),
                const SizedBox(width: 12),
                Text(
                  room.isSpace
                      ? L10n.of(context).settings
                      : L10n.of(context).chatDetails,
                ),
              ],
            ),
          ),
          if (!room.isSpace)
            PopupMenuItem(
              value: room.pushRuleState == PushRuleState.notify
                  ? SpaceChildAction.mute
                  : SpaceChildAction.unmute,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.pushRuleState == PushRuleState.notify
                        ? Icons.notifications_off_outlined
                        : Icons.notifications_on_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.pushRuleState == PushRuleState.notify
                        ? L10n.of(context).muteChat
                        : L10n.of(context).unmuteChat,
                  ),
                ],
              ),
            ),
          if (!room.isSpace)
            PopupMenuItem(
              value: room.isUnread || room.hasNewMessages
                  ? SpaceChildAction.markAsRead
                  : SpaceChildAction.markAsUnread,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isUnread || room.hasNewMessages
                        ? Icons.done_all
                        : Icons.mark_as_unread_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isUnread || room.hasNewMessages
                        ? L10n.of(context).markAsRead
                        : L10n.of(context).markAsUnread,
                  ),
                ],
              ),
            ),
          PopupMenuItem(
            value: SpaceChildAction.leave,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  Icons.delete_outlined,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).leave,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (space?.canChangeStateEvent(EventTypes.SpaceChild) == true)
          PopupMenuItem(
            value: SpaceChildAction.removeFromSpace,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  Icons.remove_circle_outline_outlined,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).removeFromSpace,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (action == null) return;
    if (!mounted) return;
    switch (action) {
      case SpaceChildAction.openSpace:
        widget.setActiveSpace(room!.id);
        return;
      case SpaceChildAction.details:
        await room!.postLoad();
        if (!mounted) return;
        context.push('/rooms/$roomId/details');
        return;
      case SpaceChildAction.removeFromSpace:
        if (space == null) return;
        final consent = await showOkCancelAlertDialog(
          context: context,
          title: L10n.of(context).removeFromSpace,
          message: L10n.of(context).removeFromSpaceDescription,
        );
        if (consent != OkCancelResult.ok) return;
        if (!mounted) return;
        final result = await showFutureLoadingDialog(
          context: context,
          future: () => space.removeSpaceChild(RoomId(roomId)),
        );
        if (result.isError) return;
        if (!mounted) return;
        _spaceState[spaceId]
          ?..nextBatch = null
          ..noMoreRooms = false;
        _loadHierarchy(spaceId);
        return;
      case SpaceChildAction.mute:
        await showFutureLoadingDialog(
          context: context,
          future: () => room!.setPushRuleState(PushRuleState.mentionsOnly),
        );
      case SpaceChildAction.unmute:
        await showFutureLoadingDialog(
          context: context,
          future: () => room!.setPushRuleState(PushRuleState.notify),
        );
      case SpaceChildAction.markAsUnread:
        await showFutureLoadingDialog(
          context: context,
          future: () => room!.markUnread(true),
        );
      case SpaceChildAction.markAsRead:
        final result = await showFutureLoadingDialog(
          context: context,
          future: room!.forceMarkRead,
        );
        if (result.asValue?.value == true && mounted) {
          setState(() {});
          widget.onUnreadChanged();
          unawaited(
            clearReadNotifications(
              client: room.client,
              openedRoomId: room.id,
              flutterLocalNotificationsPlugin:
                  FlutterLocalNotificationsPlugin(),
            ),
          );
        }
      case SpaceChildAction.leave:
        await showFutureLoadingDialog(
          context: context,
          future: room!.membership == Membership.invite
              ? room.declineInvite
              : room.leave,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final room = Matrix.of(context).client.getRoomById(RoomId(widget.spaceId));
    final displayname =
        room?.getLocalizedDisplayname() ?? L10n.of(context).nothingFound;
    const avatarSize = Avatar.defaultSize / 2;
    final isAdmin = room?.canChangeStateEvent(EventTypes.SpaceChild) == true;
    return Scaffold(
      body: room == null
          ? const Center(child: Icon(Icons.search_outlined, size: 80))
          : StreamBuilder(
              stream: room.client.onSync.stream
                  .where((s) => s.hasRoomUpdate)
                  .rateLimit(const Duration(seconds: 1)),
              builder: (context, snapshot) {
                return CustomScrollView(
                  slivers: [
                    SliverAppBar(
                      toolbarHeight: 72,
                      floating: true,
                      scrolledUnderElevation: 0,
                      backgroundColor: Colors.transparent,
                      automaticallyImplyLeading: false,
                      title: TextField(
                        controller: _filterController,
                        onChanged: (_) => setState(() {}),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: theme.colorScheme.secondaryContainer,
                          border: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          contentPadding: EdgeInsets.zero,
                          hintText: L10n.of(context).search,
                          hintStyle: TextStyle(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.normal,
                          ),
                          floatingLabelBehavior: FloatingLabelBehavior.never,
                          prefixIcon: IconButton(
                            onPressed: () {},
                            icon: Icon(
                              Icons.search_outlined,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                          suffixIcon: PopupMenuButton<SpaceActions>(
                            icon: Avatar(
                              size: avatarSize,
                              mxContent: room.avatar,
                              name: displayname,
                              shapeBorder: RoundedSuperellipseBorder(
                                side: BorderSide(
                                  width: 1,
                                  color: theme.dividerColor,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppConfig.spaceBorderRadius,
                                ),
                              ),
                              borderRadius: BorderRadius.circular(
                                AppConfig.spaceBorderRadius,
                              ),
                            ),
                            useRootNavigator: true,
                            onSelected: (action) => performSpaceAction(
                              context,
                              room,
                              action,
                              onLeave: widget.onBack,
                            ),
                            itemBuilder: (context) =>
                                spaceActionMenuItems(context, room),
                          ),
                        ),
                      ),
                    ),
                    TreeSliver<SpaceRoomsChunk$2?>(
                      tree: _buildTree(widget.spaceId),
                      treeNodeBuilder: (context, node, _) {
                        final item = node.content as SpaceRoomsChunk$2?;
                        final spaceId = RoomId(
                          (node.parent?.content as SpaceRoomsChunk$2?)
                                  ?.roomId ??
                              widget.spaceId,
                        );
                        if (item == null) {
                          final isLoading =
                              _spaceState[spaceId]?.isLoading == true;
                          if (_spaceState[spaceId]?.noMoreRooms != true) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12.0,
                                vertical: 2.0,
                              ),
                              child: TextButton(
                                onPressed: isLoading
                                    ? null
                                    : () => _loadHierarchy(spaceId),
                                child: isLoading
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child:
                                            CircularProgressIndicator.adaptive(),
                                      )
                                    : Text(L10n.of(context).loadMore),
                              ),
                            );
                          }
                          return Padding(
                            padding: EdgeInsets.only(
                              left: 8.0 * (node.depth ?? 0),
                            ),
                            child: ListTile(
                              minTileHeight: 40,
                              leading: Icon(Icons.add),
                              title: Text(
                                L10n.of(context).add,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              onTap: () => context.go(
                                '/rooms/newgroup?space_id=$spaceId',
                              ),
                            ),
                          );
                        }

                        var joinedRoom = room.client.getRoomById(
                          RoomId(item.roomId),
                        );
                        if (joinedRoom?.membership == .leave) joinedRoom = null;
                        final isSpace = item.roomType == 'm.space';
                        return Padding(
                          padding: EdgeInsets.only(
                            left: 8.0 * (node.depth ?? 0),
                          ),
                          child: SpaceListItem(
                            onTap: () async {
                              if (isSpace) {
                                if (node.isExpanded) {
                                  setState(() {
                                    _spaceState[item.roomId]?.isExpanded =
                                        false;
                                  });
                                } else {
                                  if (_spaceState[item.roomId] == null) {
                                    await _loadHierarchy(RoomId(item.roomId));
                                  }
                                  setState(() {
                                    _spaceState[item.roomId]?.isExpanded = true;
                                  });
                                }
                              } else {
                                if (joinedRoom != null) {
                                  widget.onChatTab(joinedRoom);
                                } else {
                                  _joinChildRoom(item, spaceId);
                                }
                              }
                            },
                            onLongPress: (context, [globalPosition]) =>
                                joinedRoom == null
                                ? _joinChildRoom(item, spaceId)
                                : _showSpaceChildEditMenu(
                                    context,
                                    RoomId(item.roomId),
                                    spaceId,
                                    globalPosition,
                                  ),
                            joinedRoom: joinedRoom,
                            activeChat: widget.activeChat,
                            item: item,
                            isAdmin: isAdmin,
                            trailing: isSpace
                                ? AnimatedRotation(
                                    duration: PantheonThemes.animationDuration,
                                    curve: PantheonThemes.animationCurve,
                                    turns: node.isExpanded ? 0.25 : 0,
                                    child: Icon(Icons.chevron_right),
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                    const SliverPadding(padding: EdgeInsets.only(top: 32)),
                  ],
                );
              },
            ),
    );
  }
}
