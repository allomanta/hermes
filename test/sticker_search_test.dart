import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/sticker_search.dart';

int _score(String query, String name, [String? body]) =>
    StickerSearch(query).score(name, body);

void main() {
  test('empty queries search for nothing', () {
    expect(StickerSearch('  ').isEmpty, isTrue);
    expect(StickerSearch('_-,').isEmpty, isTrue);
    expect(StickerSearch('😂').isEmpty, isFalse);
  });

  test('emojis match in any order, the typed order first', () {
    final inOrder = _score('😹😂', 'a', '😹😂');
    final reordered = _score('😹 😂', 'b', '😂😹');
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

  test('words match emoji keywords and then the rest of their group', () {
    final direct = _score('roflmao', 'x', '😂');
    final group = _score('roflmao', 'x', '😸');
    expect(direct, greaterThan(group));
    expect(group, greaterThan(0));
    expect(_score('lol', 'x', '😢'), 0);
    expect(_score('mad', 'x', '😠'), greaterThan(0));
    expect(_score('laugh', 'laugh', '🍕'), greaterThan(direct));
  });

  test('stickers matching more filters come first', () {
    final both = _score('laugh angry', 'x', '😂😠');
    final related = _score('laugh angry', 'x', '😸😾');
    final one = _score('laugh angry', 'x', '😂');
    expect(both, greaterThan(related));
    expect(related, greaterThan(one));
    expect(one, greaterThan(0));
    expect(_score('joy_angry', 'x', '😂😠'), both);
  });
}
