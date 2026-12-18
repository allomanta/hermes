import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/sticker_search.dart';

int _score(String query, String name, [String? body]) =>
    stickerSearchScore(stickerSearchTerms(query), name, body);

void main() {
  test('queries split into words and single emojis', () {
    expect(stickerSearchTerms('Laugh angry'), ['laugh', 'angry']);
    expect(stickerSearchTerms('laugh_angry'), ['laugh', 'angry']);
    expect(stickerSearchTerms('😹😂'), ['😹', '😂']);
    expect(stickerSearchTerms('cat😂 , dog'), ['cat', '😂', 'dog']);
    expect(stickerSearchTerms('  '), isEmpty);
  });

  test('emojis match in any order, the typed order first', () {
    final inOrder = _score('😹😂', 'a', '😹😂');
    final reordered = _score('😹😂', 'b', '😂😹');
    final related = _score('😹😂', 'c', '🤣😿');
    expect(inOrder, greaterThan(reordered));
    expect(reordered, greaterThan(related));
    expect(_score('😂', 'd', 'Laughing 😂'), greaterThan(0));
    expect(_score('🍕', 'e', '😂'), 0);
  });

  test('words match the name, the body and the names of its emojis', () {
    expect(_score('cat', 'laughing', '😹'), greaterThan(0));
    expect(_score('heart eyes', 'smitten', 'So 😻'), greaterThan(0));
    expect(_score('laugh', 'laughing'), greaterThan(0));
    expect(_score('waving', 'hi', 'Waving 👋'), greaterThan(0));
    expect(_score('dog', 'laughing', '😹'), 0);
  });

  test('stickers matching more filters come first', () {
    final both = _score('joy angry', 'x', '😂😠');
    final related = _score('😂 😠', 'x', '🤣😡');
    final one = _score('joy angry', 'x', '😂');
    expect(both, greaterThan(one));
    expect(related, greaterThan(_score('😂 😠', 'x', '😂')));
    expect(one, greaterThan(0));
  });
}
