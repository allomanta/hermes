import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/sticker_history.dart';
import 'package:matrix/matrix.dart';

class _Client extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};

  @override
  UserId? get userID => UserId('@me:example.org');

  final written = <String>[];

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async => written.add(type);
}

ImagePackImageContent _sticker(int i) => ImagePackImageContent.fromJson({
  'url': 'mxc://example.org/$i',
  'body': '😂',
});

List<String> _urls(List<ImagePackImageContent> stickers) => [
  for (final sticker in stickers) sticker.url.toString(),
];

void main() {
  test('recent stickers are newest first, unique and capped', () async {
    final client = _Client();
    for (var i = 0; i < 12; i++) {
      await addRecentSticker(client, _sticker(i));
    }
    await addRecentSticker(client, _sticker(5));
    final recents = recentStickers(client);
    expect(recents, hasLength(maxRecentStickers));
    expect(_urls(recents).take(3), [
      'mxc://example.org/5',
      'mxc://example.org/11',
      'mxc://example.org/10',
    ]);
    expect(_urls(recents).where((url) => url.endsWith('/5')), hasLength(1));
    expect(recents.first.body, '😂');
    expect(client.written.toSet(), {recentStickersType});
  });

  test(
    'favorites drop the oldest beyond the limit and can be removed',
    () async {
      final client = _Client();
      for (var i = 0; i < maxFavoriteStickers + 1; i++) {
        await setFavoriteSticker(client, _sticker(i), true);
      }
      final favorites = favoriteStickers(client);
      expect(favorites, hasLength(maxFavoriteStickers));
      expect(
        isFavoriteSticker(client, Uri.parse('mxc://example.org/0')),
        isFalse,
      );
      expect(_urls(favorites).first, 'mxc://example.org/15');

      await setFavoriteSticker(client, _sticker(15), false);
      expect(
        isFavoriteSticker(client, Uri.parse('mxc://example.org/15')),
        isFalse,
      );
      expect(favoriteStickers(client), hasLength(maxFavoriteStickers - 1));
    },
  );
}
