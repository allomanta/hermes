import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/lone_emote_sticker.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;

  setUp(() async {
    final client = Client(
      'sticker test',
      database: await MatrixSdkDatabase.init(
        'sticker test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    room = Room(id: RoomId('!room:example.org'), client: client);
    void pack(String stateKey, List<String> usage, Map<String, Object> images) {
      room.setState(
        Event(
          content: {
            'pack': {'usage': usage},
            'images': images,
          },
          type: 'im.ponies.room_emotes',
          stateKey: stateKey,
          eventId: EventId('\$$stateKey'),
          senderId: UserId('@alice:example.org'),
          originServerTs: DateTime(2026, 12, 12),
          room: room,
        ),
      );
    }

    pack(
      'stickers',
      ['sticker'],
      {
        'wave': {
          'url': 'mxc://example.org/wave-sticker',
          'body': 'Waving cat',
          'info': {'w': 256, 'h': 256, 'mimetype': 'image/png'},
        },
        'shared': {'url': 'mxc://example.org/shared-sticker'},
      },
    );
    pack(
      'emotes',
      ['emoticon'],
      {
        'blob': {'url': 'mxc://example.org/blob'},
        'shared': {'url': 'mxc://example.org/shared-emote'},
      },
    );
  });

  test('a lone shortcode becomes the matching sticker', () {
    final sticker = loneEmoteSticker(room, '  :wave:\n')!;
    expect(sticker.url.toString(), 'mxc://example.org/wave-sticker');
    expect(sticker.body, 'Waving cat');
    expect(sticker.info, {'w': 256, 'h': 256, 'mimetype': 'image/png'});
  });

  test('emotes work too, named after their shortcode', () {
    final sticker = loneEmoteSticker(room, ':blob:')!;
    expect(sticker.url.toString(), 'mxc://example.org/blob');
    expect(sticker.body, 'blob');
  });

  test('sticker packs win and a pack can be named', () {
    expect(
      loneEmoteSticker(room, ':shared:')!.url.toString(),
      'mxc://example.org/shared-sticker',
    );
    expect(
      loneEmoteSticker(room, ':emotes~shared:')!.url.toString(),
      'mxc://example.org/shared-emote',
    );
    expect(loneEmoteSticker(room, ':emotes~wave:'), isNull);
  });

  test('anything else stays a text message', () {
    for (final text in [
      'hi :wave:',
      ':wave: :blob:',
      ':wave:!',
      ':unknown:',
      ':smile:',
      'wave',
      '',
    ]) {
      expect(loneEmoteSticker(room, text), isNull, reason: text);
    }
  });
}
