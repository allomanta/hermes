import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/chat_emoji_picker.dart' show NoRecent;
import 'package:hermes/utils/app_font.dart';
import 'package:hermes/utils/sticker_names.dart';
import 'package:hermes/widgets/emoji_search_view.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';

class StickerEmojiDialog extends StatefulWidget {
  const StickerEmojiDialog({
    required this.image,
    this.initial = const [],
    this.skippable = false,
    super.key,
  });

  final Uri image;
  final List<String> initial;
  final bool skippable;

  @override
  State<StickerEmojiDialog> createState() => _StickerEmojiDialogState();
}

class _StickerEmojiDialogState extends State<StickerEmojiDialog> {
  late final _emojis = [...widget.initial];

  void _add(Emoji emoji) {
    final value = emoji.emoji.trim();
    if (_emojis.length >= maxStickerEmojis) return;
    if (emojiShortcode(value) == null) return;
    setState(() => _emojis.add(value));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final name = emojiStickerName(_emojis);
    return AlertDialog(
      title: Text(l10n.stickerEmojisTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: .min,
          children: [
            Row(
              children: [
                MxcImage(
                  uri: widget.image,
                  width: 64,
                  height: 64,
                  fit: BoxFit.contain,
                  isThumbnail: true,
                  animated: true,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    spacing: 4,
                    children: [
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final (i, emoji) in _emojis.indexed)
                            InputChip(
                              key: Key('sticker_emoji_$i'),
                              label: Text(
                                emoji,
                                style: const TextStyle(fontSize: 20),
                              ),
                              onDeleted: () =>
                                  setState(() => _emojis.removeAt(i)),
                            ),
                        ],
                      ),
                      Text(
                        name == null
                            ? l10n.stickerEmojisHint(maxStickerEmojis)
                            : ':$name:',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: name == null
                              ? null
                              : AppFont.monospaceFamily,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 280,
              child: EmojiPicker(
                onEmojiSelected: (_, emoji) => _add(emoji),
                config: Config(
                  locale: Localizations.localeOf(context),
                  emojiViewConfig: EmojiViewConfig(
                    noRecents: const NoRecent(),
                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  ),
                  bottomActionBarConfig: const BottomActionBarConfig(
                    enabled: false,
                  ),
                  searchViewConfig: SearchViewConfig(
                    customSearchView: EmojiSearchView.new,
                    backgroundColor: theme.colorScheme.surface,
                    buttonIconColor: theme.colorScheme.primary,
                    hintText: l10n.search,
                  ),
                  categoryViewConfig: CategoryViewConfig(
                    initCategory: Category.SMILEYS,
                    recentTabBehavior: RecentTabBehavior.NONE,
                    extraTab: CategoryExtraTab.SEARCH,
                    iconColor: theme.colorScheme.primary.withAlpha(128),
                    iconColorSelected: theme.colorScheme.primary,
                    indicatorColor: theme.colorScheme.primary,
                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.skippable ? l10n.skip : l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_emojis),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}
