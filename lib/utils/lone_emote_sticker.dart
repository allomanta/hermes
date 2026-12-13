import 'package:hermes/utils/ordered_image_packs.dart';
import 'package:matrix/matrix.dart';

final _loneEmote = RegExp(
  r'^:(?:([\p{L}\p{N}_-]+)~)?([\p{L}\p{N}_-]+):$',
  unicode: true,
);

ImagePackImageContent? loneEmoteSticker(Room room, String text) {
  final match = _loneEmote.firstMatch(text.trim());
  if (match == null) return null;
  final packName = match[1];
  final shortcode = match[2]!;
  for (final usage in [ImagePackUsage.sticker, ImagePackUsage.emoticon]) {
    final packs = orderedImagePacks(room, usage);
    final candidates = packName == null
        ? packs.values.toList()
        : <ImagePackContent?>[packs[packName]];
    for (final pack in candidates) {
      final image = pack?.images[shortcode];
      if (image == null) continue;
      return ImagePackImageContent(
        url: image.url,
        body: image.body ?? shortcode,
        info: image.info,
        usage: image.usage,
      );
    }
  }
  return null;
}
