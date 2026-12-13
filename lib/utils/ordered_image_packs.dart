import 'package:collection/collection.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:matrix/matrix.dart';
import 'package:slugify/slugify.dart';

Map<String, ImagePackContent> orderedImagePacks(
  Room room, [
  ImagePackUsage? usage,
]) {
  final packs = room.getImagePacks(usage);
  final order = emotePackOrder(room.client);
  if (order.isEmpty) return packs;
  final position = <String, int>{'user': -1};
  for (final (i, pack) in order.indexed) {
    final packRoom = room.client.getRoomById(RoomId(pack.roomId));
    if (packRoom != null) {
      final stateKey = pack.stateKey.isNotEmpty ? '${pack.stateKey}-' : '';
      position.putIfAbsent(
        slugify(
          '${packRoom.getLocalizedDisplayname()}-$stateKey${packRoom.id}',
        ),
        () => i,
      );
    }
    if (pack.roomId == room.id) {
      position.putIfAbsent(
        slugify(pack.stateKey.isNotEmpty ? pack.stateKey : 'room'),
        () => i,
      );
    }
  }
  final entries = packs.entries.toList();
  mergeSort(
    entries,
    compare: (a, b) => (position[a.key] ?? order.length).compareTo(
      position[b.key] ?? order.length,
    ),
  );
  return Map.fromEntries(entries);
}
