// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/config/app_config.dart';
import 'package:hermes/pages/chat/events/video_player.dart';
import 'package:hermes/pages/chat_search/search_footer.dart';
import 'package:hermes/pages/image_viewer/image_viewer.dart';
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
  final bool endReached, isLoading;
  final bool hasError;
  final DateTime? searchedUntil;

  const ChatSearchImagesTab({
    required this.room,
    required this.events,
    required this.onStartSearch,
    required this.endReached,
    required this.isLoading,
    required this.searchedUntil,
    this.hasError = false,
    this.onCancel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(AppConfig.borderRadius / 2);
    final theme = Theme.of(context);
    final eventsByMonth = <DateTime, List<Event>>{};
    for (final event in events) {
      final month = DateTime(
        event.originServerTs.year,
        event.originServerTs.month,
      );
      eventsByMonth.putIfAbsent(month, () => []).add(event);
    }
    const padding = 8.0;
    return CustomScrollView(
      key: const PageStorageKey('chat_search_gallery'),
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
                final mediaTile = event.messageType == MessageTypes.Video
                    ? Material(
                        clipBehavior: Clip.hardEdge,
                        borderRadius: borderRadius,
                        child: LayoutBuilder(
                          builder: (context, constraints) => EventVideoPlayer(
                            event,
                            maxDimension: constraints.maxWidth,
                            autoplay: false,
                          ),
                        ),
                      )
                    : InkWell(
                        onTap: () => showDialog(
                          context: context,
                          builder: (_) =>
                              ImageViewer(event, outerContext: context),
                        ),
                        borderRadius: borderRadius,
                        child: Material(
                          clipBehavior: Clip.hardEdge,
                          borderRadius: borderRadius,
                          child: MxcImage(
                            event: event,
                            width: 128,
                            height: 128,
                            fit: BoxFit.cover,
                            animated: true,
                            isThumbnail: true,
                          ),
                        ),
                      );
                return Stack(
                  children: [
                    Positioned.fill(child: mediaTile),
                    Positioned(
                      top: 0,
                      right: 0,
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
                );
              },
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: SearchFooter(
            searchedUntil: searchedUntil,
            endReached: endReached,
            isLoading: isLoading,
            hasError: hasError,
            onStartSearch: onStartSearch,
            onCancel: onCancel,
          ),
        ),
      ],
    );
  }
}
