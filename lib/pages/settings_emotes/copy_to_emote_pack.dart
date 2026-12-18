import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/emote_pack_copy.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'emote_pack_target_dialog.dart';

Future<bool> copyToEmotePack(
  BuildContext context, {
  required Client client,
  required ImagePackContent source,
  Room? sourceRoom,
  String? sourceStateKey,
  bool fromOwnPack = false,
  Future<void> Function(Room? room, String stateKey)? afterCopy,
}) async {
  final l10n = L10n.of(context);
  final target = await showDialog<EmotePackTarget>(
    context: context,
    useRootNavigator: false,
    builder: (_) => EmotePackTargetDialog(
      client: client,
      sourceRoomId: sourceRoom?.id,
      sourceStateKey: sourceRoom == null ? null : sourceStateKey,
      fromOwnPack: fromOwnPack,
    ),
  );
  if (target == null || !context.mounted) return false;

  final targetRoom = target.room;
  var targetKey = target.stateKey;
  String? newName;
  if (targetRoom != null && targetKey == null) {
    newName = (await showTextInputDialog(
      context: context,
      title: l10n.newStickerPack,
      hintText: l10n.name,
      initialText: source.pack.displayName,
      okLabel: l10n.create,
      autofocusField: true,
    ))?.trim();
    if (newName == null || newName.isEmpty || !context.mounted) return false;
    targetKey = newEmotePackStateKey(
      newName,
      targetRoom.states['im.ponies.room_emotes']?.keys ?? const [],
    );
  }

  final existing = targetRoom == null
      ? client.accountData['im.ponies.user_emotes']?.content
      : newName != null
      ? null
      : targetRoom.getState('im.ponies.room_emotes', targetKey!)?.content;
  final merged = mergeEmotePack(
    source: source,
    target: existing == null ? null : Map.of(existing),
  );
  final packInfo = {...?merged.content.tryGetMap<String, Object?>('pack')};
  final sourceAvatar = sourceRoom?.avatar;
  if (existing == null && sourceAvatar != null) {
    packInfo['avatar_url'] ??= sourceAvatar.toString();
  }
  if (newName != null) packInfo['display_name'] = newName;
  final content = {...merged.content, 'pack': packInfo};

  final result = await showFutureLoadingDialog(
    context: context,
    future: () async {
      if (targetRoom == null) {
        await client.setAccountData(
          client.userID!,
          'im.ponies.user_emotes',
          content,
        );
      } else {
        await client.setRoomStateWithKey(
          targetRoom.id,
          'im.ponies.room_emotes',
          targetKey!,
          content,
        );
      }
      await afterCopy?.call(targetRoom, targetKey ?? '');
    },
  );
  if (result.isError || !context.mounted) return false;

  final targetName = targetRoom == null
      ? l10n.myEmotePack
      : newName ?? emotePackName(targetRoom, targetKey!);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.emotePackCopied(merged.copied, targetName))),
  );
  return true;
}
