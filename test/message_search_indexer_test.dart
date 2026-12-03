import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:hermes/utils/search_index/message_search_indexer.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Client extends Fake implements Client {
  @override
  final onTimelineEvent = CachedStreamController<Event>();
  @override
  final onHistoryEvent = CachedStreamController<Event>();
  @override
  final onDecryptedTimelineEvent = CachedStreamController<Event>();
}

final _client = _Client();
final _room = Room(id: '!room:x', client: _client);

Event _event(
  Map<String, Object?> content, {
  String id = r'$1',
  String type = EventTypes.Message,
  String sender = '@alice:x',
  int ts = 1000,
  EventStatus status = EventStatus.synced,
  String? redacts,
}) => Event(
  content: content,
  type: type,
  eventId: id,
  senderId: sender,
  originServerTs: DateTime.fromMillisecondsSinceEpoch(ts),
  room: _room,
  status: status,
  redacts: redacts,
);

void main() {
  group('changeFor', () {
    test('indexes text messages and file names', () {
      final text = MessageSearchIndexer.changeFor(
        _event({'msgtype': 'm.text', 'body': ' hello '}),
      );
      expect(text, isA<IndexMessage>());
      text as IndexMessage;
      expect(
        (text.eventId, text.roomId, text.body, text.originServerTs),
        (r'$1', '!room:x', 'hello', 1000),
      );
      final file =
          MessageSearchIndexer.changeFor(
                _event({'msgtype': 'm.file', 'body': 'report.pdf'}),
              )
              as IndexMessage;
      expect((file.msgtype, file.body), ('m.file', 'report.pdf'));
    });

    test('uses the plain text of formatted messages', () {
      final change =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.text',
                  'body': '**bold**',
                  'format': 'org.matrix.custom.html',
                  'formatted_body':
                      '<mx-reply>quoted</mx-reply><strong>bold</strong> text',
                }),
              )
              as IndexMessage;
      expect(change.body, isNot(contains('quoted')));
      expect(change.body, contains('bold'));
    });

    test('drops the plain reply fallback', () {
      final change =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.text',
                  'body': '> <@bob:x> original\n> more\n\nmy answer',
                  'm.relates_to': {
                    'm.in_reply_to': {'event_id': r'$0'},
                  },
                }),
              )
              as IndexMessage;
      expect(change.body, 'my answer');
    });

    test('turns edits into changes of the original', () {
      final change =
          MessageSearchIndexer.changeFor(
                _event(
                  {
                    'msgtype': 'm.text',
                    'body': '* fixed',
                    'm.new_content': {'msgtype': 'm.text', 'body': 'fixed'},
                    'm.relates_to': {
                      'rel_type': RelationshipTypes.edit,
                      'event_id': r'$1',
                    },
                  },
                  id: r'$2',
                  ts: 2000,
                ),
              )
              as IndexEdit;
      expect(
        (change.originalEventId, change.body, change.editTs),
        (r'$1', 'fixed', 2000),
      );
    });

    test('removes redacted and redacting events', () {
      final redaction =
          MessageSearchIndexer.changeFor(
                _event(
                  {},
                  id: r'$9',
                  type: EventTypes.Redaction,
                  redacts: r'$1',
                ),
              )
              as RemoveMessage;
      expect(redaction.eventId, r'$1');
      final v11 =
          MessageSearchIndexer.changeFor(
                _event(
                  {'redacts': r'$2'},
                  id: r'$9',
                  type: EventTypes.Redaction,
                ),
              )
              as RemoveMessage;
      expect(v11.eventId, r'$2');
    });

    test('skips unsent, undecryptable, empty and non-message events', () {
      for (final event in [
        _event({'msgtype': 'm.text', 'body': 'x'}, status: EventStatus.sending),
        _event({'msgtype': 'm.bad.encrypted', 'body': 'x'}),
        _event({'msgtype': 'm.text', 'body': '   '}),
        _event({'body': 'x'}, type: EventTypes.Encrypted),
        _event({'name': 'x'}, type: EventTypes.RoomName),
      ]) {
        expect(MessageSearchIndexer.changeFor(event), isNull);
      }
    });
  });

  test('indexes events from all three streams in one write', () async {
    final db = await createDatabaseFactoryFfi().openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final index = (await MessageSearchIndex.open(db))!;
    final client = _Client();
    final indexer = MessageSearchIndexer(client, index);

    client.onTimelineEvent.add(
      _event({'msgtype': 'm.text', 'body': 'live message'}, id: r'$a'),
    );
    client.onHistoryEvent.add(
      _event({'msgtype': 'm.text', 'body': 'older message'}, id: r'$b', ts: 1),
    );
    client.onDecryptedTimelineEvent.add(
      _event({'msgtype': 'm.text', 'body': 'late message'}, id: r'$c', ts: 2),
    );
    await Future<void>.delayed(Duration.zero);
    expect(await index.search('message'), isEmpty);

    await indexer.flush();
    expect(
      [for (final hit in await index.search('message')) hit.eventId],
      [r'$a', r'$c', r'$b'],
    );

    client.onTimelineEvent.add(
      _event({}, id: r'$r', type: EventTypes.Redaction, redacts: r'$a'),
    );
    await Future<void>.delayed(Duration.zero);
    await indexer.dispose();
    expect(await index.search('live'), isEmpty);
  });
}
