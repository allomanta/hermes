import 'package:flutter/widgets.dart';
import 'package:hermes/utils/emoji_groups.dart';
import 'package:hermes/utils/sticker_names.dart';

final _separators = RegExp(r'[\s_,+-]+');

final List<String> _groupWords = [
  for (final group in emojiGroups) group.characters.map(emojiWords).join(' '),
];

typedef _Term = ({String text, bool emoji, Set<int> groups});

class StickerSearch {
  StickerSearch(String query)
    : _terms = [
        for (final word in query.toLowerCase().split(_separators))
          for (final term in _splitEmojis(word))
            if (emojiMatchKey(term) != null)
              (text: term, emoji: true, groups: const <int>{})
            else
              (
                text: term,
                emoji: false,
                groups: {
                  for (final (i, words) in _groupWords.indexed)
                    if (words.contains(term)) i,
                },
              ),
      ];

  final List<_Term> _terms;

  bool get isEmpty => _terms.isEmpty;

  static Iterable<String> _splitEmojis(String word) sync* {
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

  int score(String name, String? body) {
    final lowerName = name.toLowerCase();
    final lowerBody = (body ?? '').toLowerCase();
    final emojis = [
      for (final character in lowerBody.characters)
        if (emojiMatchKey(character) != null) character,
    ];
    var matched = 0;
    var quality = 0;
    for (final term in _terms) {
      final score = _termScore(term, lowerName, lowerBody, emojis);
      if (score == 0) continue;
      matched++;
      quality += score;
    }
    if (matched == 0) return 0;
    final inOrder =
        _terms.every((term) => term.emoji) &&
        lowerBody
            .replaceAll(RegExp(r'\s'), '')
            .contains(_terms.map((term) => term.text).join());
    return matched * 1000 + quality * 2 + (inOrder ? 1 : 0);
  }

  int _termScore(_Term term, String name, String body, List<String> emojis) {
    if (name.contains(term.text) || body.contains(term.text)) return 3;
    if (term.emoji) {
      return switch (stickerEmojiMatch(term.text, emojis)) {
        2 => 3,
        1 => 1,
        _ => 0,
      };
    }
    if (emojis.any((emoji) => emojiWords(emoji).contains(term.text))) {
      return 2;
    }
    if (term.groups.isNotEmpty &&
        emojis.any((emoji) => emojiGroupsOf(emoji).any(term.groups.contains))) {
      return 1;
    }
    return 0;
  }
}
