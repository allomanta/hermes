import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/chat_list.dart';
import 'package:hermes/pages/chat_list/chat_list_item.dart';
import 'package:hermes/pages/chat_list/chat_list_message_search.dart';
import 'package:hermes/pages/chat_list/dummy_chat_list_item.dart';
import 'package:hermes/pages/chat_list/space_view.dart';
import 'package:hermes/utils/stream_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/matrix.dart';
import 'chat_list_header.dart';

class ChatListViewBody extends StatelessWidget {
  final ChatListController controller;

  const ChatListViewBody(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final activeSpace = controller.activeSpaceId;
    if (activeSpace != null) {
      return SpaceView(
        key: ValueKey(activeSpace),
        spaceId: activeSpace,
        onBack: controller.clearActiveSpace,
        onUnreadChanged: controller.refreshUnreadChats,
        onChatTab: controller.onChatTap,
        activeChat: controller.activeChat,
        setActiveSpace: controller.setActiveSpace,
      );
    }
    final spaces = client.rooms.where(
      (room) => room.isSpace && room.membership == Membership.join,
    );
    final spaceDelegateCandidates = <String, Room>{};
    for (final space in spaces) {
      for (final spaceChild in space.spaceChildren) {
        final roomId = spaceChild.roomId;
        if (roomId == null) continue;
        spaceDelegateCandidates[roomId] = space;
      }
    }

    const dummyChatCount = 4;
    final filter = controller.searchController.text.trim().toLowerCase();
    return StreamBuilder(
      key: ValueKey(client.userID.toString()),
      stream: client.onSync.stream
          .where((s) => s.hasRoomUpdate)
          .rateLimit(const Duration(seconds: 1)),
      builder: (context, _) {
        final rooms = controller.filteredRooms
            .where(
              (room) =>
                  !AppSettings.hideRoomsInSpaces.value ||
                  spaceDelegateCandidates[room.id] == null,
            )
            .toList();

        return SafeArea(
          child: CustomScrollView(
            controller: controller.scrollController,
            slivers: [
              if (AppSettings.chatListSearchAtBottom.value)
                const SliverToBoxAdapter(child: SizedBox(height: 8))
              else
                ChatListHeader(controller: controller),
              if (client.prevBatch == null)
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => DummyChatListItem(
                      opacity: (dummyChatCount - i) / dummyChatCount,
                      animate: true,
                    ),
                    childCount: dummyChatCount,
                  ),
                ),
              if (client.prevBatch != null && filter.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      L10n.of(context).chats,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
              if (client.prevBatch != null)
                SliverList.builder(
                  itemCount: rooms.length,
                  itemBuilder: (BuildContext context, int i) {
                    final room = rooms[i];
                    final space = spaceDelegateCandidates[room.id];
                    return ChatListItem(
                      room,
                      space: space,
                      key: Key('chat_list_item_${room.id}'),
                      filter: filter,
                      onTap: () => controller.onChatTap(room),
                      onLongPress: (context, [globalPosition]) =>
                          controller.chatContextAction(
                            room,
                            context,
                            space,
                            globalPosition,
                          ),
                      activeChat: controller.activeChat == room.id,
                    );
                  },
                ),
              if (client.prevBatch != null && filter.isNotEmpty)
                ChatListMessageSearch(client: client, query: filter),
            ],
          ),
        );
      },
    );
  }
}
