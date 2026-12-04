import 'package:matrix/matrix.dart';

extension SpaceRoomsExtension on Room {
  List<Room> joinedSpaceRooms({int maxDepth = 2}) {
    final ids = <String>{};
    var spaces = [this];
    for (var depth = 0; depth < maxDepth && spaces.isNotEmpty; depth++) {
      final subspaces = <Room>[];
      for (final space in spaces) {
        for (final child in space.spaceChildren) {
          final id = child.roomId;
          if (id == null || !ids.add(id)) continue;
          final room = client.getRoomById(id);
          if (room != null && room.isSpace) subspaces.add(room);
        }
      }
      spaces = subspaces;
    }
    return client.rooms
        .where(
          (room) =>
              ids.contains(room.id) &&
              !room.isSpace &&
              room.membership == Membership.join,
        )
        .toList();
  }
}
