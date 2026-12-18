import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/adaptive_bottom_sheet.dart';
import 'package:hermes/utils/backfill_service.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/emoji_search_view.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/layouts/max_width_body.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:hermes/widgets/settings_switch_list_tile.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_chat.dart';

class SettingsChatView extends StatelessWidget {
  final SettingsChatController controller;
  const SettingsChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).chat),
        automaticallyImplyLeading: !PantheonThemes.isColumnMode(context),
        centerTitle: PantheonThemes.isColumnMode(context),
      ),
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          child: Column(
            children: [
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).alwaysShowNavigationRail,
                subtitle: L10n.of(context).alwaysShowNavigationRailDescription,
                setting: AppSettings.alwaysShowNavigationRail,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).searchBarAtBottom,
                subtitle: L10n.of(context).searchBarAtBottomDescription,
                setting: AppSettings.chatListSearchAtBottom,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).enableFullScreenSwipe,
                subtitle: L10n.of(context).enableFullScreenSwipeDescription,
                setting: AppSettings.swipePopEnableFullScreenDrag,
              ),
              ListTile(
                title: Text(L10n.of(context).swipeDuration),
                subtitle: Text(L10n.of(context).swipeDuration),
                trailing: Text('${controller.swipeDurationMs.round()} ms'),
              ),
              Slider.adaptive(
                min: 120,
                max: 600,
                divisions: 24,
                value: controller.swipeDurationMs.clamp(120, 600).toDouble(),
                onChanged: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.updateSwipeDuration
                    : null,
                onChangeEnd: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.saveSwipeDuration
                    : null,
              ),
              ListTile(
                title: Text(L10n.of(context).swipeDistance),
                subtitle: Text(L10n.of(context).swipeDistanceDescription),
                trailing: Text(
                  '${(controller.swipeMinimumDragFraction * 100).round()}%',
                ),
              ),
              Slider.adaptive(
                min: 0.05,
                max: 1.0,
                divisions: 19,
                value: controller.swipeMinimumDragFraction
                    .clamp(0.05, 1.0)
                    .toDouble(),
                onChanged: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.updateSwipeMinimumDragFraction
                    : null,
                onChangeEnd: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.saveSwipeMinimumDragFraction
                    : null,
              ),
              ListTile(
                title: Text(L10n.of(context).swipeVelocity),
                subtitle: Text(L10n.of(context).swipeVelocityDescription),
                trailing: Text(
                  '${controller.swipeVelocityThreshold.round()} px/s',
                ),
              ),
              Slider.adaptive(
                min: 50,
                max: 2000,
                divisions: 39,
                value: controller.swipeVelocityThreshold
                    .clamp(50.0, 2000.0)
                    .toDouble(),
                onChanged: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.updateSwipeVelocityThreshold
                    : null,
                onChangeEnd: AppSettings.swipePopEnableFullScreenDrag.value
                    ? controller.saveSwipeVelocityThreshold
                    : null,
              ),
              Divider(color: theme.dividerColor),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).formattedMessages,
                subtitle: L10n.of(context).formattedMessagesDescription,
                setting: AppSettings.renderHtml,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideRedactedMessages,
                subtitle: L10n.of(context).hideRedactedMessagesBody,
                setting: AppSettings.hideRedactedEvents,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideRoomsInSpaces,
                setting: AppSettings.hideRoomsInSpaces,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideInvalidOrUnknownMessageFormats,
                setting: AppSettings.hideUnknownEvents,
              ),
              if (PlatformInfos.isMobile)
                SettingsSwitchListTile.adaptive(
                  title: L10n.of(context).autoplayImages,
                  setting: AppSettings.autoplayImages,
                ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).sendOnEnter,
                setting: AppSettings.sendOnEnter,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).sendLoneEmoteAsSticker,
                subtitle: L10n.of(context).sendLoneEmoteAsStickerDescription,
                setting: AppSettings.sendLoneEmoteAsSticker,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).swipeRightToLeftToReply,
                setting: AppSettings.swipeRightToLeftToReply,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).showThumbnailsInTimeline,
                setting: AppSettings.showThumbnailsInTimeline,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).doubleTapToReact,
                subtitle: L10n.of(context).doubleTapToReactDescription,
                setting: AppSettings.doubleTapToReact,
                onChanged: (_) => controller.updateState(),
              ),
              if (AppSettings.doubleTapToReact.value)
                ListTile(
                  title: Text(L10n.of(context).doubleTapReaction),
                  trailing: Text(
                    AppSettings.doubleTapReaction.value,
                    style: const TextStyle(fontSize: 24),
                  ),
                  onTap: () async {
                    final emoji = await showAdaptiveBottomSheet<String>(
                      context: context,
                      builder: (context) => Scaffold(
                        appBar: AppBar(
                          title: Text(L10n.of(context).doubleTapReaction),
                          leading: CloseButton(
                            onPressed: () => Navigator.of(context).pop(null),
                          ),
                        ),
                        body: SizedBox(
                          height: double.infinity,
                          child: EmojiPicker(
                            onEmojiSelected: (_, emoji) =>
                                Navigator.of(context).pop(emoji.emoji),
                            config: Config(
                              locale: Localizations.localeOf(context),
                              emojiViewConfig: const EmojiViewConfig(
                                backgroundColor: Colors.transparent,
                              ),
                              bottomActionBarConfig:
                                  const BottomActionBarConfig(enabled: false),
                              searchViewConfig: SearchViewConfig(
                                customSearchView: EmojiSearchView.new,
                                backgroundColor: theme.colorScheme.surface,
                                buttonIconColor: theme.colorScheme.primary,
                                hintText: L10n.of(context).search,
                              ),
                              categoryViewConfig: CategoryViewConfig(
                                extraTab: CategoryExtraTab.SEARCH,
                                initCategory: Category.SMILEYS,
                                backspaceColor: theme.colorScheme.primary,
                                iconColor: theme.colorScheme.primary.withAlpha(
                                  128,
                                ),
                                iconColorSelected: theme.colorScheme.primary,
                                indicatorColor: theme.colorScheme.primary,
                                backgroundColor: theme.colorScheme.surface,
                              ),
                              skinToneConfig: SkinToneConfig(
                                dialogBackgroundColor: Color.lerp(
                                  theme.colorScheme.surface,
                                  theme.colorScheme.primaryContainer,
                                  0.75,
                                )!,
                                indicatorColor: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    if (emoji != null) {
                      await AppSettings.doubleTapReaction.setItem(emoji);
                      controller.updateState();
                    }
                  },
                ),
              // Backfill all chats action (text-only; media lazy-loads as usual)
              const Divider(),
              ListTile(
                title: const Text('Backfill all chats (text only)'),
                subtitle: const Text(
                  'Fetch older messages for every joined room. Media is not downloaded.',
                ),
                leading: const Icon(Icons.download_outlined),
                onTap: () async {
                  final confirm = await showOkCancelAlertDialog(
                    context: context,
                    title: 'Backfill all chats?',
                    message:
                        'This may take a while and increase local storage usage. Continue?',
                    okLabel: L10n.of(context).ok,
                    cancelLabel: L10n.of(context).cancel,
                  );
                  if (confirm != OkCancelResult.ok) return;

                  final client = Matrix.of(context).client;
                  var cancelled = false;
                  final result = await showFutureLoadingDialog(
                    context: context,
                    futureWithProgress: (setProgress) =>
                        BackfillService.backfillAllChats(
                          isCancelled: () => cancelled,
                          client,
                          setProgress: setProgress,
                          perRequest: 200,
                          maxPerRoom: 2000,
                        ),
                    title: 'Backfilling chats…',
                    onCancel: () => cancelled = true,
                  );

                  if (!context.mounted) return;
                  final theme = Theme.of(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        result.isError
                            ? 'Backfill stopped'
                            : 'Backfill complete',
                      ),
                      backgroundColor: theme.colorScheme.secondaryContainer,
                      showCloseIcon: true,
                    ),
                  );
                },
              ),
              Divider(color: theme.dividerColor),
              ListTile(
                title: Text(
                  L10n.of(context).customEmojisAndStickers,
                  style: TextStyle(
                    color: theme.colorScheme.secondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ListTile(
                title: Text(L10n.of(context).customEmojisAndStickers),
                subtitle: Text(L10n.of(context).customEmojisAndStickersBody),
                onTap: () => context.go('/rooms/settings/chat/emotes'),
                trailing: const Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Icon(Icons.chevron_right_outlined),
                ),
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).openStickersByDefault,
                subtitle: L10n.of(context).openStickersByDefaultDescription,
                setting: AppSettings.openStickersByDefault,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
