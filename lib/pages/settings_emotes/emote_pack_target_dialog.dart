import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class EmotePackTarget {
  const EmotePackTarget({this.room, this.stateKey});

  final Room? room;
  final String? stateKey;
}

String emotePackName(Room room, String stateKey) =>
    room
        .getState('im.ponies.room_emotes', stateKey)
        ?.content
        .tryGetMap<String, Object?>('pack')
        ?.tryGet<String>('display_name') ??
    (stateKey.isEmpty ? 'Default' : stateKey);

class EmotePackTargetDialog extends StatefulWidget {
  const EmotePackTargetDialog({
    required this.client,
    required this.sourceRoomId,
    required this.sourceStateKey,
    this.fromOwnPack = false,
    super.key,
  });

  final Client client;
  final String? sourceRoomId;
  final String? sourceStateKey;
  final bool fromOwnPack;

  @override
  State<EmotePackTargetDialog> createState() => _EmotePackTargetDialogState();
}

class _EmotePackTargetDialogState extends State<EmotePackTargetDialog> {
  Room? _room;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final room = _room;
    return AlertDialog(
      title: Text(room?.getLocalizedDisplayname() ?? l10n.chooseEmotePack),
      content: SizedBox(
        width: 400,
        height: 420,
        child: room == null ? _rooms(context) : _packs(context, room),
      ),
      actions: [
        if (room != null)
          TextButton(
            onPressed: () => setState(() => _room = null),
            child: Text(l10n.back),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    );
  }

  Widget _rooms(BuildContext context) {
    final l10n = L10n.of(context);
    final query = _query.toLowerCase();
    final rooms =
        widget.client.rooms
            .where(
              (room) =>
                  room.membership == Membership.join &&
                  room.canChangeStateEvent('im.ponies.room_emotes') &&
                  room.getLocalizedDisplayname().toLowerCase().contains(query),
            )
            .toList()
          ..sort(
            (a, b) => a.getLocalizedDisplayname().toLowerCase().compareTo(
              b.getLocalizedDisplayname().toLowerCase(),
            ),
          );
    return Column(
      children: [
        TextField(
          autofocus: true,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_outlined),
            hintText: l10n.search,
          ),
          onChanged: (query) => setState(() => _query = query),
        ),
        Expanded(
          child: ListView(
            children: [
              if (!widget.fromOwnPack && query.isEmpty)
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.emoji_emotions_outlined),
                  ),
                  title: Text(l10n.myEmotePack),
                  onTap: () =>
                      Navigator.of(context).pop(const EmotePackTarget()),
                ),
              for (final room in rooms)
                ListTile(
                  leading: Avatar(
                    mxContent: room.avatar,
                    name: room.getLocalizedDisplayname(),
                    client: widget.client,
                  ),
                  title: Text(
                    room.getLocalizedDisplayname(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_outlined),
                  onTap: () => setState(() => _room = room),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _packs(BuildContext context, Room room) {
    final l10n = L10n.of(context);
    final keys = [
      for (final key
          in room.states['im.ponies.room_emotes']?.keys ?? const <String>[])
        if (room.id != widget.sourceRoomId || key != widget.sourceStateKey) key,
    ]..sort();
    return ListView(
      children: [
        for (final key in keys)
          ListTile(
            leading: const Icon(Icons.emoji_emotions_outlined),
            title: Text(emotePackName(room, key)),
            onTap: () => Navigator.of(
              context,
            ).pop(EmotePackTarget(room: room, stateKey: key)),
          ),
        ListTile(
          leading: const Icon(Icons.add_outlined),
          title: Text(l10n.newStickerPack),
          onTap: () => Navigator.of(context).pop(EmotePackTarget(room: room)),
        ),
      ],
    );
  }
}
