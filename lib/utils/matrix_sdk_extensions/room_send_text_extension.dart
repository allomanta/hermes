// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:html_unescape/html_unescape.dart';
import 'package:matrix/matrix.dart';
// Reuse the SDK formatter to retain its Matrix mentions, emotes and LaTeX.
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart' as sdk;

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
final _looseQuote = RegExp(r'^((?: {0,3}> )* {0,3})>(?![ \t>]|$)');

String _escapeLooseQuotes(String message) {
  String? fence;
  return message
      .split('\n')
      .map((line) {
        final marker = _fence.firstMatch(line)?[1];
        if (marker != null) {
          if (fence == null) {
            fence = marker[0];
          } else if (marker[0] == fence) {
            fence = null;
          }
          return line;
        }
        if (fence != null) return line;
        return line.replaceFirstMapped(
          _looseQuote,
          (match) => '${match[1]}\\>',
        );
      })
      .join('\n');
}

extension RoomSendTextExtension on Room {
  String? formattedBody(String message) {
    // The SDK escapes tag-shaped text before Markdown, which escapes it again
    // inside code. Defer that first escape until after Markdown has been parsed.
    var leftAngle = '\uE000;';
    var rightAngle = '\uE001;';
    while (message.contains(leftAngle) || message.contains(rightAngle)) {
      leftAngle = '\uE000$leftAngle';
      rightAngle = '\uE001$rightAngle';
    }
    final protectedMessage = _escapeLooseQuotes(message).replaceAllMapped(
      RegExp(r'<([^>]*)>'),
      (match) =>
          match[0]!.replaceAll('<', leftAngle).replaceAll('>', rightAngle),
    );
    final html = sdk
        .markdown(
          protectedMessage,
          getEmotePacks: () => getImagePacksFlat(ImagePackUsage.emoticon),
          getMention: getMention,
          convertLinebreaks: client.convertLinebreaksInFormatting,
          enableLatex: client.enableLatexMarkdown,
        )
        .replaceAll(leftAngle, '&lt;')
        .replaceAll(rightAngle, '&gt;');
    final unchanged =
        HtmlUnescape().convert(html.replaceAll(RegExp(r'<br />\n?'), '\n')) ==
        message;
    return unchanged ? null : html;
  }

  Future<String?> sendTextEventWithFormatting(
    String message, {
    String? txid,
    Event? inReplyTo,
    EventId? editEventId,
    bool parseCommands = true,
    String msgtype = MessageTypes.Text,
    EventId? threadRootEventId,
    EventId? threadLastEventId,
    bool displayPendingEvent = true,
  }) {
    if (parseCommands) {
      return client.parseAndRunCommand(
        this,
        message,
        inReplyTo: inReplyTo,
        editEventId: editEventId,
        txid: txid,
        threadRootEventId: threadRootEventId,
        threadLastEventId: threadLastEventId,
      );
    }

    final content = <String, dynamic>{'msgtype': msgtype, 'body': message};
    final potentialMentions = message
        .split('@')
        .skip(1)
        .map(
          (text) => text.startsWith('[')
              ? '@${text.split(']').first}]'
              : '@${text.split(RegExp(r'\s+')).first}',
        )
        .toList();
    final hasRoomMention = potentialMentions.remove('@room');
    final mentions =
        potentialMentions
            .map(
              (mention) => mention.isValidMatrixIdStrict()
                  ? mention
                  : getMention(mention),
            )
            .nonNulls
            .toSet()
          ..remove(client.userID);
    if (inReplyTo != null) mentions.add(inReplyTo.senderId);
    if (hasRoomMention || mentions.isNotEmpty) {
      content['m.mentions'] = {
        if (hasRoomMention) 'room': true,
        if (mentions.isNotEmpty) 'user_ids': mentions.toList(),
      };
    }

    final html = formattedBody(message);
    if (html != null) {
      content['format'] = 'org.matrix.custom.html';
      content['formatted_body'] = html;
    }
    return sendEvent(
      content,
      txid: txid,
      inReplyTo: inReplyTo,
      editEventId: editEventId,
      threadRootEventId: threadRootEventId,
      threadLastEventId: threadLastEventId,
      displayPendingEvent: displayPendingEvent,
    );
  }
}
