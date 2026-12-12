import 'package:hermes/config/app_config.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_search/search_footer.dart';
import 'package:hermes/utils/date_time_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ChatSearchFilesTab extends StatelessWidget {
  final Room room;
  final List<Event> events;
  final void Function() onStartSearch;
  final void Function()? onCancel;
  final Object? autoLoadKey;
  final bool localExhausted;
  final bool endReached, isLoading;
  final bool hasError;
  final DateTime? searchedUntil;

  const ChatSearchFilesTab({
    required this.room,
    required this.events,
    required this.onStartSearch,
    required this.endReached,
    required this.isLoading,
    this.hasError = false,
    this.onCancel,
    this.autoLoadKey,
    this.localExhausted = false,
    super.key,
    required this.searchedUntil,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.all(8.0),
        itemCount: events.length + 1,
        itemBuilder: (context, i) {
          if (i == events.length) {
            return SearchFooter(
              searchedUntil: searchedUntil,
              endReached: endReached,
              isLoading: isLoading,
              hasError: hasError,
              onStartSearch: onStartSearch,
              onCancel: onCancel,
              autoLoadKey: autoLoadKey,
              localExhausted: localExhausted,
            );
          }
          final event = events[i];
          final filename =
              event.content.tryGet<String>('filename') ??
              event.content.tryGet<String>('body') ??
              L10n.of(context).unknownEvent('File');
          final filetype = (filename.contains('.')
              ? filename.split('.').last.toUpperCase()
              : event.content
                        .tryGetMap<String, Object?>('info')
                        ?.tryGet<String>('mimetype')
                        ?.toUpperCase() ??
                    'UNKNOWN');
          final sizeString = event.sizeString;
          final prevEvent = i > 0 ? events[i - 1] : null;
          final sameEnvironment =
              prevEvent != null &&
              prevEvent.originServerTs.sameEnvironment(event.originServerTs);
          return Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!sameEnvironment) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Container(height: 1, color: theme.dividerColor),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(
                          event.originServerTs.localizedTime(context),
                          style: theme.textTheme.labelSmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Container(height: 1, color: theme.dividerColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Material(
                  borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                  color: theme.colorScheme.onInverseSurface,
                  clipBehavior: Clip.hardEdge,
                  child: ListTile(
                    leading: event.hasThumbnail
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(
                              AppConfig.borderRadius / 4,
                            ),
                            child: MxcImage(
                              key: const Key('file_thumbnail'),
                              event: event,
                              width: 40,
                              height: 40,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                            ),
                          )
                        : Icon(
                            event.opensInOtherApp
                                ? Icons.picture_as_pdf_outlined
                                : Icons.file_present_outlined,
                          ),
                    title: Text(
                      filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('$sizeString | $filetype'),
                    onTap: () => event.openFile(context),
                    trailing: IconButton(
                      icon: const Icon(Icons.chevron_right_outlined),
                      onPressed: () => Matrix.of(context).openEventInChat(
                        context,
                        roomId: room.id,
                        eventId: event.eventId,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
