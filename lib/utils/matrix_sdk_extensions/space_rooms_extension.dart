import 'package:matrix/matrix.dart';

extension SpaceRoomsExtension on Room {
  List<Room> spaceViewRooms() {
    final ids = {for (final child in spaceChildren) child.roomId};
    return client.rooms
        .where(
          (room) =>
              ids.contains(room.id) &&
              !room.isSpace &&
              room.membership != Membership.leave,
        )
        .toList();
  }
}

extension NavigableChatsExtension on Client {
  List<Room> navigableChats({required bool hideRoomsInSpaces}) {
    final spaceChildIds = hideRoomsInSpaces
        ? {
            for (final space in rooms.where((room) => room.isSpace))
              for (final child in space.spaceChildren) child.roomId,
          }
        : const <String?>{};
    return rooms
        .where((room) => !room.isSpace && !spaceChildIds.contains(room.id))
        .toList();
  }
}

extension NextRoomExtension on List<Room> {
  Room? nextAfter(String roomId, {required bool reverse}) {
    if (isEmpty) return null;
    final currentIndex = indexWhere((room) => room.id == roomId);
    if (currentIndex == -1) return reverse ? last : first;
    return this[(currentIndex + (reverse ? -1 : 1)) % length];
  }
}
