import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

extension EventVideoExtension on Event {
  bool _infoFlag(String key) => infoMap[key] == true;

  bool get isGifVideo =>
      messageType == MessageTypes.Video &&
      (_infoFlag('fi.mau.gif') || _infoFlag('fi.mau.autoplay'));

  bool? get loopsVideo =>
      infoMap.containsKey('fi.mau.loop') ? _infoFlag('fi.mau.loop') : null;

  bool get hidesVideoControls => _infoFlag('fi.mau.hide_controls');

  Future<VideoPlayerController> loadVideoController({
    void Function(int bytes)? onDownloadProgress,
  }) async {
    final videoFile = await downloadAndDecryptAttachment(
      onDownloadProgress: onDownloadProgress,
    );
    if (kIsWeb) {
      return VideoPlayerController.networkUrl(
        Uri.dataFromBytes(videoFile.bytes, mimeType: videoFile.mimeType),
      );
    }
    final tempDir = await getTemporaryDirectory();
    final fileName = Uri.encodeComponent(
      attachmentMxcUrl?.pathSegments.last ?? body,
    );
    final file = File('${tempDir.path}/${fileName}_${videoFile.name}');
    if (await file.exists() == false) {
      await file.writeAsBytes(videoFile.bytes);
    }
    return VideoPlayerController.file(file);
  }
}
