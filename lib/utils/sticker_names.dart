import 'package:flutter/widgets.dart';
import 'package:hermes/utils/emoji_shortcodes.dart';

const maxStickerEmojis = 3;

final _ignoredForNames = RegExp(
  r'[\u{1F3FB}-\u{1F3FF}\u{FE0F}\s]',
  unicode: true,
);

String? emojiShortcode(String emoji) =>
    emojiShortcodes[emoji.replaceAll(_ignoredForNames, '')];

List<String>? stickerEmojis(String? body) {
  if (body == null) return null;
  final emojis = body.replaceAll(RegExp(r'\s'), '').characters.toList();
  if (emojis.isEmpty || emojis.any((emoji) => emojiShortcode(emoji) == null)) {
    return null;
  }
  return emojis;
}

String? emojiStickerName(List<String> emojis) {
  if (emojis.isEmpty) return null;
  final codes = emojis.map(emojiShortcode).toList();
  if (codes.contains(null)) return null;
  return codes.join('-');
}

String uniqueStickerName(String name, Iterable<String> taken) {
  final used = taken.toSet();
  if (!used.contains(name)) return name;
  for (var i = 2; ; i++) {
    final candidate = '$name-$i';
    if (!used.contains(candidate)) return candidate;
  }
}

bool isEmojiStickerName(String name, List<String>? emojis) {
  final base = emojis == null ? null : emojiStickerName(emojis);
  if (base == null) return false;
  return name == base ||
      RegExp('^${RegExp.escape(base)}-[0-9]+\$').hasMatch(name);
}
