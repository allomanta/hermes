import 'package:flutter/widgets.dart';
import 'package:hermes/utils/sticker_names.dart';

final _separators = RegExp(r'[\s_,+-]+');

List<String> stickerSearchTerms(String query) => [
  for (final word in query.toLowerCase().split(_separators))
    ..._splitEmojis(word),
];

Iterable<String> _splitEmojis(String word) sync* {
  var text = '';
  for (final character in word.characters) {
    if (emojiMatchKey(character) == null) {
      text += character;
      continue;
    }
    if (text.isNotEmpty) yield text;
    text = '';
    yield character;
  }
  if (text.isNotEmpty) yield text;
}

int _termScore(String term, String name, String body, List<String> emojis) {
  if (name.contains(term) || body.contains(term)) return 3;
  if (emojiMatchKey(term) != null) {
    return switch (stickerEmojiMatch(term, emojis)) {
      2 => 3,
      1 => 1,
      _ => 0,
    };
  }
  return emojis.any((emoji) => emojiShortcode(emoji)?.contains(term) ?? false)
      ? 2
      : 0;
}

int stickerSearchScore(List<String> terms, String name, String? body) {
  final lowerName = name.toLowerCase();
  final lowerBody = (body ?? '').toLowerCase();
  final emojis = [
    for (final character in lowerBody.characters)
      if (emojiMatchKey(character) != null) character,
  ];
  var matched = 0;
  var quality = 0;
  for (final term in terms) {
    final score = _termScore(term, lowerName, lowerBody, emojis);
    if (score == 0) continue;
    matched++;
    quality += score;
  }
  if (matched == 0) return 0;
  final inOrder =
      terms.every((term) => emojiMatchKey(term) != null) &&
      lowerBody.replaceAll(RegExp(r'\s'), '').contains(terms.join());
  return matched * 1000 + quality * 2 + (inOrder ? 1 : 0);
}
