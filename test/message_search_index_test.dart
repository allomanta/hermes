import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

IndexMessage _message(
  String id,
  String body, {
  String room = '!a:x',
  String sender = '@alice:x',
  int ts = 1000,
}) => IndexMessage(
  eventId: id,
  roomId: room,
  sender: sender,
  originServerTs: ts,
  msgtype: 'm.text',
  body: body,
);

IndexEdit _edit(
  String originalId,
  String body, {
  String sender = '@alice:x',
  int ts = 2000,
}) => IndexEdit(
  originalEventId: originalId,
  roomId: '!a:x',
  sender: sender,
  editTs: ts,
  msgtype: 'm.text',
  body: body,
);

void main() {
  late Database db;
  late MessageSearchIndex index;

  setUp(() async {
    db = await createDatabaseFactoryFfi().openDatabase(inMemoryDatabasePath);
    index = (await MessageSearchIndex.open(db))!;
  });
  tearDown(() => db.close());

  Future<List<String>> ids(
    String query, {
    String? roomId,
    int? before,
  }) async => [
    for (final hit in await index.search(query, roomId: roomId, before: before))
      hit.eventId,
  ];

  test('matches word prefixes and ignores case and diacritics', () async {
    await index.apply([
      _message(r'$1', 'Héllo Wörld'),
      _message(r'$2', 'shell script'),
    ]);
    expect(await ids('hel'), [r'$1']);
    expect(await ids('HELLO world'), [r'$1']);
    expect(await ids('hello script'), isEmpty);
    expect(await ids('   '), isEmpty);
  });

  test('orders newest first and filters by room and time', () async {
    await index.apply([
      _message(r'$old', 'ping', ts: 1),
      _message(r'$new', 'ping', ts: 3),
      _message(r'$other', 'ping', room: '!b:x', ts: 2),
    ]);
    expect(await ids('ping'), [r'$new', r'$other', r'$old']);
    expect(await ids('ping', roomId: '!a:x'), [r'$new', r'$old']);
    expect(await ids('ping', before: 3), [r'$other', r'$old']);
  });

  test('re-indexing a message replaces it instead of duplicating', () async {
    await index.apply([_message(r'$1', 'first')]);
    await index.apply([_message(r'$1', 'second')]);
    expect(await ids('first'), isEmpty);
    expect(await ids('second'), [r'$1']);
  });

  test('newer edits from the sender replace the text', () async {
    await index.apply([
      _message(r'$1', 'typo'),
      _edit(r'$1', 'fixed', ts: 2000),
      _edit(r'$1', 'stale', ts: 1500),
      _edit(r'$1', 'hijacked', sender: '@mallory:x', ts: 3000),
    ]);
    expect(await ids('typo'), isEmpty);
    expect(await ids('fixed'), [r'$1']);
    expect(await ids('stale'), isEmpty);
    expect(await ids('hijacked'), isEmpty);
  });

  test('an edit seen before its original is hidden until then', () async {
    await index.apply([_edit(r'$1', 'fixed')]);
    expect(await ids('fixed'), isEmpty);
    await index.apply([_message(r'$1', 'typo', ts: 1000)]);
    final hits = await index.search('fixed');
    expect(hits.single.eventId, r'$1');
    expect(hits.single.originServerTs, 1000);
    expect(await ids('typo'), isEmpty);
  });

  test('an early edit from another sender loses to the original', () async {
    await index.apply([_edit(r'$1', 'forged', sender: '@mallory:x')]);
    await index.apply([_message(r'$1', 'real')]);
    expect(await ids('real'), [r'$1']);
    expect(await ids('forged'), isEmpty);
  });

  test('removes messages and rooms', () async {
    await index.apply([
      _message(r'$1', 'secret'),
      _message(r'$2', 'secret', room: '!b:x'),
      _message(r'$3', 'secret', room: '!b:x'),
    ]);
    await index.apply([const RemoveMessage(r'$1')]);
    expect(await ids('secret'), unorderedEquals([r'$2', r'$3']));
    await index.apply([const RemoveRoom('!b:x')]);
    expect(await ids('secret'), isEmpty);
  });

  test('treats FTS5 syntax in the query as literal text', () async {
    await index.apply([_message(r'$1', 'say "hi" OR NOT bye')]);
    expect(await ids('"hi"'), [r'$1']);
    expect(await ids('OR NOT'), [r'$1']);
    // Punctuation is dropped by the tokenizer instead of causing errors.
    expect(await ids('bye)'), [r'$1']);
    expect(await ids('("'), isEmpty);
  });

  test('reopening keeps the index and its schema version', () async {
    await index.apply([_message(r'$1', 'kept')]);
    final reopened = (await MessageSearchIndex.open(db))!;
    expect((await reopened.search('kept')).single.eventId, r'$1');
  });
}
