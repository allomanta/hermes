// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:async/async.dart' as async;
import 'package:flutter/foundation.dart';
import 'package:hermes/utils/opened_file_cache.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/size_string.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

import 'matrix_file_extension.dart';

extension LocalizedBody on Event {
  Future<async.Result<MatrixFile?>> _getFile(BuildContext context) =>
      showFutureLoadingDialog(
        context: context,
        futureWithProgress: (onProgress) {
          final fileSize = infoMap['size'] is int
              ? infoMap['size'] as int
              : null;
          return downloadAndDecryptAttachment(
            onDownloadProgress: fileSize == null
                ? null
                : (bytes) => onProgress(bytes / fileSize),
          );
        },
      );

  Future<void> saveFile(BuildContext context) async {
    final matrixFile = await _getFile(context);
    if (!context.mounted) return;

    matrixFile.result?.save(context);
  }

  bool get isPdf =>
      attachmentMimetype == 'application/pdf' ||
      (content.tryGet<String>('filename') ?? body).toLowerCase().endsWith(
        '.pdf',
      );

  bool get opensInOtherApp =>
      isPdf && (PlatformInfos.isMobile || PlatformInfos.isMacOS);

  Future<void> openFile(BuildContext context) async {
    if (!opensInOtherApp) return saveFile(context);
    final matrixFile = (await _getFile(context)).result;
    if (matrixFile == null || !context.mounted) return;
    var fileName = content.tryGet<String>('filename') ?? body;
    if (!fileName.toLowerCase().endsWith('.pdf')) fileName += '.pdf';
    final cache = Directory(
      join((await getTemporaryDirectory()).path, 'opened_files'),
    );
    final file = await writeFileToOpen(
      cache,
      eventId: eventId,
      fileName: fileName,
      bytes: matrixFile.bytes,
    );
    final result = await OpenFile.open(file.path, type: 'application/pdf');
    if (result.type == ResultType.done || !context.mounted) return;
    Logs().w('Unable to open file: ${result.type} ${result.message}');
    await matrixFile.save(context);
  }

  Future<void> shareFile(BuildContext context) async {
    final matrixFile = await _getFile(context);
    if (!context.mounted) return;

    matrixFile.result?.share(context);
  }

  bool get isAttachmentSmallEnough =>
      infoMap['size'] is int &&
      (infoMap['size'] as int) < room.client.database.maxFileSize;

  bool get isThumbnailSmallEnough =>
      thumbnailInfoMap['size'] is int &&
      (thumbnailInfoMap['size'] as int) < room.client.database.maxFileSize;

  bool get showThumbnail =>
      [
        MessageTypes.Image,
        MessageTypes.Sticker,
        MessageTypes.Video,
      ].contains(messageType) &&
      (kIsWeb ||
          isAttachmentSmallEnough ||
          isThumbnailSmallEnough ||
          (content['url'] is String));

  String? get sizeString => content
      .tryGetMap<String, Object?>('info')
      ?.tryGet<int>('size')
      ?.sizeString;
}
