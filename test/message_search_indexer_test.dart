import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:hermes/utils/search_index/message_search_indexer.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/encryption/utils/session_key.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Session extends Fake implements SessionKey {
  @override
  bool get isValid => true;
}

class _KeyManager extends Fake implements KeyManager {
  final known = <String>{};

  @override
  Future<SessionKey?> loadInboundGroupSession(
    String roomId,
    String sessionId,
  ) async => known.contains(sessionId) ? _Session() : null;
}

class _Encryption extends Fake implements Encryption {
  @override
  final _KeyManager keyManager = _KeyManager();
  final decrypted = <String, Event>{};
  int decryptions = 0;

  @override
  Event decryptRoomEventSync(Event event) {
    decryptions++;
    return decrypted[event.eventId] ?? event;
  }
}

class _Database extends Fake implements DatabaseApi {
  final events = <String, Event>{};

  @override
  Future<Event?> getEventById(String eventId, Room room) async =>
      events[eventId];
}

class _Client extends Fake implements Client {
  @override
  Encryption? encryption;
  @override
  final _Database database = _Database();
  @override
  final onTimelineEvent = CachedStreamController<Event>();
  @override
  final onHistoryEvent = CachedStreamController<Event>();
  @override
  final onDecryptedTimelineEvent = CachedStreamController<Event>();
  @override
  final onSync = CachedStreamController<SyncUpdate>();
  @override
  String? prevBatch;
  @override
  List<Room> get rooms => roomsById.values.toList();
  @override
  Future<void>? roomsLoading;
  @override
  String clientName = 'account';
  @override
  UserId? userID = UserId('@me:x');
  final roomsById = <String, Room>{};
  @override
  Room? getRoomById(String id) => roomsById[id];
}

final _client = _Client();
final _room = Room(id: RoomId('!room:x'), client: _client);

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
  eventId: EventId(id),
  senderId: UserId(sender),
  originServerTs: DateTime.fromMillisecondsSinceEpoch(ts),
  room: _room,
  status: status,
  redacts: redacts == null ? null : EventId(redacts),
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
        (
          change.editEventId,
          change.originalEventId,
          change.body,
          change.editTs,
        ),
        (r'$2', r'$1', 'fixed', 2000),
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

    test('keeps the content of media and file messages only', () {
      final image =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.image',
                  'body': 'cat.png',
                  'url': 'mxc://x/1',
                }),
              )
              as IndexMessage;
      expect(jsonDecode(image.content!), {
        'msgtype': 'm.image',
        'body': 'cat.png',
        'url': 'mxc://x/1',
      });
      final text =
          MessageSearchIndexer.changeFor(
                _event({'msgtype': 'm.text', 'body': 'hi'}),
              )
              as IndexMessage;
      expect(text.content, isNull);
      final edit =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.file',
                  'body': '* b.pdf',
                  'm.new_content': {
                    'msgtype': 'm.file',
                    'body': 'b.pdf',
                    'url': 'mxc://x/2',
                  },
                  'm.relates_to': {
                    'rel_type': RelationshipTypes.edit,
                    'event_id': r'$1',
                  },
                }, id: r'$2'),
              )
              as IndexEdit;
      expect(jsonDecode(edit.content!), {
        'msgtype': 'm.file',
        'body': 'b.pdf',
        'url': 'mxc://x/2',
      });
    });

    test('indexes stickers with their content', () {
      final change =
          MessageSearchIndexer.changeFor(
                _event({
                  'body': 'Happy fox',
                  'url': 'mxc://x/fox',
                  'info': {'mimetype': 'image/png'},
                }, type: EventTypes.Sticker),
              )
              as IndexMessage;
      expect(
        (change.msgtype, change.body),
        (MessageTypes.Sticker, 'Happy fox'),
      );
      expect(jsonDecode(change.content!)['url'], 'mxc://x/fox');
    });

    test('keeps the links of messages and edits', () {
      final message =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.text',
                  'body': 'Read this https://plain.org',
                  'format': 'org.matrix.custom.html',
                  'formatted_body':
                      '<a href="https://example.org">Read this</a> '
                      'https://plain.org',
                }),
              )
              as IndexMessage;
      expect(jsonDecode(message.links!), [
        {'url': 'https://example.org', 'name': 'Read this'},
        {'url': 'https://plain.org', 'name': 'https://plain.org'},
      ]);
      expect(
        (MessageSearchIndexer.changeFor(
                  _event({'msgtype': 'm.text', 'body': 'no links'}),
                )
                as IndexMessage)
            .links,
        isNull,
      );
      final edit =
          MessageSearchIndexer.changeFor(
                _event({
                  'msgtype': 'm.text',
                  'body': '* https://new.org',
                  'm.new_content': {
                    'msgtype': 'm.text',
                    'body': 'https://new.org',
                  },
                  'm.relates_to': {
                    'rel_type': RelationshipTypes.edit,
                    'event_id': r'$1',
                  },
                }, id: r'$2'),
              )
              as IndexEdit;
      expect(jsonDecode(edit.links!), [
        {'url': 'https://new.org', 'name': 'https://new.org'},
      ]);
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

  test('a room left in a sync is removed from the index', () async {
    final db = await createDatabaseFactoryFfi().openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final index = (await MessageSearchIndex.open(db))!;
    final client = _Client();
    final indexer = MessageSearchIndexer(client, index);
    await index.apply([
      const IndexMessage(
        eventId: r'$a',
        roomId: '!room:x',
        sender: '@alice:x',
        originServerTs: 1,
        msgtype: 'm.text',
        body: 'kept words',
      ),
      const IndexMessage(
        eventId: r'$b',
        roomId: '!left:x',
        sender: '@alice:x',
        originServerTs: 2,
        msgtype: 'm.text',
        body: 'left words',
      ),
    ]);
    client.onSync.add(
      SyncUpdate(
        nextBatch: 'next',
        rooms: RoomsUpdate(leave: {'!left:x': LeftRoomUpdate()}),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await indexer.flush();
    expect(
      [for (final hit in await index.search('words')) hit.eventId],
      [r'$a'],
    );
    await indexer.dispose();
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

  group('indexStoredEvents', () {
    late Database db;
    late MessageSearchIndex index;
    late _Client client;

    Future<void> store(Event event) => db.insert('box_events', {
      'k': '${event.room.id}|${event.eventId}',
      'v': jsonEncode(event.toJson()),
    });

    Future<List<String>> ids(String query) async => [
      for (final hit in await index.search(query, limit: 1000)) hit.eventId,
    ];

    setUp(() async {
      db = await createDatabaseFactoryFfi().openDatabase(inMemoryDatabasePath);
      await db.execute(
        'CREATE TABLE box_events (k TEXT PRIMARY KEY NOT NULL, v TEXT)',
      );
      index = (await MessageSearchIndex.open(db))!;
      client = _Client()..roomsById[_room.id] = _room;
    });
    tearDown(() => db.close());

    test('indexes stored messages, edits and redactions in batches', () async {
      for (var i = 0; i < MessageSearchIndexer.storedEventsBatchSize + 5; i++) {
        await store(
          _event({'msgtype': 'm.text', 'body': 'old $i'}, id: '\$m$i', ts: i),
        );
      }
      await store(
        _event(
          {
            'msgtype': 'm.text',
            'body': '* changed',
            'm.new_content': {'msgtype': 'm.text', 'body': 'changed'},
            'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$m0'},
          },
          id: r'$edit',
          ts: 9000,
        ),
      );
      await store(
        _event({}, id: r'$red', type: EventTypes.Redaction, redacts: r'$m1'),
      );
      await db.insert('box_events', {
        'k': '!gone:x|\$x',
        'v': jsonEncode(
          _event({'msgtype': 'm.text', 'body': 'old gone'}, id: r'$x').toJson(),
        ),
      });

      await MessageSearchIndexer(client, index).indexStoredEvents();

      final hits = await ids('old');
      expect(hits, hasLength(MessageSearchIndexer.storedEventsBatchSize + 3));
      expect(hits, isNot(contains(r'$m1')));
      expect(hits, isNot(contains(r'$x')));
      expect(await ids('changed'), [r'$m0']);
    });

    test('runs once and resumes after the last stored batch', () async {
      await store(_event({'msgtype': 'm.text', 'body': 'first'}, id: r'$a'));
      await index.setMeta('stored_events_cursor', '${_room.id}|\$a');
      await store(_event({'msgtype': 'm.text', 'body': 'second'}, id: r'$b'));

      final indexer = MessageSearchIndexer(client, index);
      await indexer.indexStoredEvents();
      expect(await ids('first'), isEmpty);
      expect(await ids('second'), [r'$b']);

      await store(_event({'msgtype': 'm.text', 'body': 'third'}, id: r'$c'));
      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('third'), isEmpty);
    });

    test('rooms the account no longer has are removed after a sync', () async {
      await index.apply([
        const IndexMessage(
          eventId: r'$a',
          roomId: '!room:x',
          sender: '@alice:x',
          originServerTs: 1,
          msgtype: 'm.text',
          body: 'kept words',
        ),
        const IndexMessage(
          eventId: r'$b',
          roomId: '!forgotten:x',
          sender: '@alice:x',
          originServerTs: 2,
          msgtype: 'm.text',
          body: 'forgotten words',
        ),
      ]);
      await index.claim('@me:x');
      await index.setMeta('stored_events_done', '1');
      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('words'), [r'$b', r'$a']);

      client.prevBatch = 'synced';
      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('words'), [r'$a']);
    });

    test('another account starts from an empty index', () async {
      await store(_event({'msgtype': 'm.text', 'body': 'mine'}, id: r'$a'));
      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('mine'), [r'$a']);

      await db.delete('box_events');
      await store(_event({'msgtype': 'm.text', 'body': 'theirs'}, id: r'$b'));
      client.userID = UserId('@other:x');
      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('mine'), isEmpty);
      expect(await ids('theirs'), [r'$b']);
    });
  });

  test('attaches one indexer per client and flushes it on demand', () async {
    final db = await createDatabaseFactoryFfi().openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final index = (await MessageSearchIndex.open(db, clientName: 'indexed'))!;
    addTearDown(() => MessageSearchIndex.unregister('indexed'));
    final client = _Client()..clientName = 'indexed';

    expect(MessageSearchIndexer.attach(_Client()..clientName = 'none'), isNull);
    final indexer = MessageSearchIndexer.attach(client)!;
    expect(MessageSearchIndexer.attach(client), same(indexer));
    expect(MessageSearchIndexer.of(client), same(indexer));

    client.onTimelineEvent.add(
      _event({'msgtype': 'm.text', 'body': 'pushed'}, id: r'$p'),
    );
    await Future<void>.delayed(Duration.zero);
    await MessageSearchIndexer.flushAll();
    expect((await index.search('pushed')).single.eventId, r'$p');

    await indexer.dispose();
    expect(MessageSearchIndexer.of(client), isNull);
  });

  group('late decryption', () {
    late Database db;
    late MessageSearchIndex index;
    late _Client client;
    late _Encryption encryption;
    late Room room;

    Event encrypted(String id, String session) => Event(
      content: {
        'algorithm': 'm.megolm.v1.aes-sha2',
        'session_id': session,
        'msgtype': MessageTypes.BadEncrypted,
        'body': 'unknown session',
      },
      type: EventTypes.Encrypted,
      eventId: EventId(id),
      senderId: UserId('@alice:x'),
      originServerTs: DateTime.fromMillisecondsSinceEpoch(1000),
      room: room,
    );

    Event plain(String id, String body) => Event(
      content: {'msgtype': 'm.text', 'body': body},
      type: EventTypes.Message,
      eventId: EventId(id),
      senderId: UserId('@alice:x'),
      originServerTs: DateTime.fromMillisecondsSinceEpoch(1000),
      room: room,
    );

    Future<List<String>> ids(String query) async => [
      for (final hit in await index.search(query)) hit.eventId,
    ];

    setUp(() async {
      db = await createDatabaseFactoryFfi().openDatabase(inMemoryDatabasePath);
      index = (await MessageSearchIndex.open(db))!;
      encryption = _Encryption();
      client = _Client()..encryption = encryption;
      room = Room(id: RoomId('!secret:x'), client: client);
      client.roomsById[room.id] = room;
    });
    tearDown(() => db.close());

    test('remembers undecryptable messages by session', () {
      expect(
        MessageSearchIndexer.changeFor(encrypted(r'$e', 's1')),
        isA<PendingDecryption>()
            .having((change) => change.sessionId, 'sessionId', 's1')
            .having((change) => change.roomId, 'roomId', '!secret:x'),
      );
    });

    test('indexes a message once its key arrives', () async {
      final indexer = MessageSearchIndexer(client, index);
      client.onTimelineEvent.add(encrypted(r'$e', 's1'));
      await Future<void>.delayed(Duration.zero);
      await indexer.flush();
      expect(await index.pendingEvents(room.id, 's1'), [r'$e']);

      client.database.events[r'$e'] = encrypted(r'$e', 's1');
      encryption.decrypted[r'$e'] = plain(r'$e', 'secret plan');
      room.onSessionKeyReceived.add('s2');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await ids('secret'), isEmpty);

      encryption.keyManager.known.add('s1');
      room.onSessionKeyReceived.add('s1');
      for (var i = 0; i < 50 && (await ids('secret')).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await ids('secret'), [r'$e']);
      expect(await index.pendingEvents(room.id, 's1'), isEmpty);
      await indexer.dispose();
    });

    test('startup only decrypts sessions whose keys are stored', () async {
      await index.claim('@me:x');
      await index.setMeta('stored_events_done', '1');
      await index.apply([
        PendingDecryption(eventId: r'$a', roomId: room.id, sessionId: 'known'),
        PendingDecryption(eventId: r'$b', roomId: room.id, sessionId: 'lost'),
      ]);
      client.database.events
        ..[r'$a'] = encrypted(r'$a', 'known')
        ..[r'$b'] = encrypted(r'$b', 'lost');
      encryption.decrypted
        ..[r'$a'] = plain(r'$a', 'found words')
        ..[r'$b'] = plain(r'$b', 'lost words');
      encryption.keyManager.known.add('known');

      await MessageSearchIndexer(client, index).indexStoredEvents();
      expect(await ids('words'), [r'$a']);
      expect(await index.pendingEvents(room.id, 'lost'), [r'$b']);
      expect(encryption.decryptions, 1);
    });
  });
}
