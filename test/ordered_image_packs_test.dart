import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:hermes/utils/ordered_image_packs.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('packs follow the saved order with your own pack first', () async {
    final client = Client(
      'order test',
      database: await MatrixSdkDatabase.init(
        'order test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    Room room(String id, String name, Map<String, String> packs) {
      final room = Room(id: RoomId(id), client: client);
      Event state(String type, String key, Map<String, Object?> content) =>
          Event(
            content: content,
            type: type,
            stateKey: key,
            eventId: EventId('\$$id$type$key'),
            senderId: UserId('@alice:example.org'),
            originServerTs: DateTime(2026, 12, 13),
            room: room,
          );
      room.setState(state(EventTypes.RoomName, '', {'name': name}));
      for (final MapEntry(key: key, value: packName) in packs.entries) {
        room.setState(
          state('im.ponies.room_emotes', key, {
            'pack': {'display_name': packName},
            'images': {
              packName.toLowerCase(): {'url': 'mxc://example.org/$id$key'},
            },
          }),
        );
      }
      client.rooms.add(room);
      return room;
    }

    room('!cats:example.org', 'Cat room', {'cats': 'Cats'});
    room('!dogs:example.org', 'Dog room', {'': 'Dogs'});
    final current = room('!here:example.org', 'Here', {
      '': 'Local',
      'extra': 'Extra',
    });
    client.accountData['im.ponies.user_emotes'] = BasicEvent(
      type: 'im.ponies.user_emotes',
      content: {
        'images': {
          'mine': {'url': 'mxc://example.org/mine'},
        },
      },
    );
    client.accountData[enabledEmotePacksType] = BasicEvent(
      type: enabledEmotePacksType,
      content: {
        'rooms': {
          '!cats:example.org': {'cats': {}},
          '!dogs:example.org': {'': {}},
        },
      },
    );
    final before = current.getImagePacks().keys.toList();
    expect(orderedImagePacks(current).keys, before);

    client.accountData[knownEmotePacksType] = BasicEvent(
      type: knownEmotePacksType,
      content: {
        'order': [
          {'room_id': '!dogs:example.org', 'state_key': ''},
          {'room_id': '!here:example.org', 'state_key': ''},
          {'room_id': '!cats:example.org', 'state_key': 'cats'},
        ],
      },
    );
    final ordered = orderedImagePacks(current);
    expect(
      [for (final pack in ordered.values) pack.pack.displayName],
      ['user', 'Dogs', 'Local', 'Cats', 'Extra'],
    );
    expect(ordered.keys.first, 'user');
  });
}
