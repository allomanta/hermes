import 'package:matrix/matrix.dart';

const recentStickersType = 'im.hermes.recent_stickers';
const favoriteStickersType = 'im.hermes.favorite_stickers';
const maxRecentStickers = 10;
const maxFavoriteStickers = 15;

List<ImagePackImageContent> _read(Client client, String type) => [
  for (final sticker
      in client.accountData[type]?.content.tryGetList<Object?>('stickers') ??
          const [])
    if (sticker is Map<String, Object?> && sticker['url'] is String)
      ImagePackImageContent.fromJson(sticker),
];

Future<void> _write(
  Client client,
  String type,
  Iterable<ImagePackImageContent> stickers,
) async {
  final content = {
    'stickers': [for (final sticker in stickers) sticker.toJson()],
  };
  client.accountData[type] = BasicEvent(type: type, content: content);
  await client.setAccountData(client.userID!, type, content);
}

List<ImagePackImageContent> recentStickers(Client client) =>
    _read(client, recentStickersType);

List<ImagePackImageContent> favoriteStickers(Client client) =>
    _read(client, favoriteStickersType);

bool isFavoriteSticker(Client client, Uri url) =>
    favoriteStickers(client).any((sticker) => sticker.url == url);

Future<void> addRecentSticker(Client client, ImagePackImageContent sticker) =>
    _write(client, recentStickersType, [
      sticker,
      ...recentStickers(client)
          .where((recent) => recent.url != sticker.url)
          .take(maxRecentStickers - 1),
    ]);

Future<void> setFavoriteSticker(
  Client client,
  ImagePackImageContent sticker,
  bool favorite,
) {
  final others = favoriteStickers(
    client,
  ).where((other) => other.url != sticker.url);
  return _write(
    client,
    favoriteStickersType,
    favorite ? [sticker, ...others.take(maxFavoriteStickers - 1)] : others,
  );
}
