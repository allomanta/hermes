// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/utils/file_description.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_video_extension.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/url_launcher.dart';
import 'package:hermes/widgets/blur_hash.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:video_player/video_player.dart';

import '../../image_viewer/image_viewer.dart';

class EventVideoPlayer extends StatelessWidget {
  final Event event;
  final Timeline? timeline;
  final Color? textColor;
  final Color? linkColor;
  final double maxDimension;
  final bool autoplay;

  const EventVideoPlayer(
    this.event, {
    this.timeline,
    this.textColor,
    this.linkColor,
    this.maxDimension = 300,
    this.autoplay = true,
    super.key,
  });

  static const String fallbackBlurHash = 'L5H2EC=PM+yV0g-mq.wG9c010J}I';

  @override
  Widget build(BuildContext context) {
    final supportsVideoPlayer = PlatformInfos.supportsVideoPlayer;
    final playInline =
        autoplay &&
        supportsVideoPlayer &&
        event.isGifVideo &&
        AppSettings.autoplayImages.value &&
        AppSettings.showThumbnailsInTimeline.value;

    final blurHash =
        (event.infoMap as Map<String, dynamic>).tryGet<String>(
          'xyz.amorgan.blurhash',
        ) ??
        fallbackBlurHash;
    final fileDescription = event.fileDescription;
    final infoMap = event.content.tryGetMap<String, Object?>('info');
    final w = infoMap?.tryGet<int>('w');
    final h = infoMap?.tryGet<int>('h');
    final hasSize = w != null && h != null && w > 0 && h > 0;
    final videoWidth = hasSize ? w : maxDimension;
    final videoHeight = hasSize ? h : maxDimension;

    final modifier = max(videoWidth, videoHeight) / maxDimension;
    final width = videoWidth / modifier;
    final height = videoHeight / modifier;

    final durationInt = infoMap?.tryGet<int>('duration');
    final duration = durationInt == null
        ? null
        : Duration(milliseconds: durationInt);

    final thumbnail =
        event.hasThumbnail && AppSettings.showThumbnailsInTimeline.value
        ? MxcImage(
            event: event,
            cacheKey: event.transactionId ?? event.eventId,
            cacheName: event.room.id,
            isThumbnail: true,
            width: width,
            height: height,
            fit: BoxFit.cover,
            placeholder: (context) => BlurHash(
              blurhash: blurHash,
              width: width,
              height: height,
              fit: BoxFit.cover,
            ),
          )
        : BlurHash(
            blurhash: blurHash,
            width: width,
            height: height,
            fit: BoxFit.cover,
          );

    return Column(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Material(
          color: Colors.black,
          borderRadius: BorderRadius.circular(AppConfig.borderRadius),
          child: InkWell(
            onTap: () => supportsVideoPlayer
                ? showDialog(
                    context: context,
                    builder: (_) => ImageViewer(
                      event,
                      timeline: timeline,
                      outerContext: context,
                    ),
                  )
                : event.saveFile(context),
            borderRadius: BorderRadius.circular(AppConfig.borderRadius),
            child: SizedBox(
              width: width,
              height: height,
              child: Hero(
                tag: event.eventId,
                child: Stack(
                  children: [
                    if (playInline)
                      _InlineVideo(
                        event: event,
                        width: width,
                        height: height,
                        placeholder: thumbnail,
                      )
                    else
                      thumbnail,
                    if (!playInline)
                      Center(
                        child: CircleAvatar(
                          child: supportsVideoPlayer
                              ? const Icon(Icons.play_arrow_outlined)
                              : const Icon(Icons.file_download_outlined),
                        ),
                      ),
                    if (!playInline && duration != null)
                      Positioned(
                        bottom: 8,
                        left: 16,
                        child: Text(
                          '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
                          style: TextStyle(
                            color: Colors.white,
                            backgroundColor: Colors.black.withAlpha(32),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (fileDescription != null && textColor != null && linkColor != null)
          SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Linkify(
                text: fileDescription,
                textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                style: TextStyle(
                  color: textColor,
                  fontSize: AppConfig.messageFontSize,
                ),
                options: const LinkifyOptions(humanize: false),
                linkStyle: TextStyle(
                  color: linkColor,
                  fontSize: AppConfig.messageFontSize,
                  decoration: TextDecoration.underline,
                  decorationColor: linkColor,
                ),
                onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
              ),
            ),
          ),
      ],
    );
  }
}

class _InlineVideo extends StatefulWidget {
  final Event event;
  final double width;
  final double height;
  final Widget placeholder;

  const _InlineVideo({
    required this.event,
    required this.width,
    required this.height,
    required this.placeholder,
  });

  @override
  State<_InlineVideo> createState() => _InlineVideoState();
}

class _InlineVideoState extends State<_InlineVideo>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _disposed = false;
  ScrollPosition? _position;
  bool _onTop = true;
  bool _ticking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.of(context)?.isCurrent ?? true;
    _ticking = TickerMode.valuesOf(context).enabled;
    final position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _position)) {
      _position?.removeListener(_updatePlayback);
      _position = position?..addListener(_updatePlayback);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _updatePlayback());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _updatePlayback();

  bool get _isVisible {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return false;
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return true;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final visible = viewport.localToGlobal(Offset.zero) & viewport.size;
    return rect.overlaps(visible);
  }

  void _updatePlayback() {
    final controller = _controller;
    if (_disposed || !mounted || controller == null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final play =
        _onTop &&
        _ticking &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        _isVisible;
    if (play && !controller.value.isPlaying) {
      controller.play();
    } else if (!play && controller.value.isPlaying) {
      controller.pause();
    }
  }

  Future<void> _load() async {
    VideoPlayerController? controller;
    try {
      controller = await widget.event.loadVideoController();
      if (_disposed) {
        await controller.dispose();
        return;
      }
      await controller.initialize();
      await controller.setVolume(0);
      await controller.setLooping(widget.event.loopsVideo ?? true);
      if (_disposed) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      _updatePlayback();
    } catch (e, s) {
      Logs().d('Unable to play video inline', e, s);
      await controller?.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _position?.removeListener(_updatePlayback);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.placeholder;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}
