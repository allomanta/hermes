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

  bool get isGif =>
      isGifVideo ||
      ((messageType == MessageTypes.Image ||
              messageType == MessageTypes.Video) &&
          infoMap['mimetype'] == 'image/gif');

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
    return VideoPlayerController.file(
      await writeVideoFile(
        '${tempDir.path}/${fileName}_${videoFile.name}',
        videoFile.bytes,
      ),
    );
  }
}

final _videoFileWrites = <String, Future<File>>{};

@visibleForTesting
Future<File> writeVideoFile(String path, Uint8List bytes) =>
    _videoFileWrites[path] ??=
        () async {
          final file = File(path);
          if (!await file.exists()) {
            final part = File(
              '$path.${DateTime.now().microsecondsSinceEpoch}.part',
            );
            await part.writeAsBytes(bytes, flush: true);
            await part.rename(path);
          }
          return file;
        }().whenComplete(() {
          _videoFileWrites.remove(path);
        });
