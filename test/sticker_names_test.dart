import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/emoji_groups.dart';
import 'package:hermes/utils/sticker_names.dart';

void main() {
  test('emojis get their short codes, ignoring skin tones', () {
    expect(emojiShortcode('😂'), 'joy');
    expect(emojiShortcode('😹'), 'joy_cat');
    expect(emojiShortcode('👍'), 'thumbsup');
    expect(emojiShortcode('👍🏽'), 'thumbsup');
    expect(emojiShortcode('❤️'), 'heart');
    expect(emojiShortcode('👩🏽‍💻'), 'woman_technologist');
    expect(emojiShortcode('a'), isNull);
  });

  test('a body made only of emojis is read as the sticker emojis', () {
    expect(stickerEmojis('😹😂'), ['😹', '😂']);
    expect(stickerEmojis(' 👍🏽 ❤️ '), ['👍🏽', '❤️']);
    expect(stickerEmojis('Waving cat'), isNull);
    expect(stickerEmojis('cat 😹'), isNull);
    expect(stickerEmojis(''), isNull);
    expect(stickerEmojis(null), isNull);
  });

  test('names join the short codes', () {
    expect(emojiStickerName(['😹', '😂']), 'joy_cat-joy');
    expect(emojiStickerName(['👍🏽']), 'thumbsup');
    expect(emojiStickerName([]), isNull);
  });

  test('taken names get a number instead of an error', () {
    expect(uniqueStickerName('joy', ['heart']), 'joy');
    expect(uniqueStickerName('joy', ['joy']), 'joy-2');
    expect(uniqueStickerName('joy', ['joy', 'joy-2', 'joy-3']), 'joy-4');
  });

  test('generated names are told apart from custom ones', () {
    expect(isEmojiStickerName('joy_cat-joy', ['😹', '😂']), isTrue);
    expect(isEmojiStickerName('joy_cat-joy-2', ['😹', '😂']), isTrue);
    expect(isEmojiStickerName('laughing-cat', ['😹', '😂']), isFalse);
    expect(isEmojiStickerName('joy', ['😹']), isFalse);
    expect(isEmojiStickerName('joy', null), isFalse);
  });

  test('every emoji in the picker has a short code', () {
    final missing = [
      for (final category in defaultEmojiSet)
        for (final emoji in category.emoji)
          if (emojiShortcode(emoji.emoji) == null) emoji.name,
    ];
    expect(missing, isEmpty);
  });

  test('every grouped emoji is known and in one group only', () {
    final seen = <String, int>{};
    for (final (i, group) in emojiGroups.indexed) {
      for (final emoji in group.characters) {
        final key = emojiMatchKey(emoji);
        expect(key, isNotNull, reason: emoji);
        expect(seen[key], anyOf(isNull, i), reason: emoji);
        seen[key!] = i;
      }
    }
  });

  test('stickers match exactly, by gender or skin tone, or by group', () {
    expect(stickerEmojiMatch('😂', ['😹', '😂']), 2);
    expect(stickerEmojiMatch('🤦‍♂️', ['🤦‍♀️']), 2);
    expect(stickerEmojiMatch('🤦', ['🤦🏽‍♂️']), 2);
    expect(stickerEmojiMatch('😂', ['🤣']), 1);
    expect(stickerEmojiMatch('❤️', ['🥰']), 1);
    expect(stickerEmojiMatch('😂', ['😢']), 0);
    expect(stickerEmojiMatch('👍', ['👎']), 0);
    expect(stickerEmojiMatch('🍕', ['🍕']), 2);
    expect(stickerEmojiMatch('🍕', ['🍔']), 0);
    expect(stickerEmojiMatch('😂', null), 0);
  });
}
