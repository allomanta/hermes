// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart' show Emoji;
import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/full_screen_composer.dart';
import 'package:hermes/pages/chat/recording_input_row.dart';
import 'package:hermes/pages/chat/recording_view_model.dart';
import 'package:hermes/utils/other_party_can_receive.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/hover_builder.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import 'chat.dart';
import 'input_bar.dart';

class ChatInputRow extends StatelessWidget {
  final ChatController controller;

  static const double height = 40.0;

  const ChatInputRow(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final openStickersByDefault = AppSettings.openStickersByDefault.value;
    final textMessageOnly =
        controller.sendController.text.isNotEmpty ||
        controller.replyEvent != null ||
        controller.editEvent != null;
    final hasText = controller.sendController.text.isNotEmpty;
    final suggestionEmojis = getDefaultEmojiLocale(
      AppSettings.emojiSuggestionLocale.value.isNotEmpty
          ? Locale(AppSettings.emojiSuggestionLocale.value)
          : Localizations.localeOf(context),
    ).fold(<Emoji>[], (emojis, category) => emojis..addAll(category.emoji));

    if (!controller.room.otherPartyCanReceiveMessages) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Text(
            L10n.of(context).otherPartyNotLoggedIn,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final selectedTextButtonStyle = TextButton.styleFrom(
      foregroundColor: theme.colorScheme.onTertiaryContainer,
    );

    return RecordingViewModel(
      builder: (context, recordingViewModel) {
        if (recordingViewModel.isRecording) {
          return RecordingInputRow(
            state: recordingViewModel,
            onSend: controller.onVoiceMessageSend,
          );
        }
        return Row(
          crossAxisAlignment: .end,
          mainAxisAlignment: .spaceBetween,
          children: controller.selectMode
              ? <Widget>[
                  if (controller.selectedEvents.every(
                    (event) => event.status == EventStatus.error,
                  ))
                    SizedBox(
                      height: height,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                        onPressed: controller.deleteErrorEventsAction,
                        child: Row(
                          children: <Widget>[
                            const Icon(Icons.delete_forever_outlined),
                            Text(L10n.of(context).delete),
                          ],
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: height,
                      child: TextButton(
                        style: selectedTextButtonStyle,
                        onPressed: controller.forwardEventsAction,
                        child: Row(
                          children: <Widget>[
                            const Icon(Icons.keyboard_arrow_left_outlined),
                            Text(L10n.of(context).forward),
                          ],
                        ),
                      ),
                    ),
                  controller.selectedEvents.length == 1
                      ? controller.selectedEvents.first
                                .getDisplayEvent(controller.timeline!)
                                .status
                                .isSent
                            ? SizedBox(
                                height: height,
                                child: TextButton(
                                  style: selectedTextButtonStyle,
                                  onPressed: controller.replyAction,
                                  child: Row(
                                    children: <Widget>[
                                      Text(L10n.of(context).reply),
                                      const Icon(Icons.keyboard_arrow_right),
                                    ],
                                  ),
                                ),
                              )
                            : SizedBox(
                                height: height,
                                child: TextButton(
                                  style: selectedTextButtonStyle,
                                  onPressed: controller.sendAgainAction,
                                  child: Row(
                                    children: <Widget>[
                                      Text(L10n.of(context).tryToSendAgain),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.send_outlined, size: 16),
                                    ],
                                  ),
                                ),
                              )
                      : const SizedBox.shrink(),
                ]
              : <Widget>[
                  const SizedBox(width: 8),
                  Container(
                    height: height,
                    width: 48,
                    alignment: Alignment.center,
                    child: IconButton(
                      tooltip: openStickersByDefault && !textMessageOnly
                          ? L10n.of(context).stickers
                          : L10n.of(context).emojis,
                      color: theme.colorScheme.onPrimaryContainer,
                      icon: Icon(
                        controller.showEmojiPicker
                            ? Icons.keyboard
                            : openStickersByDefault && !textMessageOnly
                            ? Icons.settings_system_daydream_outlined
                            : Icons.add_reaction_outlined,
                        key: ValueKey(controller.showEmojiPicker),
                      ),
                      onPressed: controller.emojiPickerAction,
                    ),
                  ),
                  if (Matrix.of(context).isMultiAccount &&
                      Matrix.of(context).hasComplexBundles &&
                      Matrix.of(context).currentBundle!.length > 1)
                    Container(
                      height: height,
                      width: 48,
                      alignment: Alignment.center,
                      child: _ChatAccountPicker(controller),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.0),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: height - 4,
                        ),
                        child: Center(
                          child: InputBar(
                            room: controller.room,
                            minLines: 1,
                            maxLines: 8,
                            autofocus: !PlatformInfos.isMobile,
                            keyboardType: TextInputType.multiline,
                            textInputAction:
                                AppSettings.sendOnEnter.value == true &&
                                    PlatformInfos.isMobile
                                ? TextInputAction.send
                                : null,
                            onSubmitted: controller.onInputBarSubmitted,
                            onSubmitImage: controller.sendImageFromClipBoard,
                            onStickerSelected: controller.editEvent != null
                                ? null
                                : (sticker) {
                                    controller.onInputBarChanged('');
                                    controller.sendSticker(context, sticker);
                                  },
                            focusNode: controller.inputFocus,
                            controller: controller.sendController,
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6.0,
                                vertical: 3.0,
                              ),
                              counter: const SizedBox.shrink(),
                              hintText: controller.room.encrypted
                                  ? L10n.of(context).encryptedMessage
                                  : L10n.of(context).unencryptedMessage,
                              hintMaxLines: 1,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              filled: false,
                            ),
                            onChanged: controller.onInputBarChanged,
                            suggestionEmojis: suggestionEmojis,
                          ),
                        ),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: PantheonThemes.animationDuration,
                    curve: PantheonThemes.animationCurve,
                    width: textMessageOnly && !hasText ? 0 : 40,
                    height: height,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(),
                    clipBehavior: Clip.hardEdge,
                    child: AnimatedSwitcher(
                      duration: PantheonThemes.animationDuration,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0.6, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: hasText
                          ? IconButton(
                              key: const ValueKey('open_composer'),
                              tooltip: L10n.of(context).fullScreenEditor,
                              icon: const Icon(Icons.open_in_full, size: 18),
                              color: theme.colorScheme.onPrimaryContainer,
                              onPressed: () =>
                                  controller.openFullScreenComposer(
                                    (focusNode) => InputBar(
                                      room: controller.room,
                                      expands: true,
                                      autofocus: true,
                                      keyboardType: TextInputType.multiline,
                                      textInputAction: TextInputAction.newline,
                                      onSubmitted: (_) {},
                                      onSubmitImage:
                                          controller.sendImageFromClipBoard,
                                      focusNode: focusNode,
                                      controller: controller.sendController,
                                      scrollPhysics:
                                          FullScreenComposer.scrollPhysics,
                                      optionsViewOpenDirection:
                                          OptionsViewOpenDirection.down,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(height: 1.5),
                                      decoration: InputDecoration(
                                        hintText: controller.room.encrypted
                                            ? L10n.of(context).encryptedMessage
                                            : L10n.of(
                                                context,
                                              ).unencryptedMessage,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        filled: false,
                                        counter: const SizedBox.shrink(),
                                      ),
                                      onChanged: controller.onInputBarChanged,
                                      suggestionEmojis: suggestionEmojis,
                                    ),
                                  ),
                            )
                          : textMessageOnly
                          ? const SizedBox.shrink(key: ValueKey('empty'))
                          : PopupMenuButton<AddPopupMenuActions>(
                              key: const ValueKey('attach_menu'),
                              useRootNavigator: true,
                              icon: const Icon(Icons.add_circle_outline),
                              iconColor: theme.colorScheme.onPrimaryContainer,
                              onSelected:
                                  controller.onAddPopupMenuButtonSelected,
                              itemBuilder: (BuildContext context) => [
                                if (PlatformInfos.isMobile)
                                  PopupMenuItem(
                                    value: AddPopupMenuActions.location,
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(
                                          Icons.gps_fixed_outlined,
                                        ),
                                      ),
                                      title: Text(
                                        L10n.of(context).shareLocation,
                                      ),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                PopupMenuItem(
                                  value: AddPopupMenuActions.poll,
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          theme.colorScheme.onPrimaryContainer,
                                      foregroundColor:
                                          theme.colorScheme.primaryContainer,
                                      child: const Icon(Icons.poll_outlined),
                                    ),
                                    title: Text(L10n.of(context).startPoll),
                                    contentPadding: const EdgeInsets.all(0),
                                  ),
                                ),
                                PopupMenuDivider(),
                                if (PlatformInfos.isMobile) ...[
                                  PopupMenuItem(
                                    value: AddPopupMenuActions.videoCamera,
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(
                                          Icons.videocam_outlined,
                                        ),
                                      ),
                                      title: Text(
                                        L10n.of(context).recordAVideo,
                                      ),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: AddPopupMenuActions.photoCamera,
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                        foregroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: const Icon(
                                          Icons.camera_alt_outlined,
                                        ),
                                      ),
                                      title: Text(L10n.of(context).takeAPhoto),
                                      contentPadding: const EdgeInsets.all(0),
                                    ),
                                  ),
                                  PopupMenuDivider(),
                                ],
                                PopupMenuItem(
                                  value: AddPopupMenuActions.video,
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          theme.colorScheme.onPrimaryContainer,
                                      foregroundColor:
                                          theme.colorScheme.primaryContainer,
                                      child: const Icon(Icons.movie_outlined),
                                    ),
                                    title: Text(L10n.of(context).sendVideo),
                                    contentPadding: const EdgeInsets.all(0),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: AddPopupMenuActions.image,
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          theme.colorScheme.onPrimaryContainer,
                                      foregroundColor:
                                          theme.colorScheme.primaryContainer,
                                      child: const Icon(Icons.image_outlined),
                                    ),
                                    title: Text(L10n.of(context).sendImage),
                                    contentPadding: const EdgeInsets.all(0),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: AddPopupMenuActions.file,
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          theme.colorScheme.onPrimaryContainer,
                                      foregroundColor:
                                          theme.colorScheme.primaryContainer,
                                      child: const Icon(
                                        Icons.attachment_outlined,
                                      ),
                                    ),
                                    title: Text(L10n.of(context).sendFile),
                                    contentPadding: const EdgeInsets.all(0),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  Container(
                    height: height,
                    width: height,
                    alignment: Alignment.center,
                    child:
                        PlatformInfos.platformCanRecord &&
                            !controller.sendController.text.isNotEmpty &&
                            controller.editEvent == null
                        ? HoverBuilder(
                            builder: (context, hovered) => IconButton(
                              tooltip: L10n.of(context).voiceMessage,
                              onPressed: hovered
                                  ? () => recordingViewModel.startRecording(
                                      controller.room,
                                    )
                                  : () => ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                          SnackBar(
                                            margin: EdgeInsets.only(
                                              bottom: height + 16,
                                              left: 16,
                                              right: 16,
                                              top: 16,
                                            ),
                                            showCloseIcon: true,
                                            content: Text(
                                              L10n.of(
                                                context,
                                              ).longPressToRecordVoiceMessage,
                                            ),
                                          ),
                                        ),
                              onLongPress: () => recordingViewModel
                                  .startRecording(controller.room),
                              style: IconButton.styleFrom(
                                backgroundColor: theme.bubbleColor,
                                foregroundColor: theme.onBubbleColor,
                              ),
                              icon: Icon(
                                hovered ? Icons.mic : Icons.mic_none_outlined,
                              ),
                            ),
                          )
                        : IconButton(
                            key: Key('send_button'),
                            tooltip: L10n.of(context).send,
                            onPressed: controller.send,
                            style: IconButton.styleFrom(
                              backgroundColor: theme.bubbleColor,
                              foregroundColor: theme.onBubbleColor,
                            ),
                            icon: const Icon(Icons.send_outlined),
                          ),
                  ),
                ],
        );
      },
    );
  }
}

class _ChatAccountPicker extends StatelessWidget {
  final ChatController controller;

  const _ChatAccountPicker(this.controller);

  void _popupMenuButtonSelected(String mxid, BuildContext context) {
    final client = Matrix.of(
      context,
    ).currentBundle!.firstWhere((cl) => cl!.userID == mxid, orElse: () => null);
    if (client == null) {
      Logs().w('Attempted to switch to a non-existing client $mxid');
      return;
    }
    controller.setSendingClient(client);
  }

  @override
  Widget build(BuildContext context) {
    final clients = controller.currentRoomBundle;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: FutureBuilder<Profile>(
        future: controller.sendingClient.fetchOwnProfile(),
        builder: (context, snapshot) => PopupMenuButton<String>(
          useRootNavigator: true,
          onSelected: (mxid) => _popupMenuButtonSelected(mxid, context),
          itemBuilder: (BuildContext context) => clients
              .map(
                (client) => PopupMenuItem(
                  value: client!.userID,
                  child: FutureBuilder<Profile>(
                    future: client.fetchOwnProfile(),
                    builder: (context, snapshot) => ListTile(
                      leading: Avatar(
                        mxContent: snapshot.data?.avatarUrl,
                        name:
                            snapshot.data?.displayName ??
                            client.userID!.localpart,
                        size: 20,
                      ),
                      title: Text(snapshot.data?.displayName ?? client.userID!),
                      contentPadding: const EdgeInsets.all(0),
                    ),
                  ),
                ),
              )
              .toList(),
          child: Avatar(
            mxContent: snapshot.data?.avatarUrl,
            name:
                snapshot.data?.displayName ??
                Matrix.of(context).client.userID!.localpart,
            size: 20,
          ),
        ),
      ),
    );
  }
}
