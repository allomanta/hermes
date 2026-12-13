import 'package:matrix/matrix.dart';

typedef EmotePackRef = ({String roomId, String stateKey});

const enabledEmotePacksType = 'im.ponies.emote_rooms';
const knownEmotePacksType = 'im.hermes.known_emote_rooms';

Set<EmotePackRef> _read(Client client, String type) {
  final rooms =
      client.accountData[type]?.content.tryGetMap<String, Object?>('rooms') ??
      const {};
  return {
    for (final room in rooms.entries)
      if (room.value is Map<String, Object?>)
        for (final stateKey in (room.value as Map<String, Object?>).keys)
          (roomId: room.key, stateKey: stateKey),
  };
}

Set<EmotePackRef> enabledEmotePacks(Client client) =>
    _read(client, enabledEmotePacksType);

Set<EmotePackRef> listedEmotePacks(Client client) => {
  ..._read(client, knownEmotePacksType),
  ...enabledEmotePacks(client),
};

Future<void> _write(Client client, String type, Set<EmotePackRef> packs) async {
  final content = client.accountData[type]?.content ?? const {};
  final oldRooms = content.tryGetMap<String, Object?>('rooms');
  final rooms = <String, Map<String, Object?>>{};
  for (final pack in packs) {
    (rooms[pack.roomId] ??= {})[pack.stateKey] =
        oldRooms
            ?.tryGetMap<String, Object?>(pack.roomId)
            ?.tryGetMap<String, Object?>(pack.stateKey) ??
        <String, Object?>{};
  }
  final newContent = {...content, 'rooms': rooms};
  await client.setAccountData(client.userID!, type, newContent);
  client.accountData[type] = BasicEvent(type: type, content: newContent);
}

Future<void> setEmotePackEnabled(
  Client client,
  EmotePackRef pack,
  bool enabled,
) async {
  final known = _read(client, knownEmotePacksType);
  if (known.add(pack)) await _write(client, knownEmotePacksType, known);
  final current = enabledEmotePacks(client);
  final changed = enabled ? current.add(pack) : current.remove(pack);
  if (changed) await _write(client, enabledEmotePacksType, current);
}

Future<void> forgetEmotePack(Client client, EmotePackRef pack) async {
  final current = enabledEmotePacks(client);
  if (current.remove(pack)) {
    await _write(client, enabledEmotePacksType, current);
  }
  final known = _read(client, knownEmotePacksType);
  if (known.remove(pack)) await _write(client, knownEmotePacksType, known);
  final order = emotePackOrder(client);
  if (order.remove(pack)) await setEmotePackOrder(client, order);
}

List<EmotePackRef> emotePackOrder(Client client) => [
  for (final entry
      in client.accountData[knownEmotePacksType]?.content.tryGetList<Object?>(
            'order',
          ) ??
          const [])
    if (entry case {
      'room_id': final String roomId,
      'state_key': final String stateKey,
    })
      (roomId: roomId, stateKey: stateKey),
];

Future<void> setEmotePackOrder(Client client, List<EmotePackRef> order) async {
  final previous = client.accountData[knownEmotePacksType];
  final newContent = {
    ...?previous?.content,
    'order': [
      for (final pack in order)
        {'room_id': pack.roomId, 'state_key': pack.stateKey},
    ],
  };
  client.accountData[knownEmotePacksType] = BasicEvent(
    type: knownEmotePacksType,
    content: newContent,
  );
  try {
    await client.setAccountData(
      client.userID!,
      knownEmotePacksType,
      newContent,
    );
  } catch (_) {
    if (previous == null) {
      client.accountData.remove(knownEmotePacksType);
    } else {
      client.accountData[knownEmotePacksType] = previous;
    }
    rethrow;
  }
}
