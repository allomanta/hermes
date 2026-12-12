import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/pages/chat/events/file_send_status_indicator.dart';
import 'package:hermes/utils/file_description.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:hermes/utils/url_launcher.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class MessageDownloadContent extends StatelessWidget {
  final Event event;
  final Color textColor;
  final Color linkColor;

  const MessageDownloadContent(
    this.event, {
    required this.textColor,
    required this.linkColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final filename = event.content.tryGet<String>('filename') ?? event.body;
    final filetype = (filename.contains('.')
        ? filename.split('.').last.toUpperCase()
        : event.content
                  .tryGetMap<String, Object?>('info')
                  ?.tryGet<String>('mimetype')
                  ?.toUpperCase() ??
              'UNKNOWN');
    final sizeString = event.sizeString ?? '?MB';
    final fileDescription = event.fileDescription;
    final fileSendingStatus = event.fileSendingStatus;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
            onTap: () => event.openFile(context),
            child: Container(
              width: 400,
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                spacing: 12,
                children: [
                  if (event.hasThumbnail)
                    ClipRRect(
                      key: const Key('file_thumbnail'),
                      borderRadius: BorderRadius.circular(
                        AppConfig.borderRadius / 2,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) => SizedBox(
                          width: constraints.maxWidth,
                          height: _thumbnailHeight(event, constraints.maxWidth),
                          child: MxcImage(
                            event: event,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    mainAxisSize: .min,
                    spacing: 16,
                    children: [
                      if (fileSendingStatus != null)
                        FileSendStatusIndicator(
                          fileSendingStatus: fileSendingStatus,
                        )
                      else
                        CircleAvatar(
                          backgroundColor: textColor.withAlpha(32),
                          child: Icon(
                            event.opensInOtherApp
                                ? Icons.picture_as_pdf_outlined
                                : Icons.file_download_outlined,
                            color: textColor,
                          ),
                        ),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: .start,
                          mainAxisSize: .min,
                          children: [
                            Text(
                              filename,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              '$sizeString | $filetype',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: textColor, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (fileDescription != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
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
        ],
      ],
    );
  }
}

double _thumbnailHeight(Event event, double width) {
  final w = event.thumbnailInfoMap.tryGet<num>('w');
  final h = event.thumbnailInfoMap.tryGet<num>('h');
  if (w == null || h == null || w <= 0 || h <= 0) return 200;
  return (width * h / w).clamp(120, 280).toDouble();
}
