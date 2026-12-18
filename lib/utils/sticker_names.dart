import 'package:flutter/widgets.dart';
import 'package:hermes/utils/emoji_groups.dart';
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

final _gender = RegExp('\u200D[\u2640\u2642]\uFE0F?');

String? emojiMatchKey(String emoji) =>
    emojiShortcode(emoji.replaceAll(_gender, '')) ?? emojiShortcode(emoji);

final Map<String, Set<int>> _groupsOf = () {
  final groups = <String, Set<int>>{};
  for (final (i, group) in emojiGroups.indexed) {
    for (final emoji in group.characters) {
      final key = emojiMatchKey(emoji);
      if (key != null) groups.putIfAbsent(key, () => {}).add(i);
    }
  }
  return groups;
}();

int stickerEmojiMatch(String emoji, List<String>? stickerEmojis) {
  final key = emojiMatchKey(emoji);
  if (key == null || stickerEmojis == null) return 0;
  final keys = stickerEmojis.map(emojiMatchKey).toSet();
  if (keys.contains(key)) return 2;
  final groups = _groupsOf[key];
  if (groups != null &&
      keys.any((other) => _groupsOf[other]?.any(groups.contains) ?? false)) {
    return 1;
  }
  return 0;
}

int stickerSearchMatch(List<String> search, String name, String? body) {
  final tagged = stickerEmojis(body);
  var exact = 0;
  for (final emoji in search) {
    final match = name.contains(emoji) || (body?.contains(emoji) ?? false)
        ? 2
        : stickerEmojiMatch(emoji, tagged);
    if (match == 0) return 0;
    if (match == 2) exact++;
  }
  final inOrder =
      exact == search.length &&
      (body ?? '').replaceAll(RegExp(r'\s'), '').contains(search.join());
  return 1 + exact * 2 + (inOrder ? 1 : 0);
}

bool stickerTextMatch(String query, String name, String? body) {
  final text = query.trim().toLowerCase();
  if (name.toLowerCase().contains(text) ||
      (body?.toLowerCase().contains(text) ?? false)) {
    return true;
  }
  final code = text.replaceAll(' ', '_');
  return body?.characters.any(
        (emoji) => emojiShortcode(emoji)?.contains(code) ?? false,
      ) ??
      false;
}

String stickerNameFor(String? body) {
  final fromEmojis = emojiStickerName(stickerEmojis(body) ?? const []);
  if (fromEmojis != null) return fromEmojis;
  final slug = (body ?? '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^-\w]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug.isEmpty ? 'sticker' : slug;
}
