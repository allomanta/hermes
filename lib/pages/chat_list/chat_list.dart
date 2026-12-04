// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:async/async.dart';
import 'package:collection/collection.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/chat_list_view.dart';
import 'package:hermes/utils/android_incoming_shares.dart';
import 'package:hermes/utils/android_share_shortcuts.dart';
import 'package:hermes/utils/error_reporter.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_decline_invite.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_force_read.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/show_scaffold_dialog.dart';
import 'package:hermes/utils/show_update_snackbar.dart';
import 'package:hermes/utils/stream_extension.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/share_scaffold_dialog.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../../utils/account_bundles.dart';
import '../../config/setting_keys.dart';
import '../../utils/url_launcher.dart';
import '../../widgets/matrix.dart';

enum ActiveFilter { allChats, unread, groups, messages, tag }

class ChatList extends StatefulWidget {
  final String? activeChat;
  final String? activeSpace;

  const ChatList({super.key, required this.activeChat, this.activeSpace});

  @override
  ChatListController createState() => ChatListController();
}

class ChatListController extends State<ChatList>
    with TickerProviderStateMixin, RouteAware, WidgetsBindingObserver {
  StreamSubscription? _intentDataStreamSubscription;

  StreamSubscription? _intentFileStreamSubscription;
  bool _receivingShareIntents = false;
  StreamSubscription<void>? _androidShareSubscription;
  bool _drainingShares = false;
  bool _shareRefreshRequested = false;
  (String, Object)? _activeShareClaim;
  final _shareDisposed = Completer<void>();
  ModalRoute<dynamic>? _incomingShareRoute;
  StreamSubscription<bool>? _directShareShortcutSubscription;
  List<Client> _directShareShortcutClients = [];

  StreamSubscription? _callEventSubscription;

  late ActiveFilter activeFilter;
  String? activeTag;

  String? _activeSpaceId;

  String? get activeSpaceId => _activeSpaceId;

  bool get hasUnreadChats => Matrix.of(
    context,
  ).client.rooms.any((room) => !room.isSpace && room.isUnreadOrInvited);

  void showAllChats() => setState(() {
    activeFilter = ActiveFilter.allChats;
    _activeSpaceId = null;
    Matrix.of(context).activeSpaceId = null;
  });

  void showUnreadChats() => setState(() {
    activeFilter = ActiveFilter.unread;
    _activeSpaceId = null;
    Matrix.of(context).activeSpaceId = null;
  });

  void refreshUnreadChats() {
    if (!mounted) return;
    setState(() {
      if (activeFilter == ActiveFilter.unread && !hasUnreadChats) {
        activeFilter = ActiveFilter.allChats;
      }
    });
  }

  Future<void> setActiveSpace(String spaceId) async {
    await Matrix.of(context).client.getRoomById(spaceId)!.postLoad();
    if (!mounted) return;
    if (!PantheonThemes.isColumnMode(context) &&
        !AppSettings.displayNavigationRail.value) {
      await AppSettings.displayNavigationRail.setItem(true);
    }

    setState(() {
      _activeSpaceId = spaceId;
      Matrix.of(context).activeSpaceId = spaceId;
    });
  }

  void clearActiveSpace() => setState(() {
    _activeSpaceId = null;
    Matrix.of(context).activeSpaceId = null;
  });

  Future<void> _onCallEvent(CallEvent? event) async {
    switch (event) {
      case CallEventActionCallAccept():
        _joinCallWith(event.callKitParams);
        break;
      case CallEventActionCallEnded():
        final roomId = event.callKitParams.extra?.tryGet<String>('roomId');
        if (roomId != null &&
            Matrix.of(context).activeCallRoomId.value == roomId) {
          Matrix.of(context).activeCallRoomId.value = null;
        }
        break;
      case CallEventActionCallIncoming() || CallEventActionCallStart()
          when PlatformInfos.isIOS:
        // To have audio session correctly configured on iOS:
        lk.AudioManager.instance.setEngineAvailability(.none);
        break;
      case CallEventActionCallToggleAudioSession() when PlatformInfos.isIOS:
        // To have audio session correctly configured on iOS:
        await lk.AudioManager.instance.setEngineAvailability(
          event.isActive ? .defaultAvailability : .none,
        );
        break;
      default:
        break;
    }
  }

  Future<void> onChatTap(Room room) async {
    if (room.membership == Membership.leave) {
      context.go('/rooms/archive/${room.id}');
      return;
    }

    if (room.membership == .join && room.isSpace) {
      setActiveSpace(room.id);
      return;
    }

    context.go('/rooms/${room.id}');
  }

  bool Function(Room) getRoomFilterByActiveFilter(ActiveFilter activeFilter) {
    switch (activeFilter) {
      case ActiveFilter.allChats:
        return (room) => true;
      case ActiveFilter.messages:
        return (room) => !room.isSpace && room.isDirectChat;
      case ActiveFilter.groups:
        return (room) => !room.isSpace && !room.isDirectChat;
      case ActiveFilter.unread:
        return (room) => !room.isSpace && room.isUnreadOrInvited;
      case ActiveFilter.tag:
        return (room) => room.tags.keys.contains(activeTag);
    }
  }

  List<Room> get filteredRooms => Matrix.of(context).client.rooms
      .where((room) => room.membership != Membership.leave)
      .where(getRoomFilterByActiveFilter(activeFilter))
      .toList();

  bool isSearchMode = false;
  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();

  void onSearchEnter(String text) {
    if (text.isEmpty) {
      cancelSearch(unfocus: false);
      return;
    }

    setState(() {
      isSearchMode = true;
    });
  }

  void cancelSearch({bool unfocus = true}) {
    setState(() {
      searchController.clear();
      isSearchMode = false;
    });
    if (unfocus) searchFocusNode.unfocus();
  }

  final ScrollController scrollController = ScrollController();
  final ValueNotifier<bool> scrolledToTop = ValueNotifier(true);

  final StreamController<Client> _clientStream = StreamController.broadcast();

  Stream<Client> get clientStream => _clientStream.stream;

  void addAccountAction() => context.go('/rooms/settings/account');

  void _onScroll() {
    final newScrolledToTop = scrollController.position.pixels <= 0;
    if (newScrolledToTop != scrolledToTop.value) {
      scrolledToTop.value = newScrolledToTop;
    }
  }

  Future<void> editSpace(BuildContext context, String spaceId) async {
    await Matrix.of(context).client.getRoomById(spaceId)!.postLoad();
    if (!context.mounted) return;
    context.push('/rooms/$spaceId/details');
  }

  // Needs to match GroupsSpacesEntry for 'separate group' checking.
  List<Room> get spaces =>
      Matrix.of(context).client.rooms.where((r) => r.isSpace).toList();

  String? get activeChat =>
      PantheonThemes.isColumnMode(context) ? widget.activeChat : null;

  Future<void> _processIncomingSharedMedia(List<SharedMediaFile> files) async {
    if (!mounted) return;
    final sharedFiles = files
        .where(
          (file) =>
              !file.path.startsWith(AppConfig.deepLinkPrefix) &&
              Uri.tryParse(file.path)?.scheme != 'matrix',
        )
        .toList();
    if (sharedFiles.isEmpty) return;
    try {
      await ReceiveSharingIntent.instance.reset();
    } catch (e, s) {
      Logs().w('Unable to reset received share intent', e, s);
    }
    if (!mounted) return;
    await handleIncomingSharedMedia(sharedFiles);
  }

  Future<bool> handleIncomingSharedMedia(
    List<SharedMediaFile> files, {
    ({String clientName, String roomId})? target,
  }) async {
    if (files.isEmpty || !mounted) return false;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;
    final router = GoRouter.of(context);
    final shareItems = files.map((file) {
      if ({SharedMediaType.text, SharedMediaType.url}.contains(file.type)) {
        return TextShareItem(file.path);
      }
      return FileShareItem(
        XFile(file.path.replaceFirst('file://', ''), mimeType: file.mimeType),
      );
    }).toList();

    if (target != null) {
      final client = Matrix.of(context).widget.clients.firstWhereOrNull(
        (client) => client.clientName == target.clientName && client.isLogged(),
      );
      if (client != null) {
        try {
          await client.roomsLoading?.timeout(const Duration(seconds: 10));
        } catch (e, s) {
          Logs().w('Unable to load Direct Share account', e, s);
        }
      }
      if (!mounted) return false;
      final room = client?.isLogged() != true
          ? null
          : client!.getRoomById(target.roomId);
      if (room != null &&
          room.membership == Membership.join &&
          !room.isSpace &&
          room.canSendDefaultMessages) {
        final previous = _incomingShareRoute;
        if (previous?.isActive == true) {
          Navigator.of(context, rootNavigator: true).removeRoute(previous!);
        }
        router.go(
          Uri(
            path: '/rooms/${room.id}',
            queryParameters: {'client': client!.clientName},
          ).toString(),
          extra: shareItems,
        );
        return true;
      }
    }

    final previous = _incomingShareRoute;
    if (previous?.isActive == true) {
      Navigator.of(context, rootNavigator: true).removeRoute(previous!);
    }
    _incomingShareRoute = null;
    ModalRoute<dynamic>? current;
    final shown = Completer<void>();
    unawaited(
      showScaffoldDialog<void>(
        context: context,
        builder: (dialogContext) {
          current = ModalRoute.of(dialogContext);
          _incomingShareRoute = current;
          if (!shown.isCompleted) shown.complete();
          return ShareScaffoldDialog(items: shareItems);
        },
      ).whenComplete(() {
        if (identical(_incomingShareRoute, current)) {
          _incomingShareRoute = null;
        }
      }),
    );
    await Future.any([shown.future, _shareDisposed.future]);
    return mounted && shown.isCompleted;
  }

  Future<void> _drainAndroidShares() async {
    if (!mounted ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return;
    }
    if (_drainingShares) {
      _shareRefreshRequested = true;
      return;
    }
    _drainingShares = true;
    _shareRefreshRequested = false;
    try {
      final shares = await AndroidIncomingShares.getPending();
      for (final share in shares) {
        if (!mounted) break;
        final lease = AndroidIncomingShares.claim(share.id);
        if (lease == null) continue;
        _activeShareClaim = (share.id, lease);
        try {
          final handled =
              share.error != null ||
              await handleIncomingSharedMedia(
                share.files,
                target: share.target,
              );
          if (share.error != null && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(L10n.of(context).oopsSomethingWentWrong)),
            );
            Logs().w('Unable to read Android share: ${share.error}');
          }
          if (handled && mounted) {
            await AndroidIncomingShares.complete(share.id, lease);
            await WidgetsBinding.instance.endOfFrame;
          }
        } finally {
          AndroidIncomingShares.release(share.id, lease);
          if (_activeShareClaim?.$2 == lease) _activeShareClaim = null;
        }
      }
    } catch (e, s) {
      Logs().w('Unable to receive Android share', e, s);
    } finally {
      _drainingShares = false;
      if (mounted && _shareRefreshRequested) unawaited(_drainAndroidShares());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && PlatformInfos.isAndroid) {
      unawaited(_drainAndroidShares());
    }
  }

  void _initReceiveSharingIntent() {
    if (!PlatformInfos.isMobile) return;

    if (PlatformInfos.isAndroid) {
      _androidShareSubscription = AndroidIncomingShares.changes.listen(
        (_) => unawaited(_drainAndroidShares()),
      );
      unawaited(_drainAndroidShares());
    } else {
      // For sharing images coming from outside the app while the app is in the memory
      _intentFileStreamSubscription = ReceiveSharingIntent.instance
          .getMediaStream()
          .listen(_processIncomingSharedMedia, onError: print);

      // For sharing images coming from outside the app while the app is closed
      ReceiveSharingIntent.instance.getInitialMedia().then(
        _processIncomingSharedMedia,
      );
    }

    if (PlatformInfos.isAndroid) {
      final shortcuts = FlutterShortcuts();
      shortcuts.initialize().then(
        (_) => shortcuts.listenAction((action) {
          if (!mounted) return;
          UrlLauncher(context, action).launchUrl();
        }),
      );
    }
  }

  void _joinCallWith(CallKitParams params) {
    final roomId = params.extra?.tryGet<String>('roomId');
    final clientName = params.extra?.tryGet<String>('clientName');
    if (roomId != null) {
      context.go('/rooms/$roomId?client=$clientName&action=call');
    }
  }

  void _setupDirectShareShortcuts() {
    if (!PlatformInfos.isAndroid || !mounted) return;
    final clients = Matrix.of(context).widget.clients;
    if (const ListEquality<Client>().equals(
      _directShareShortcutClients,
      clients,
    )) {
      return;
    }
    _directShareShortcutSubscription?.cancel();
    _directShareShortcutClients = List.of(clients);
    unawaited(
      AndroidShareShortcuts.schedulePublish(
        clients,
        MatrixLocals(L10n.of(context)),
      ),
    );
    _directShareShortcutSubscription =
        StreamGroup.merge(
          clients.map(
            (client) => client.onSync.stream.where(
              (update) =>
                  AndroidShareShortcuts.affectsShortcuts(client, update),
            ),
          ),
        ).rateLimit(const Duration(seconds: 10)).listen((_) {
          if (!mounted) return;
          unawaited(
            AndroidShareShortcuts.schedulePublish(
              clients,
              MatrixLocals(L10n.of(context)),
            ),
          );
        });
  }

  StreamSubscription? _onRoomTagUpdate;
  StreamSubscription? _onUnreadUpdate;

  void _listenForUnreadUpdates(Client client) {
    _onUnreadUpdate?.cancel();
    _onUnreadUpdate = client.onSync.stream
        .where((sync) => sync.hasRoomUpdate)
        .listen((_) {
          if (activeFilter == ActiveFilter.unread && !hasUnreadChats) {
            refreshUnreadChats();
          }
        });
  }

  @override
  void didUpdateWidget(covariant ChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeSpace != null &&
        widget.activeSpace != oldWidget.activeSpace) {
      setActiveSpace(widget.activeSpace!);
    }
  }

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    _activeSpaceId = widget.activeSpace;

    scrollController.addListener(_onScroll);
    _waitForFirstSync();
    if (PlatformInfos.isMobile) {
      _callEventSubscription = FlutterCallkitIncoming.onEvent.listen(
        _onCallEvent,
      );
      // To have audio session correctly configured on iOS:
      lk.AudioManager.instance.setAudioSessionManagementMode(
        lk.AudioSessionManagementMode.externalCallSystem,
      );
      FlutterCallkitIncoming.activeCalls().then((calls) {
        final params = calls.firstOrNull;
        if (params == null) return;
        _joinCallWith(params);
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.activeSpace != null) {
        setActiveSpace(widget.activeSpace!);
      }
      if (mounted) {
        Matrix.of(context).backgroundPush?.setupPush(context);
        UpdateNotifier.showUpdateDialog(context);
        UpdateNotifier.showUpdateAvailableBanner(context);
      }

      // Workaround for system UI overlay style not applied on app start
      SystemChrome.setSystemUIOverlayStyle(
        Theme.of(context).appBarTheme.systemOverlayStyle!,
      );
    });

    _updateRoomTags();
    _onRoomTagUpdate = Matrix.of(context).client.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.rooms?.join?.values.any(
                (roomUpdate) =>
                    roomUpdate.accountData?.any(
                      (accountData) => accountData.type == 'm.tag',
                    ) ??
                    false,
              ) ??
              false,
        )
        .listen(_updateRoomTags);

    if (roomTags.containsKey(AppSettings.chatFilter.value)) {
      activeFilter = ActiveFilter.tag;
      activeTag = AppSettings.chatFilter.value;
    } else {
      activeFilter =
          ActiveFilter.values.singleWhereOrNull(
            (filter) => AppSettings.chatFilter.value == filter.name,
          ) ??
          ActiveFilter.allChats;
    }
    if (activeFilter == ActiveFilter.unread && !hasUnreadChats) {
      activeFilter = ActiveFilter.allChats;
    }
    _listenForUnreadUpdates(Matrix.of(context).client);

    _processPushHelperCrashReport();

    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_receivingShareIntents) {
      _receivingShareIntents = true;
      _initReceiveSharingIntent();
    }
    Matrix.of(context).activeSpaceId = _activeSpaceId;
    _setupDirectShareShortcuts();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shareDisposed.complete();
    _androidShareSubscription?.cancel();
    final claim = _activeShareClaim;
    if (claim != null) {
      AndroidIncomingShares.release(claim.$1, claim.$2, notify: true);
    }
    _intentDataStreamSubscription?.cancel();
    _intentFileStreamSubscription?.cancel();
    _callEventSubscription?.cancel();
    _directShareShortcutSubscription?.cancel();
    _onRoomTagUpdate?.cancel();
    _onUnreadUpdate?.cancel();
    scrollController.removeListener(_onScroll);
    searchController.dispose();
    searchFocusNode.dispose();
    scrollController.dispose();
    scrolledToTop.dispose();
    _clientStream.close();
    super.dispose();
  }

  void _processPushHelperCrashReport() {
    if (AppSettings.autoSendErrorReports.value != true) return;
    final store = Matrix.of(context).store;
    final report = store.getStringList(AppConfig.pushHelperCrashReportKey);
    if (report == null) return;
    store.remove(AppConfig.pushHelperCrashReportKey);
    ErrorReporter(
      context,
      'Push Helper has been crashed',
    ).onErrorCallback(report.first, StackTrace.fromString(report.last));
  }

  Future<void> chatContextAction(
    Room room,
    BuildContext posContext,
    Offset globalPosition, [
    Room? space,
  ]) async {
    final overlay =
        Overlay.of(posContext).context.findRenderObject() as RenderBox;
    final menuPosition = overlay.globalToLocal(globalPosition);
    final position = RelativeRect.fromRect(
      menuPosition & Size.zero,
      Offset.zero & overlay.size,
    );

    final spacesWithPowerLevels = room.client.rooms
        .where(
          (space) =>
              space.isSpace &&
              space.id != room.id &&
              space.canChangeStateEvent(EventTypes.SpaceChild) &&
              !space.spaceChildren.any((c) => c.roomId == room.id),
        )
        .toList();

    var action = await showMenu<ChatContextAction>(
      context: posContext,
      position: position,
      items: [
        if (space != null)
          PopupMenuItem(
            value: ChatContextAction.goToSpace,
            child: Row(
              mainAxisSize: .min,
              children: [
                Avatar(
                  mxContent: space.avatar,
                  size: Avatar.defaultSize / 2,
                  name: space.getLocalizedDisplayname(),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    L10n.of(context).goToSpace(space.getLocalizedDisplayname()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (room.membership == Membership.join) ...[
          PopupMenuItem(
            value: ChatContextAction.mute,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  room.pushRuleState == PushRuleState.notify
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_off,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    room.pushRuleState == PushRuleState.notify
                        ? L10n.of(context).muteChat
                        : L10n.of(context).unmuteChat,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: room.isUnread || room.hasNewMessages
                ? ChatContextAction.markRead
                : ChatContextAction.markUnread,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  room.isUnread || room.hasNewMessages
                      ? Icons.done_all
                      : Icons.mark_as_unread_outlined,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    room.isUnread || room.hasNewMessages
                        ? L10n.of(context).markAsRead
                        : L10n.of(context).markAsUnread,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (!room.isLowPriority)
            PopupMenuItem(
              value: ChatContextAction.favorite,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isFavourite ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      room.isFavourite
                          ? L10n.of(context).unpin
                          : L10n.of(context).pin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
        PopupMenuItem(
          value: ChatContextAction.leave,
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(
                Icons.delete_outlined,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  room.membership == Membership.invite
                      ? L10n.of(context).delete
                      : L10n.of(context).leave,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (room.membership == Membership.invite)
          PopupMenuItem(
            value: ChatContextAction.block,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  Icons.block_outlined,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    L10n.of(context).block,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (room.membership == Membership.join)
          PopupMenuItem(
            value: ChatContextAction.showMore,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(Icons.adaptive.more_outlined),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    L10n.of(context).more,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (!posContext.mounted || !mounted) return;
    if (action == ChatContextAction.showMore) {
      action = await showMenu<ChatContextAction>(
        context: posContext,
        position: position,
        items: [
          if (!room.isFavourite)
            PopupMenuItem(
              value: ChatContextAction.lowPriority,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isLowPriority
                        ? Icons.low_priority
                        : Icons.low_priority_outlined,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      room.isLowPriority
                          ? L10n.of(context).unsetLowPriority
                          : L10n.of(context).setLowPriority,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          if (activeTag == null)
            PopupMenuItem(
              value: ChatContextAction.addTag,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.bookmark_add_outlined),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      L10n.of(context).addTag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          else
            PopupMenuItem(
              value: ChatContextAction.removeTag,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.bookmark_remove_outlined),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      L10n.of(context).removeTag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          if (spacesWithPowerLevels.isNotEmpty)
            PopupMenuItem(
              value: ChatContextAction.addToSpace,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.group_work_outlined),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      L10n.of(context).addToSpace,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    if (action == null) return;
    if (!mounted) return;

    switch (action) {
      case ChatContextAction.goToSpace:
        setActiveSpace(space!.id);
        return;
      case ChatContextAction.favorite:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setFavourite(!room.isFavourite),
        );
        return;
      case ChatContextAction.markUnread:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.markUnread(true),
        );
        return;
      case ChatContextAction.markRead:
        final result = await showFutureLoadingDialog(
          context: context,
          future: room.forceMarkRead,
        );
        if (result.asValue?.value == true && mounted) {
          refreshUnreadChats();
          unawaited(
            clearReadNotifications(
              client: room.client,
              openedRoomId: room.id,
              flutterLocalNotificationsPlugin:
                  FlutterLocalNotificationsPlugin(),
            ),
          );
        }
        return;
      case ChatContextAction.mute:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setPushRuleState(
            room.pushRuleState == PushRuleState.notify
                ? PushRuleState.mentionsOnly
                : PushRuleState.notify,
          ),
        );
        return;
      case ChatContextAction.block:
        final inviteEvent = await room.requestUser(room.client.userID!);
        if (!mounted) return;
        context.go(
          '/rooms/settings/security/ignorelist',
          extra: inviteEvent?.senderId,
        );
      case ChatContextAction.leave:
        final confirmed = await showOkCancelAlertDialog(
          context: context,
          title: L10n.of(context).areYouSure,
          message: L10n.of(context).archiveRoomDescription,
          okLabel: L10n.of(context).leave,
          cancelLabel: L10n.of(context).cancel,
          isDestructive: true,
        );
        if (confirmed == OkCancelResult.cancel) return;
        if (!mounted) return;

        await showFutureLoadingDialog(
          context: context,
          future: room.membership == Membership.invite
              ? room.declineInvite
              : room.leave,
        );

        return;
      case ChatContextAction.addToSpace:
        final space = await showModalActionPopup(
          context: context,
          title: L10n.of(context).space,
          cancelLabel: L10n.of(context).cancel,
          actions: spacesWithPowerLevels
              .map(
                (space) => AdaptiveModalAction(
                  value: space,
                  label: space.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  ),
                ),
              )
              .toList(),
        );
        if (space == null) return;
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => space.setSpaceChild(room.id),
        );
      case ChatContextAction.lowPriority:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setLowPriority(!room.isLowPriority),
        );
        return;
      case ChatContextAction.addTag:
        final existingTags = List.of(roomTags.keys);
        existingTags.removeWhere(room.tags.containsKey);
        String? tag;
        if (existingTags.isNotEmpty) {
          tag = await showModalActionPopup<String?>(
            context: context,
            actions: [
              ...existingTags.map((tag) {
                final displayTag = tag.replaceFirst('u.', '');
                return AdaptiveModalAction(
                  label: displayTag,
                  value: displayTag,
                );
              }),
              AdaptiveModalAction(
                label: L10n.of(context).createNewTag,
                value: null,
              ),
            ],
          );
          if (!mounted) return;
        }
        tag ??= await showTextInputDialog(
          context: context,
          title: L10n.of(context).addTag,
          hintText: L10n.of(context).tagName,
        );
        final newTag = tag;
        if (!mounted) return;
        if (newTag == null) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => room.addTag('u.$newTag'),
        );
        return;
      case ChatContextAction.removeTag:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.removeTag(activeTag!),
        );
        return;
      case ChatContextAction.showMore:
        throw ('Should not be handled!');
    }
  }

  Map<String, int> roomTags = {};

  void _updateRoomTags([_]) {
    roomTags.clear();
    for (final room in Matrix.of(context).client.rooms) {
      for (final tag in room.tags.keys) {
        if (tag.startsWith('u.')) roomTags[tag] = (roomTags[tag] ?? 0) + 1;
      }
    }
    setState(() {
      if (activeTag != null && !roomTags.keys.contains(activeTag)) {
        activeTag = null;
        activeFilter = ActiveFilter.allChats;
      }
    });
  }

  Future<void> setStatus() async {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final currentPresence = await client.fetchCurrentPresence(client.userID!);
    if (!mounted) return;
    final input = await showTextInputDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.setStatus,
      message: l10n.leaveEmptyToClearStatus,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
      hintText: l10n.statusExampleMessage,
      maxLines: 6,
      minLines: 1,
      maxLength: 255,
      initialText: currentPresence.statusMsg,
    );
    if (input == null) return;
    if (!mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => client.setPresence(
        client.userID!,
        PresenceType.online,
        statusMsg: input,
      ),
    );
  }

  bool waitForFirstSync = false;

  Future<void> _waitForFirstSync() async {
    final router = GoRouter.of(context);
    final client = Matrix.of(context).client;
    await client.roomsLoading;
    await client.accountDataLoading;
    await client.userDeviceKeysLoading;
    if (client.prevBatch == null) {
      await client.onSyncStatus.stream.firstWhere(
        (status) => status.status == SyncStatus.finished,
      );

      if (!mounted) return;
      setState(() {
        waitForFirstSync = true;
      });
    }
    if (!mounted) return;
    setState(() {
      waitForFirstSync = true;
    });

    if (client.userDeviceKeys[client.userID!]?.deviceKeys.values.any(
          (device) => !device.verified && !device.blocked,
        ) ??
        false) {
      late final ScaffoldFeatureController controller;
      final theme = Theme.of(context);
      controller = ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 15),
          showCloseIcon: true,
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            L10n.of(context).oneOfYourDevicesIsNotVerified,
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          action: SnackBarAction(
            onPressed: () {
              controller.close();
              router.go('/rooms/settings/devices');
            },
            textColor: theme.colorScheme.onErrorContainer,
            label: L10n.of(context).settings,
          ),
        ),
      );
    }
  }

  void setActiveClient(Client client) {
    context.go('/rooms');
    setState(() {
      activeFilter = ActiveFilter.allChats;
      _activeSpaceId = null;
      Matrix.of(context).setActiveClient(client);
    });
    _listenForUnreadUpdates(client);
    _clientStream.add(client);
    _directShareShortcutClients = [];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _setupDirectShareShortcuts();
    });
  }

  void setActiveBundle(String bundle) {
    context.go('/rooms');
    setState(() {
      _activeSpaceId = null;
      Matrix.of(context).activeBundle = bundle;
      if (!Matrix.of(
        context,
      ).currentBundle!.any((client) => client == Matrix.of(context).client)) {
        Matrix.of(
          context,
        ).setActiveClient(Matrix.of(context).currentBundle!.first);
      }
    });
    _listenForUnreadUpdates(Matrix.of(context).client);
  }

  Future<void> editBundlesForAccount(
    String? userId,
    String? activeBundle,
  ) async {
    final l10n = L10n.of(context);
    final client = Matrix.of(
      context,
    ).widget.clients[Matrix.of(context).getClientIndexByMatrixId(userId!)];
    final action = await showModalActionPopup<EditBundleAction>(
      context: context,
      title: L10n.of(context).editBundlesForAccount,
      cancelLabel: L10n.of(context).cancel,
      actions: [
        AdaptiveModalAction(
          value: EditBundleAction.addToBundle,
          label: L10n.of(context).addToBundle,
        ),
        if (activeBundle != client.userID)
          AdaptiveModalAction(
            value: EditBundleAction.removeFromBundle,
            label: L10n.of(context).removeFromBundle,
          ),
      ],
    );
    if (action == null) return;
    switch (action) {
      case EditBundleAction.addToBundle:
        if (!mounted) return;
        final bundle = await showTextInputDialog(
          context: context,
          title: l10n.bundleName,
          hintText: l10n.bundleName,
        );
        if (bundle == null || bundle.isEmpty || bundle.isEmpty) return;
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => client.setAccountBundle(bundle),
        );
        break;
      case EditBundleAction.removeFromBundle:
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => client.removeFromAccountBundle(activeBundle!),
        );
    }
  }

  bool get displayBundles =>
      Matrix.of(context).hasComplexBundles &&
      Matrix.of(context).accountBundles.keys.length > 1;

  String? get secureActiveBundle {
    if (Matrix.of(context).activeBundle == null ||
        !Matrix.of(
          context,
        ).accountBundles.keys.contains(Matrix.of(context).activeBundle)) {
      return Matrix.of(context).accountBundles.keys.first;
    }
    return Matrix.of(context).activeBundle;
  }

  void resetActiveBundle() {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      setState(() {
        Matrix.of(context).activeBundle = null;
      });
    });
  }

  @override
  Widget build(BuildContext context) => ChatListView(this);

  Future<void> dehydrate() => Matrix.of(context).dehydrateAction(context);
}

enum EditBundleAction { addToBundle, removeFromBundle }

enum ChatContextAction {
  goToSpace,
  favorite,
  lowPriority,
  addTag,
  removeTag,
  markUnread,
  markRead,
  mute,
  leave,
  addToSpace,
  block,
  showMore,
}
