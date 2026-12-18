// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:archive/archive.dart'
    if (dart.library.io) 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/client_manager.dart';
import 'package:hermes/utils/emote_pack_copy.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:hermes/utils/file_selector.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:hermes/utils/sticker_names.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:http/http.dart' hide Client;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

import '../../widgets/matrix.dart';
import 'emote_pack_target_dialog.dart';
import 'import_archive_dialog.dart';
import 'settings_emotes_view.dart';
import 'sticker_emoji_dialog.dart';

class EmotesSettings extends StatefulWidget {
  final String? roomId;
  final String? initialStateKey;
  const EmotesSettings({required this.roomId, this.initialStateKey, super.key});

  @override
  EmotesSettingsController createState() => EmotesSettingsController();
}

class EmotesSettingsController extends State<EmotesSettings> {
  late final Room? room;

  String? stateKey;

  List<String>? get packKeys {
    final room = this.room;
    if (room == null) return null;
    final keys = room.states['im.ponies.room_emotes']?.keys.toList() ?? [];
    keys.sort();
    return keys;
  }

  @override
  void initState() {
    super.initState();
    room = widget.roomId != null
        ? Matrix.of(context).client.getRoomById(RoomId(widget.roomId!))
        : null;
    final initialStateKey = widget.initialStateKey;
    setStateKey(
      packKeys?.contains(initialStateKey) == true
          ? initialStateKey
          : packKeys?.firstOrNull,
      reset: false,
    );
  }

  void setStateKey(String? key, {reset = true}) {
    stateKey = key;

    final event = key == null
        ? null
        : room?.getState('im.ponies.room_emotes', key);
    final eventPack = event?.content.tryGetMap<String, Object?>('pack');
    packDisplayNameController.text =
        eventPack?.tryGet<String>('display_name') ?? '';
    packAttributionController.text =
        eventPack?.tryGet<String>('attribution') ?? '';
    if (reset) resetAction();
  }

  bool showSave = false;

  ImagePackContent _getPack() {
    final client = Matrix.of(context).client;
    final event =
        (room != null
            ? room!.getState('im.ponies.room_emotes', stateKey ?? '')
            : client.accountData['im.ponies.user_emotes']) ??
        BasicEvent(type: 'm.dummy', content: {});
    // make sure we work on a *copy* of the event
    return BasicEvent.fromJson(event.toJson()).parsedImagePackContent;
  }

  ImagePackContent? _pack;

  ImagePackContent? get pack {
    if (_pack != null) {
      return _pack;
    }
    _pack = _getPack();
    return _pack;
  }

  Future<void> save(BuildContext context) async {
    if (readonly) {
      return;
    }
    final client = Matrix.of(context).client;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => room != null
          ? client.setRoomStateWithKey(
              room!.id,
              'im.ponies.room_emotes',
              stateKey ?? '',
              pack!.toJson(),
            )
          : client.setAccountData(
              client.userID!,
              'im.ponies.user_emotes',
              pack!.toJson(),
            ),
    );
    if (!result.isError) {
      setState(() {
        showSave = false;
      });
    }
  }

  Future<void> setIsGloballyActive(bool active) async {
    final room = this.room;
    if (room == null) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => setEmotePackEnabled(Matrix.of(context).client, (
        roomId: room.id,
        stateKey: stateKey ?? '',
      ), active),
    );
    if (mounted) setState(() {});
  }

  final TextEditingController packDisplayNameController =
      TextEditingController();

  final TextEditingController packAttributionController =
      TextEditingController();

  void removeImageAction(String oldImageCode) => setState(() {
    pack!.images.remove(oldImageCode);
    showSave = true;
  });

  void toggleUsage(String imageCode, ImagePackUsage usage) {
    setState(() {
      final usages = pack!.images[imageCode]!.usage ??= List.from(
        ImagePackUsage.values,
      );
      if (!usages.remove(usage)) usages.add(usage);
      showSave = true;
    });
  }

  void submitDisplaynameAction() {
    if (readonly) return;
    packDisplayNameController.text = packDisplayNameController.text.trim();
    final input = packDisplayNameController.text;

    setState(() {
      pack!.pack.displayName = input;
      showSave = true;
    });
  }

  void submitAttributionAction() {
    if (readonly) return;
    packAttributionController.text = packAttributionController.text.trim();
    final input = packAttributionController.text;

    setState(() {
      pack!.pack.attribution = input;
      showSave = true;
    });
  }

  void submitImageAction(
    String oldImageCode,
    ImagePackImageContent image,
    TextEditingController controller,
  ) {
    controller.text = controller.text.trim().replaceAll(' ', '-');
    if (controller.text == oldImageCode) return;
    final imageCode = uniqueStickerName(
      controller.text,
      pack!.images.keys.where((k) => k != oldImageCode),
    );
    controller.text = imageCode;
    if (!RegExp(r'^[-\w]+$').hasMatch(imageCode)) {
      controller.text = oldImageCode;
      showOkAlertDialog(
        useRootNavigator: false,
        context: context,
        title: L10n.of(context).emoteInvalid,
        okLabel: L10n.of(context).ok,
      );
      return;
    }
    setState(() {
      _renameImage(oldImageCode, imageCode);
      showSave = true;
    });
  }

  void _renameImage(String oldImageCode, String newImageCode) {
    if (oldImageCode == newImageCode) return;
    pack!.images = {
      for (final entry in pack!.images.entries)
        entry.key == oldImageCode ? newImageCode : entry.key: entry.value,
    };
  }

  void _setEmojis(
    String imageCode,
    List<String> emojis, {
    required bool rename,
  }) {
    pack!.images[imageCode]!.body = emojis.isEmpty ? null : emojis.join();
    final name = emojiStickerName(emojis);
    if (!rename || name == null) return;
    _renameImage(
      imageCode,
      uniqueStickerName(name, pack!.images.keys.where((k) => k != imageCode)),
    );
  }

  Future<void> chooseEmojis(String imageCode) async {
    final image = pack!.images[imageCode]!;
    final current = stickerEmojis(image.body);
    final emojis = await showDialog<List<String>>(
      context: context,
      useRootNavigator: false,
      builder: (_) =>
          StickerEmojiDialog(image: image.url, initial: current ?? const []),
    );
    if (emojis == null || !mounted) return;
    if (emojis.isEmpty && current == null) return;
    setState(() {
      _setEmojis(
        imageCode,
        emojis,
        rename: isEmojiStickerName(imageCode, current),
      );
      showSave = true;
    });
  }

  void useEmojiName(String imageCode) {
    final emojis = stickerEmojis(pack!.images[imageCode]?.body);
    if (emojis == null) return;
    setState(() {
      _setEmojis(imageCode, emojis, rename: true);
      showSave = true;
    });
  }

  bool isGloballyActive(Client? client) =>
      room != null &&
      client!.accountData['im.ponies.emote_rooms']?.content
              .tryGetMap<String, Object?>('rooms')
              ?.tryGetMap<String, Object?>(room!.id)
              ?.tryGetMap<String, Object?>(stateKey ?? '') !=
          null;

  bool get readonly =>
      room != null &&
      room?.canChangeStateEvent('im.ponies.room_emotes') == false;

  void resetAction() {
    setState(() {
      _pack = _getPack();
      showSave = false;
    });
  }

  Future<void> createImagePack() async {
    final room = this.room;
    if (room == null) throw Exception('Cannot create image pack without room');

    final input = await showTextInputDialog(
      context: context,
      title: L10n.of(context).newStickerPack,
      hintText: L10n.of(context).name,
      okLabel: L10n.of(context).create,
      autofocusField: true,
    );
    final name = input?.trim();
    if (name == null || name.isEmpty) return;
    if (!mounted) return;

    final keyName = name.toLowerCase().replaceAll(' ', '_');

    if (packKeys?.contains(name) ?? false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L10n.of(context).stickerPackNameAlreadyExists)),
      );
      return;
    }

    await showFutureLoadingDialog(
      context: context,
      future: () => room.client.setRoomStateWithKey(
        room.id,
        'im.ponies.room_emotes',
        keyName,
        {
          'images': {},
          'pack': {'display_name': name},
        },
      ),
    );
    if (!mounted) return;
    setState(() {});
    await room.client.oneShotSync();
    if (!mounted) return;
    setState(() {});
  }

  Future<void> saveAction() async {
    await save(context);
    setState(() {
      showSave = false;
    });
  }

  Future<void> changePackAvatar() async {
    if (readonly) return;
    final client = Matrix.of(context).client;
    final picked = await selectFiles(context, type: FileType.image);
    if (picked.isEmpty || !mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        var file = MatrixImageFile(
          bytes: await picked.single.readAsBytes(),
          name: picked.single.name,
        );
        file =
            await file.generateThumbnail(
              nativeImplementations: ClientManager.nativeImplementations,
            ) ??
            file;
        return client.uploadContent(
          file.bytes,
          filename: file.name,
          contentType: file.mimeType,
        );
      },
    );
    final uri = result.result;
    if (uri == null || !mounted) return;
    setState(() {
      pack!.pack.avatarUrl = uri;
      showSave = true;
    });
  }

  Future<void> createStickers() async {
    final matrix = Matrix.of(context);
    final pickedFiles = await selectFiles(
      context,
      type: FileType.image,
      allowMultiple: true,
    );
    if (pickedFiles.isEmpty) return;
    if (!mounted) return;

    final created = <(String, Uri)>[];
    await showFutureLoadingDialog(
      context: context,
      futureWithProgress: (setProgress) async {
        for (final (i, pickedFile) in pickedFiles.indexed) {
          setProgress(i / pickedFiles.length);
          var file = MatrixImageFile(
            bytes: await pickedFile.readAsBytes(),
            name: pickedFile.name,
          );
          file =
              await file.generateThumbnail(
                nativeImplementations: ClientManager.nativeImplementations,
              ) ??
              file;
          final uri = await matrix.client.uploadContent(
            file.bytes,
            filename: file.name,
            contentType: file.mimeType,
          );

          setState(() {
            final info = <String, dynamic>{...file.info};
            // normalize width / height to 256, required for stickers
            if (info['w'] is int && info['h'] is int) {
              final ratio = info['w'] / info['h'];
              if (info['w'] > info['h']) {
                info['w'] = 256;
                info['h'] = (256.0 / ratio).round();
              } else {
                info['h'] = 256;
                info['w'] = (ratio * 256.0).round();
              }
            }
            final imageCode = uniqueStickerName(
              pickedFile.name.split('.').first,
              pack!.images.keys,
            );
            pack!.images[imageCode] = ImagePackImageContent.fromJson(
              <String, dynamic>{'url': uri.toString(), 'info': info},
            );
            created.add((imageCode, uri));
          });
        }
      },
    );

    setState(() {
      showSave = true;
    });

    for (final (imageCode, uri) in created) {
      if (!mounted) return;
      final emojis = await showDialog<List<String>>(
        context: context,
        useRootNavigator: false,
        builder: (_) => StickerEmojiDialog(image: uri, skippable: true),
      );
      if (emojis == null || emojis.isEmpty || !mounted) continue;
      setState(() => _setEmojis(imageCode, emojis, rename: true));
    }
  }

  @override
  void dispose() {
    packDisplayNameController.dispose();
    packAttributionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EmotesSettingsView(this);
  }

  Future<void> importEmojiZip() async {
    final result = await selectFiles(context, type: FileType.any);

    if (result.isEmpty) return;

    final buffer = InputMemoryStream(await result.single.readAsBytes());

    final archive = ZipDecoder().decodeStream(buffer);
    if (!mounted) return;

    await showDialog(
      context: context,
      // breaks [Matrix.of] calls otherwise
      useRootNavigator: false,
      builder: (context) =>
          ImportEmoteArchiveDialog(controller: this, archive: archive),
    );
    setState(() {});
  }

  Future<void> copyPackTo({required bool move}) async {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final source = _getPack();
    final sourceRoom = room;
    final sourceKey = stateKey ?? '';
    final target = await showDialog<EmotePackTarget>(
      context: context,
      useRootNavigator: false,
      builder: (_) => EmotePackTargetDialog(
        client: client,
        sourceRoomId: sourceRoom?.id,
        sourceStateKey: sourceRoom == null ? null : sourceKey,
      ),
    );
    if (target == null || !mounted) return;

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
      if (newName == null || newName.isEmpty || !mounted) return;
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
    var merged = mergeEmotePack(
      source: source,
      target: existing == null ? null : Map.of(existing),
    );
    final packInfo = {...?merged.content.tryGetMap<String, Object?>('pack')};
    final sourceAvatar = sourceRoom?.avatar;
    if (existing == null && sourceAvatar != null) {
      packInfo['avatar_url'] ??= sourceAvatar.toString();
    }
    if (newName != null) packInfo['display_name'] = newName;
    merged = (
      content: {...merged.content, 'pack': packInfo},
      copied: merged.copied,
    );
    final emptied = {...source.toJson(), 'images': <String, Object?>{}};
    final sourceRef = sourceRoom == null
        ? null
        : (roomId: sourceRoom.id, stateKey: sourceKey);

    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        if (targetRoom == null) {
          await client.setAccountData(
            client.userID!,
            'im.ponies.user_emotes',
            merged.content,
          );
        } else {
          await client.setRoomStateWithKey(
            targetRoom.id,
            'im.ponies.room_emotes',
            targetKey!,
            merged.content,
          );
        }
        if (!move) return;
        if (sourceRoom == null) {
          await client.setAccountData(
            client.userID!,
            'im.ponies.user_emotes',
            emptied,
          );
        } else {
          await client.setRoomStateWithKey(
            sourceRoom.id,
            'im.ponies.room_emotes',
            sourceKey,
            emptied,
          );
        }
        if (sourceRef == null) return;
        if (targetRoom != null &&
            enabledEmotePacks(client).contains(sourceRef)) {
          await setEmotePackEnabled(client, (
            roomId: targetRoom.id,
            stateKey: targetKey!,
          ), true);
        }
        await forgetEmotePack(client, sourceRef);
      },
    );
    if (result.isError || !mounted) return;

    final targetName = targetRoom == null
        ? l10n.myEmotePack
        : newName ?? emotePackName(targetRoom, targetKey!);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.emotePackCopied(merged.copied, targetName))),
    );
    if (move) {
      setState(() {
        _pack = ImagePackContent.fromJson(emptied);
        showSave = false;
      });
    }
  }

  Future<void> exportAsZip() async {
    final client = Matrix.of(context).client;

    final result = await showFutureLoadingDialog<MatrixFile>(
      context: context,
      future: () async {
        final pack = _getPack();
        final archive = Archive();
        for (final entry in pack.images.entries) {
          final emote = entry.value;
          final mimeType = emote.info?.tryGet<String>('mimetype');
          final fileType = mimeType == null
              ? null
              : extensionFromMime(mimeType);
          final name = '${entry.key}.${fileType ?? 'png'}';
          final url = await emote.url.getDownloadUri(client);
          final response = await get(
            url,
            headers: {'authorization': 'Bearer ${client.accessToken}'},
          );

          archive.addFile(
            ArchiveFile(name, response.bodyBytes.length, response.bodyBytes),
          );
        }
        final fileName =
            '${pack.pack.displayName ?? client.userID?.localpart ?? 'emotes'}.zip';
        final output = ZipEncoder().encode(archive);

        return MatrixFile(name: fileName, bytes: Uint8List.fromList(output));
      },
    );
    final file = result.result;
    if (file == null) return;
    if (!mounted) return;
    file.save(context);
  }
}
