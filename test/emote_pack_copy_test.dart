import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/emote_pack_copy.dart';
import 'package:matrix/matrix.dart';

void main() {
  final source = ImagePackContent.fromJson({
    'pack': {
      'display_name': 'Cats',
      'avatar_url': 'mxc://example.org/avatar',
      'attribution': 'Drawn by Alice',
    },
    'images': {
      'joy_cat': {
        'url': 'mxc://example.org/joy',
        'body': '😹',
        'info': {'w': 256, 'h': 256},
        'usage': ['sticker'],
        'custom.key': 'kept',
      },
      'wave': {'url': 'mxc://example.org/wave'},
      'party': {'url': 'mxc://example.org/party', 'body': '🥳'},
    },
  });

  test('a new pack keeps everything about the images and the pack', () {
    final merged = mergeEmotePack(source: source);
    expect(merged.copied, 3);
    expect(merged.content['pack'], {
      'display_name': 'Cats',
      'avatar_url': 'mxc://example.org/avatar',
      'attribution': 'Drawn by Alice',
    });
    final images = merged.content['images'] as Map<String, Object?>;
    expect(images.keys, ['joy_cat', 'wave', 'party']);
    expect(images['joy_cat'], {
      'custom.key': 'kept',
      'url': 'mxc://example.org/joy',
      'body': '😹',
      'info': {'w': 256, 'h': 256},
      'usage': ['sticker'],
    });
  });

  test('copying into a pack keeps its images and numbers clashes', () {
    final merged = mergeEmotePack(
      source: source,
      target: {
        'pack': {'display_name': 'Mine'},
        'images': {
          'wave': {'url': 'mxc://example.org/other-wave'},
          'already': {'url': 'mxc://example.org/party'},
        },
        'other': 'kept',
      },
    );
    expect(merged.copied, 2);
    expect(merged.content['pack'], {'display_name': 'Mine'});
    expect(merged.content['other'], 'kept');
    final images = merged.content['images'] as Map<String, Object?>;
    expect(images.keys, ['wave', 'already', 'joy_cat', 'wave-2']);
    expect(images['wave-2'], {'url': 'mxc://example.org/wave'});
  });

  test('new pack keys come from the name and stay unique', () {
    expect(newEmotePackStateKey(' Party Cats ', []), 'party_cats');
    expect(newEmotePackStateKey('Cats', ['cats']), 'cats-2');
  });
}
