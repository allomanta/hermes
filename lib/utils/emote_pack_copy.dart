import 'package:hermes/utils/sticker_names.dart';
import 'package:matrix/matrix.dart';

typedef MergedEmotePack = ({Map<String, Object?> content, int copied});

MergedEmotePack mergeEmotePack({
  required ImagePackContent source,
  Map<String, Object?>? target,
}) {
  final targetContent = target ?? {'pack': source.pack.toJson()};
  final images = {...?targetContent.tryGetMap<String, Object?>('images')};
  final urls = {
    for (final image in images.values)
      if (image is Map<String, Object?>) image['url'],
  };
  var copied = 0;
  for (final entry in source.images.entries) {
    final url = entry.value.url.toString();
    if (!urls.add(url)) continue;
    images[uniqueStickerName(entry.key, images.keys)] = entry.value.toJson();
    copied++;
  }
  return (content: {...targetContent, 'images': images}, copied: copied);
}

String newEmotePackStateKey(String name, Iterable<String> taken) =>
    uniqueStickerName(name.trim().toLowerCase().replaceAll(' ', '_'), taken);
