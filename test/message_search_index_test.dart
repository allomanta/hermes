import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Client extends Fake implements Client {}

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
  String editId = r'$edit',
  String sender = '@alice:x',
  int ts = 2000,
}) => IndexEdit(
  editEventId: editId,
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

  test('keeps the full content of media and file messages', () async {
    const image = '{"msgtype":"m.image","body":"cat.png","url":"mxc://x/1"}';
    const edited = '{"msgtype":"m.image","body":"dog.png","url":"mxc://x/2"}';
    await index.apply([
      IndexMessage(
        eventId: r'$1',
        roomId: '!a:x',
        sender: '@alice:x',
        originServerTs: 1000,
        msgtype: 'm.image',
        body: 'cat.png',
        content: image,
      ),
      _message(r'$2', 'cat text'),
    ]);
    final hits = await index.search('cat');
    expect(
      {for (final hit in hits) hit.eventId: hit.content},
      {r'$1': image, r'$2': null},
    );

    await index.apply([
      IndexEdit(
        editEventId: r'$edit1',
        originalEventId: r'$1',
        roomId: '!a:x',
        sender: '@alice:x',
        editTs: 2000,
        msgtype: 'm.image',
        body: 'dog.png',
        content: edited,
      ),
    ]);
    expect((await index.search('dog')).single.content, edited);
    await index.apply([
      IndexMessage(
        eventId: r'$1',
        roomId: '!a:x',
        sender: '@alice:x',
        originServerTs: 1000,
        msgtype: 'm.image',
        body: 'cat.png',
        content: image,
      ),
    ]);
    final hit = (await index.search('dog')).single;
    expect(hit.content, edited);
    final event = hit.toEvent(Room(id: RoomId('!a:x'), client: _Client()));
    expect((event.messageType, event.body), ('m.image', 'dog.png'));
    expect(event.content['url'], 'mxc://x/2');
    final text = (await index.search(
      'text',
    )).single.toEvent(Room(id: RoomId('!a:x'), client: _Client()));
    expect(text.content, {'msgtype': 'm.text', 'body': 'cat text'});
  });

  test('upgrading from an older schema rebuilds the index', () async {
    await index.apply([_message(r'$1', 'old')]);
    await index.setMeta('stored_events_done', '1');
    await index.setMeta('schema_version', '1');
    final upgraded = (await MessageSearchIndex.open(db))!;
    expect(await upgraded.search('old'), isEmpty);
    expect(await upgraded.getMeta('stored_events_done'), isNull);
    expect(
      await upgraded.getMeta('schema_version'),
      '${MessageSearchIndex.schemaVersion}',
    );
  });

  group('links', () {
    String links(List<String> urls) => jsonEncode([
      for (final url in urls) {'url': url, 'name': 'n $url'},
    ]);

    IndexMessage linked(
      String id,
      List<String> urls, {
      String room = '!a:x',
      int ts = 1000,
    }) => IndexMessage(
      eventId: id,
      roomId: room,
      sender: '@alice:x',
      originServerTs: ts,
      msgtype: 'm.text',
      body: urls.join(' '),
      links: urls.isEmpty ? null : links(urls),
    );

    Future<List<(String, String)>> found({String? roomId}) async => [
      for (final link in await index.links(roomId: roomId))
        (link.eventId, link.url),
    ];

    test('lists links newest first in message order per room', () async {
      await index.apply([
        linked(r'$1', ['https://a.org', 'https://b.org']),
        linked(r'$2', ['https://c.org'], ts: 2000),
        linked(r'$3', ['https://d.org'], room: '!b:x', ts: 3000),
        linked(r'$4', []),
      ]);
      expect(await found(), [
        (r'$3', 'https://d.org'),
        (r'$2', 'https://c.org'),
        (r'$1', 'https://a.org'),
        (r'$1', 'https://b.org'),
      ]);
      expect(await found(roomId: '!a:x'), hasLength(3));
      final link = (await index.links(roomId: '!b:x')).single;
      expect(
        (link.name, link.sender, link.originServerTs),
        ('n https://d.org', '@alice:x', 3000),
      );
      expect(
        [for (final link in await index.links(limit: 2, offset: 1)) link.url],
        ['https://c.org', 'https://a.org'],
      );
    });

    test('filters links by address, name or message text', () async {
      await index.apply([
        linked(r'$1', ['https://flutter.dev/docs']),
        linked(r'$2', ['https://matrix.org']),
        IndexMessage(
          eventId: r'$3',
          roomId: '!a:x',
          sender: '@alice:x',
          originServerTs: 3000,
          msgtype: 'm.text',
          body: 'Release notes https://example.com',
          links: links(['https://example.com']),
        ),
      ]);
      Future<List<String>> matching(String query) async => [
        for (final link in await index.links(roomId: '!a:x', query: query))
          link.eventId,
      ];
      expect(await matching('flutter.dev/doc'), [r'$1']);
      expect(await matching('MATRIX'), [r'$2']);
      expect(await matching('release'), [r'$3']);
      expect(await matching('nothing'), isEmpty);
      expect(await matching(''), hasLength(3));
    });

    test('follows edits, redactions and removed rooms', () async {
      await index.apply([
        IndexEdit(
          editEventId: r'$edit2',
          originalEventId: r'$1',
          roomId: '!a:x',
          sender: '@alice:x',
          editTs: 2000,
          msgtype: 'm.text',
          body: 'https://edited.org',
          links: links(['https://edited.org']),
        ),
      ]);
      expect(await found(), isEmpty);
      await index.apply([
        linked(r'$1', ['https://original.org']),
      ]);
      expect(await found(), [(r'$1', 'https://edited.org')]);

      await index.apply([
        IndexEdit(
          editEventId: r'$edit3',
          originalEventId: r'$1',
          roomId: '!a:x',
          sender: '@alice:x',
          editTs: 3000,
          msgtype: 'm.text',
          body: 'no links',
        ),
        linked(r'$2', ['https://two.org']),
        linked(r'$3', ['https://three.org'], room: '!b:x'),
      ]);
      expect(
        await found(),
        unorderedEquals([
          (r'$2', 'https://two.org'),
          (r'$3', 'https://three.org'),
        ]),
      );
      await index.apply([const RemoveMessage(r'$2'), const RemoveRoom('!b:x')]);
      expect(await found(), isEmpty);
      expect(await db.query(MessageSearchIndex.linksTable), isEmpty);
    });
  });

  test('lists media and files of a room by type', () async {
    IndexMessage media(
      String id,
      String msgtype, {
      String room = '!a:x',
      int ts = 1000,
      bool voice = false,
    }) => IndexMessage(
      eventId: id,
      roomId: room,
      sender: '@alice:x',
      originServerTs: ts,
      msgtype: msgtype,
      body: id,
      content: jsonEncode({
        'msgtype': msgtype,
        'body': id,
        if (voice) 'org.matrix.msc3245.voice': {},
      }),
    );
    await index.apply([
      media('image', 'm.image', ts: 3),
      media('video', 'm.video', ts: 2),
      media('file', 'm.file', ts: 4),
      media('audio', 'm.audio', ts: 5),
      media('voice', 'm.audio', ts: 6, voice: true),
      media('elsewhere', 'm.image', room: '!b:x', ts: 7),
      _message('text', 'text', ts: 8),
      IndexEdit(
        editEventId: r'$edit4',
        originalEventId: 'unknown',
        roomId: '!a:x',
        sender: '@alice:x',
        editTs: 9,
        msgtype: 'm.image',
        body: 'unknown',
      ),
    ]);
    Future<List<String>> types(
      Set<String> msgtypes, {
      bool includeVoice = true,
      int limit = 50,
      int offset = 0,
    }) async => [
      for (final hit in await index.messagesOfType(
        msgtypes,
        roomId: '!a:x',
        includeVoice: includeVoice,
        limit: limit,
        offset: offset,
      ))
        hit.eventId,
    ];
    expect(await types({'m.image', 'm.video'}), ['image', 'video']);
    expect(await types({'m.file', 'm.audio'}), ['voice', 'audio', 'file']);
    expect(await types({'m.file', 'm.audio'}, includeVoice: false), [
      'audio',
      'file',
    ]);
    expect(await types({'m.file', 'm.audio'}, limit: 1, offset: 1), ['audio']);
    expect(await types({}), isEmpty);
    final image = (await index.messagesOfType({
      'm.image',
    }, roomId: '!a:x')).single;
    expect(jsonDecode(image.content!), {'msgtype': 'm.image', 'body': 'image'});
    Future<List<String>> named(String query) async => [
      for (final hit in await index.messagesOfType(
        {'m.file', 'm.audio'},
        roomId: '!a:x',
        query: query,
      ))
        hit.eventId,
    ];
    expect(await named('fil'), ['file']);
    expect(await named('AUDIO'), ['audio']);
    expect(await named('image'), isEmpty);
    expect(await named('  '), ['voice', 'audio', 'file']);
  });

  test('clear removes messages, links and progress', () async {
    await index.apply([
      IndexMessage(
        eventId: r'$1',
        roomId: '!a:x',
        sender: '@alice:x',
        originServerTs: 1000,
        msgtype: 'm.text',
        body: 'secret https://a.org',
        links: jsonEncode([
          {'url': 'https://a.org', 'name': 'a'},
        ]),
      ),
    ]);
    await index.setMeta('stored_events_done', '1');
    await index.clear();
    expect(await ids('secret'), isEmpty);
    expect(await index.links(), isEmpty);
    expect(await index.getMeta('stored_events_done'), isNull);
    await index.apply([_message(r'$2', 'after')]);
    expect(await ids('after'), [r'$2']);
  });

  test('claiming for another account clears the index', () async {
    await index.claim('@me:x');
    await index.apply([_message(r'$1', 'mine')]);
    await index.claim('@me:x');
    expect(await ids('mine'), [r'$1']);
    await index.claim('@other:x');
    expect(await ids('mine'), isEmpty);
    expect(await index.getMeta('owner'), '@other:x');
  });

  test('redacting the current edit restores the original text', () async {
    await index.apply([
      _message(r'$1', 'original words'),
      _edit(r'$1', 'first edit', editId: r'$e1'),
      _edit(r'$1', 'second edit', editId: r'$e2', ts: 3000),
    ]);
    expect(await ids('second'), [r'$1']);
    await index.apply([const RemoveMessage(r'$e2')]);
    expect(await ids('second'), isEmpty);
    expect(await ids('original'), [r'$1']);
    await index.apply([_edit(r'$1', 'third edit', editId: r'$e3', ts: 4000)]);
    expect(await ids('third'), [r'$1']);
    await index.apply([const RemoveMessage(r'$e3')]);
    expect(await ids('original'), [r'$1']);
  });

  test('an edit seen before its original keeps both until redacted', () async {
    await index.apply([
      _edit(r'$1', 'edited text', editId: r'$e1'),
      _message(r'$1', 'original words'),
    ]);
    expect(await ids('edited'), [r'$1']);
    await index.apply([const RemoveMessage(r'$e1')]);
    expect(await ids('edited'), isEmpty);
    expect(await ids('original'), [r'$1']);
  });

  test('redacting an edit of an unknown message removes it', () async {
    await index.apply([_edit(r'$1', 'orphan edit', editId: r'$e1')]);
    expect(await ids('orphan'), isEmpty);
    await index.apply([_message(r'$2', 'orphan elsewhere')]);
    await index.apply([const RemoveMessage(r'$e1')]);
    expect(await ids('orphan'), [r'$2']);
    expect(
      await db.query(
        MessageSearchIndex.messagesTable,
        where: "event_id = '\$1'",
      ),
      isEmpty,
    );
  });

  test('cursor paging returns tied results once despite new matches', () async {
    await index.apply([
      for (var i = 0; i < 25; i++) _message('\$m$i', 'tied match', ts: 5000),
    ]);
    final seen = <String>[];
    ({int ts, int id})? cursor;
    while (true) {
      final page = await index.search('tied', limit: 10, after: cursor);
      if (page.isEmpty) break;
      seen.addAll(page.map((hit) => hit.eventId));
      cursor = (ts: page.last.originServerTs, id: page.last.id);
      await index.apply([
        _message('\$new${seen.length}', 'tied match', ts: 9000),
      ]);
    }
    expect(seen, hasLength(25));
    expect(seen.toSet(), hasLength(25));
    expect(seen.every((id) => id.startsWith(r'$m')), isTrue);
  });

  test('finds CJK words, emoji and emoticons inside messages', () async {
    await index.apply([
      _message(r'$zh', '我们明天去北京吧', ts: 1),
      _message(r'$ja', '今日は寿司を食べた', ts: 2),
      _message(r'$ko', '안녕하세요친구', ts: 3),
      _message(r'$emoji', 'Lunch🍕time', ts: 4),
      _message(r'$angry', 'well >:( that was rude', ts: 5),
      IndexMessage(
        eventId: r'$file',
        roomId: '!a:x',
        sender: '@alice:x',
        originServerTs: 6,
        msgtype: 'm.file',
        body: '北京旅行.pdf',
      ),
    ]);
    expect(await ids('北京'), [r'$file', r'$zh']);
    expect(await ids('寿司'), [r'$ja']);
    expect(await ids('세요'), [r'$ko']);
    expect(await ids('🍕'), [r'$emoji']);
    expect(await ids('lunch 🍕'), [r'$emoji']);
    expect(await ids('pizza 🍕'), isEmpty);
    expect(await ids('>:('), [r'$angry']);
    expect(
      [
        for (final hit in await index.messagesOfType(
          {'m.file'},
          roomId: '!a:x',
          query: '旅行',
        ))
          hit.eventId,
      ],
      [r'$file'],
    );
  });

  IndexMessage media(
    String id,
    String msgtype,
    Map<String, Object?> info, {
    int ts = 1000,
    String? url,
  }) => IndexMessage(
    eventId: id,
    roomId: '!a:x',
    sender: '@alice:x',
    originServerTs: ts,
    msgtype: msgtype,
    body: '$id happy',
    content: jsonEncode({
      'msgtype': msgtype,
      'body': '$id happy',
      'url': url ?? 'mxc://x/$id',
      'info': info,
    }),
  );

  Future<List<String>> ofType(
    Set<String> msgtypes, {
    bool? gifs,
    bool distinctUrls = false,
  }) async => [
    for (final hit in await index.messagesOfType(
      msgtypes,
      roomId: '!a:x',
      gifs: gifs,
      distinctUrls: distinctUrls,
    ))
      hit.eventId,
  ];

  test('stickers stay out of text search and keep FTS consistent', () async {
    await index.apply([
      _message(r'$text', 'happy day'),
      media(r'$sticker', MessageTypes.Sticker, {}),
      IndexEdit(
        editEventId: r'$e',
        originalEventId: r'$sticker',
        roomId: '!a:x',
        sender: '@alice:x',
        editTs: 2000,
        msgtype: MessageTypes.Sticker,
        body: 'edited sticker',
      ),
    ]);
    expect(await ids('happy'), [r'$text']);
    expect(await ids('sticker'), isEmpty);
    await index.apply([const RemoveMessage(r'$e')]);
    await index.apply([const RemoveMessage(r'$sticker')]);
    await db.execute(
      'INSERT INTO ${MessageSearchIndex.ftsTable} '
      "(${MessageSearchIndex.ftsTable}) VALUES ('integrity-check')",
    );
    expect(await ids('happy'), [r'$text']);
  });

  test('GIFs are separated from the gallery', () async {
    await index.apply([
      media(r'$photo', MessageTypes.Image, {'mimetype': 'image/png'}, ts: 1),
      media(r'$gif', MessageTypes.Image, {'mimetype': 'image/gif'}, ts: 2),
      media(r'$clip', MessageTypes.Video, {'mimetype': 'video/mp4'}, ts: 3),
      media(r'$bridged', MessageTypes.Video, {
        'mimetype': 'video/mp4',
        'fi.mau.gif': true,
      }, ts: 4),
    ]);
    final visual = {MessageTypes.Image, MessageTypes.Video};
    expect(await ofType(visual, gifs: false), [r'$clip', r'$photo']);
    expect(await ofType(visual, gifs: true), [r'$bridged', r'$gif']);
    expect(await ofType(visual), hasLength(4));
  });

  test('stickers can be listed once each by their newest use', () async {
    await index.apply([
      media(r'$fox1', MessageTypes.Sticker, {}, ts: 1, url: 'mxc://x/fox'),
      media(r'$cat', MessageTypes.Sticker, {}, ts: 2, url: 'mxc://x/cat'),
      media(r'$fox2', MessageTypes.Sticker, {}, ts: 3, url: 'mxc://x/fox'),
    ]);
    expect(await ofType({MessageTypes.Sticker}), [r'$fox2', r'$cat', r'$fox1']);
    expect(await ofType({MessageTypes.Sticker}, distinctUrls: true), [
      r'$fox2',
      r'$cat',
    ]);
    final hit = (await index.messagesOfType({
      MessageTypes.Sticker,
    }, roomId: '!a:x')).first;
    expect(
      hit.toEvent(Room(id: RoomId('!a:x'), client: _Client())).type,
      EventTypes.Sticker,
    );
  });
}
