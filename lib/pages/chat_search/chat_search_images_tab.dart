// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/config/app_config.dart';
import 'package:hermes/pages/chat/events/video_player.dart';
import 'package:hermes/pages/chat_search/search_footer.dart';
import 'package:hermes/pages/image_viewer/image_viewer.dart';
import 'package:hermes/widgets/blur_hash.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ChatSearchImagesTab extends StatelessWidget {
  final Room room;
  final List<Event> events;
  final void Function() onStartSearch;
  final void Function()? onCancel;
  final Object? autoLoadKey;
  final bool localExhausted;
  final bool endReached, isLoading;
  final bool hasError;
  final DateTime? searchedUntil;
  final String storageKey;
  final BoxFit fit;

  const ChatSearchImagesTab({
    required this.room,
    required this.events,
    required this.onStartSearch,
    required this.endReached,
    required this.isLoading,
    required this.searchedUntil,
    this.hasError = false,
    this.storageKey = 'chat_search_gallery',
    this.fit = BoxFit.cover,
    this.onCancel,
    this.autoLoadKey,
    this.localExhausted = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(AppConfig.borderRadius / 4);
    final theme = Theme.of(context);
    final eventsByMonth = <DateTime, List<Event>>{};
    for (final event in events) {
      final month = DateTime(
        event.originServerTs.year,
        event.originServerTs.month,
      );
      eventsByMonth.putIfAbsent(month, () => []).add(event);
    }
    const padding = 2.0;
    return CustomScrollView(
      key: PageStorageKey(storageKey),
      slivers: [
        for (final month in eventsByMonth.entries) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Container(height: 1, color: theme.dividerColor),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      DateFormat.yMMMM(
                        Localizations.localeOf(context).languageCode,
                      ).format(month.key),
                      style: theme.textTheme.labelSmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    child: Container(height: 1, color: theme.dividerColor),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(padding),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: padding,
                crossAxisSpacing: padding,
              ),
              itemCount: month.value.length,
              itemBuilder: (context, index) {
                final event = month.value[index];
                final isVideo = event.messageType == MessageTypes.Video;
                return ClipRRect(
                  borderRadius: borderRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final blurHash = BlurHash(
                            blurhash:
                                event.infoMap.tryGet<String>(
                                  'xyz.amorgan.blurhash',
                                ) ??
                                EventVideoPlayer.fallbackBlurHash,
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                            fit: fit,
                          );
                          if (isVideo && !event.hasThumbnail) return blurHash;
                          return MxcImage(
                            event: event,
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                            fit: fit,
                            animated: !isVideo,
                            isThumbnail: true,
                            placeholder: (_) => blurHash,
                          );
                        },
                      ),
                      if (isVideo)
                        const Center(
                          child: Icon(
                            Icons.play_circle_outline,
                            color: Colors.white,
                            size: 32,
                            shadows: [Shadow(blurRadius: 4)],
                          ),
                        ),
                      Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: () => showDialog(
                            context: context,
                            builder: (_) =>
                                ImageViewer(event, outerContext: context),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton.filledTonal(
                          iconSize: 20,
                          constraints: const BoxConstraints(),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.chevron_right_outlined),
                          onPressed: () => Matrix.of(context).openEventInChat(
                            context,
                            roomId: room.id,
                            eventId: event.eventId,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
        SliverList.list(
          children: [
            SearchFooter(
              searchedUntil: searchedUntil,
              endReached: endReached,
              isLoading: isLoading,
              hasError: hasError,
              onStartSearch: onStartSearch,
              onCancel: onCancel,
              autoLoadKey: autoLoadKey,
              localExhausted: localExhausted,
            ),
          ],
        ),
      ],
    );
  }
}
