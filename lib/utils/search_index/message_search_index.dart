import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

sealed class MessageSearchChange {
  const MessageSearchChange();
}

class IndexMessage extends MessageSearchChange {
  final String eventId, roomId, sender, msgtype, body;
  final String? content, links;
  final int originServerTs;

  const IndexMessage({
    required this.eventId,
    required this.roomId,
    required this.sender,
    required this.originServerTs,
    required this.msgtype,
    required this.body,
    this.content,
    this.links,
  });
}

class IndexEdit extends MessageSearchChange {
  final String editEventId, originalEventId, roomId, sender, msgtype, body;
  final String? content, links;
  final int editTs;

  const IndexEdit({
    required this.editEventId,
    required this.originalEventId,
    required this.roomId,
    required this.sender,
    required this.editTs,
    required this.msgtype,
    required this.body,
    this.content,
    this.links,
  });
}

class RemoveMessage extends MessageSearchChange {
  final String eventId;
  const RemoveMessage(this.eventId);
}

class RemoveRoom extends MessageSearchChange {
  final String roomId;
  const RemoveRoom(this.roomId);
}

class PendingDecryption extends MessageSearchChange {
  final String eventId, roomId, sessionId;
  const PendingDecryption({
    required this.eventId,
    required this.roomId,
    required this.sessionId,
  });
}

typedef MessageSearchHit = ({
  int id,
  String eventId,
  String roomId,
  String sender,
  int originServerTs,
  String msgtype,
  String body,
  String? content,
});

typedef MessageSearchLink = ({
  String eventId,
  String roomId,
  String sender,
  int originServerTs,
  String url,
  String name,
});

extension MessageSearchHitEvent on MessageSearchHit {
  Event toEvent(Room room) => Event(
    content: switch (content) {
      final String json => jsonDecode(json) as Map<String, Object?>,
      null => {'msgtype': msgtype, 'body': body},
    },
    type: msgtype == MessageTypes.Sticker
        ? EventTypes.Sticker
        : EventTypes.Message,
    eventId: EventId(eventId),
    senderId: UserId(sender),
    originServerTs: DateTime.fromMillisecondsSinceEpoch(originServerTs),
    room: room,
  );
}

class MessageSearchIndex {
  MessageSearchIndex._(this._db);

  final Database _db;

  static const schemaVersion = 7;
  static const messagesTable = 'hermes_search_messages';
  static const ftsTable = 'hermes_search_messages_fts';
  static const linksTable = 'hermes_search_links';
  static const pendingTable = 'hermes_search_pending';
  static const _metaTable = 'hermes_search_meta';
  static const storedEventsTable = 'box_events';
  static const _ownerKey = 'owner';

  static final _instances = <String, MessageSearchIndex>{};

  static MessageSearchIndex? forClient(String clientName) =>
      _instances[clientName];

  static Future<MessageSearchIndex?> open(
    Database db, {
    String? clientName,
  }) async {
    try {
      await _migrate(db);
    } catch (e, s) {
      Logs().e('Unable to open the message search index', e, s);
      return null;
    }
    final index = MessageSearchIndex._(db);
    if (clientName != null) _instances[clientName] = index;
    return index;
  }

  static void unregister(String clientName) => _instances.remove(clientName);

  Future<void> clear() async {
    await _db.delete(_metaTable);
    await _migrate(_db);
  }

  Future<void> retainRooms(Iterable<String> roomIds) async {
    final rooms = jsonEncode(roomIds.toList());
    for (final table in [messagesTable, pendingTable]) {
      await _db.delete(
        table,
        where: 'room_id NOT IN (SELECT value FROM json_each(?))',
        whereArgs: [rooms],
      );
    }
  }

  Future<List<({String roomId, String sessionId})>> pendingSessions() async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT room_id, session_id FROM $pendingTable',
    );
    return [
      for (final row in rows)
        (
          roomId: row['room_id'] as String,
          sessionId: row['session_id'] as String,
        ),
    ];
  }

  Future<List<String>> pendingEvents(String roomId, String sessionId) async {
    final rows = await _db.query(
      pendingTable,
      columns: ['event_id'],
      where: 'room_id = ? AND session_id = ?',
      whereArgs: [roomId, sessionId],
    );
    return [for (final row in rows) row['event_id'] as String];
  }

  Future<void> claim(String userId) async {
    final owner = await getMeta(_ownerKey);
    if (owner == userId) return;
    if (owner != null) await clear();
    await setMeta(_ownerKey, userId);
  }

  static Future<void> _migrate(Database db) => db.transaction((txn) async {
    await txn.execute(
      'CREATE TABLE IF NOT EXISTS $_metaTable '
      '(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    final rows = await txn.query(
      _metaTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['schema_version'],
    );
    final version = int.tryParse(rows.firstOrNull?['value'] as String? ?? '');
    if (version == schemaVersion) return;

    for (final suffix in [
      'ai',
      'ad',
      'au',
      'links_ai',
      'links_ad',
      'links_au',
    ]) {
      await txn.execute('DROP TRIGGER IF EXISTS ${messagesTable}_$suffix');
    }
    await txn.execute('DROP TABLE IF EXISTS $pendingTable');
    await txn.execute('DROP TABLE IF EXISTS $linksTable');
    await txn.execute('DROP TABLE IF EXISTS $ftsTable');
    await txn.execute('DROP TABLE IF EXISTS $messagesTable');
    await txn.delete(_metaTable);

    await txn.execute('''
      CREATE TABLE $messagesTable (
        id INTEGER PRIMARY KEY,
        event_id TEXT NOT NULL UNIQUE,
        room_id TEXT NOT NULL,
        sender TEXT NOT NULL,
        origin_server_ts INTEGER NOT NULL,
        msgtype TEXT NOT NULL,
        body TEXT NOT NULL,
        content TEXT,
        links TEXT,
        body_ts INTEGER NOT NULL,
        original_known INTEGER NOT NULL,
        edit_event_id TEXT,
        orig_msgtype TEXT,
        orig_body TEXT,
        orig_content TEXT,
        orig_links TEXT
      )''');
    await txn.execute(
      'CREATE INDEX ${messagesTable}_room_ts '
      'ON $messagesTable (room_id, origin_server_ts)',
    );
    await txn.execute(
      'CREATE INDEX ${messagesTable}_room_type_ts '
      'ON $messagesTable (room_id, msgtype, origin_server_ts)',
    );
    await txn.execute(
      'CREATE INDEX ${messagesTable}_edit '
      'ON $messagesTable (edit_event_id) WHERE edit_event_id IS NOT NULL',
    );
    await txn.execute('''
      CREATE VIRTUAL TABLE $ftsTable USING fts5(
        body,
        content = '$messagesTable',
        content_rowid = 'id',
        tokenize = 'unicode61 remove_diacritics 2'
      )''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_ai AFTER INSERT ON $messagesTable
      WHEN new.msgtype != '${MessageTypes.Sticker}' BEGIN
        INSERT INTO $ftsTable (rowid, body) VALUES (new.id, new.body);
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_ad AFTER DELETE ON $messagesTable
      WHEN old.msgtype != '${MessageTypes.Sticker}' BEGIN
        INSERT INTO $ftsTable ($ftsTable, rowid, body)
          VALUES ('delete', old.id, old.body);
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_au
      AFTER UPDATE OF body, msgtype ON $messagesTable BEGIN
        INSERT INTO $ftsTable ($ftsTable, rowid, body)
          SELECT 'delete', old.id, old.body
          WHERE old.msgtype != '${MessageTypes.Sticker}';
        INSERT INTO $ftsTable (rowid, body) SELECT new.id, new.body
          WHERE new.msgtype != '${MessageTypes.Sticker}';
      END''');
    await txn.execute('''
      CREATE TABLE $linksTable (
        message_id INTEGER NOT NULL,
        position INTEGER NOT NULL,
        room_id TEXT NOT NULL,
        origin_server_ts INTEGER NOT NULL,
        url TEXT NOT NULL,
        name TEXT NOT NULL,
        PRIMARY KEY (message_id, position)
      )''');
    await txn.execute(
      'CREATE INDEX ${linksTable}_room_ts '
      'ON $linksTable (room_id, origin_server_ts)',
    );
    const insertLinks =
        '''
      INSERT INTO $linksTable
        (message_id, position, room_id, origin_server_ts, url, name)
      SELECT new.id, key, new.room_id, new.origin_server_ts,
        json_extract(value, '\$.url'), json_extract(value, '\$.name')
      FROM json_each(new.links)
      WHERE new.links IS NOT NULL;''';
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_links_ai AFTER INSERT ON $messagesTable
      BEGIN
        $insertLinks
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_links_ad AFTER DELETE ON $messagesTable
      BEGIN
        DELETE FROM $linksTable WHERE message_id = old.id;
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_links_au
      AFTER UPDATE OF links, room_id, origin_server_ts ON $messagesTable
      BEGIN
        DELETE FROM $linksTable WHERE message_id = old.id;
        $insertLinks
      END''');
    await txn.execute('''
      CREATE TABLE $pendingTable (
        event_id TEXT PRIMARY KEY,
        room_id TEXT NOT NULL,
        session_id TEXT NOT NULL
      )''');
    await txn.execute(
      'CREATE INDEX ${pendingTable}_session '
      'ON $pendingTable (room_id, session_id)',
    );
    await txn.insert(_metaTable, {
      'key': 'schema_version',
      'value': '$schemaVersion',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<void> apply(Iterable<MessageSearchChange> changes) async {
    if (changes.isEmpty) return;
    final batch = _db.batch();
    for (final change in changes) {
      switch (change) {
        case IndexMessage():
          // Keep the text of a newer edit by the same sender.
          batch.rawInsert(
            '''
            INSERT INTO $messagesTable (event_id, room_id, sender,
              origin_server_ts, msgtype, body, content, links, body_ts,
              original_known)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
            ON CONFLICT (event_id) DO UPDATE SET
              room_id = excluded.room_id,
              origin_server_ts = excluded.origin_server_ts,
              original_known = 1,
              msgtype = CASE WHEN $_keepEdit THEN $messagesTable.msgtype
                ELSE excluded.msgtype END,
              body = CASE WHEN $_keepEdit THEN $messagesTable.body
                ELSE excluded.body END,
              content = CASE WHEN $_keepEdit THEN $messagesTable.content
                ELSE excluded.content END,
              links = CASE WHEN $_keepEdit THEN $messagesTable.links
                ELSE excluded.links END,
              body_ts = CASE WHEN $_keepEdit THEN $messagesTable.body_ts
                ELSE excluded.body_ts END,
              edit_event_id = CASE WHEN $_keepEdit
                THEN $messagesTable.edit_event_id END,
              orig_msgtype = CASE WHEN $_keepEdit THEN excluded.msgtype END,
              orig_body = CASE WHEN $_keepEdit THEN excluded.body END,
              orig_content = CASE WHEN $_keepEdit THEN excluded.content END,
              orig_links = CASE WHEN $_keepEdit THEN excluded.links END,
              sender = excluded.sender''',
            [
              change.eventId,
              change.roomId,
              change.sender,
              change.originServerTs,
              change.msgtype,
              change.body,
              change.content,
              change.links,
              change.originServerTs,
            ],
          );
          batch.delete(
            pendingTable,
            where: 'event_id = ?',
            whereArgs: [change.eventId],
          );
        case IndexEdit():
          batch.rawInsert(
            '''
            INSERT INTO $messagesTable (event_id, room_id, sender,
              origin_server_ts, msgtype, body, content, links, body_ts,
              original_known, edit_event_id)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
            ON CONFLICT (event_id) DO UPDATE SET
              orig_msgtype = CASE WHEN $messagesTable.edit_event_id IS NULL
                THEN $messagesTable.msgtype ELSE $messagesTable.orig_msgtype END,
              orig_body = CASE WHEN $messagesTable.edit_event_id IS NULL
                THEN $messagesTable.body ELSE $messagesTable.orig_body END,
              orig_content = CASE WHEN $messagesTable.edit_event_id IS NULL
                THEN $messagesTable.content ELSE $messagesTable.orig_content END,
              orig_links = CASE WHEN $messagesTable.edit_event_id IS NULL
                THEN $messagesTable.links ELSE $messagesTable.orig_links END,
              msgtype = excluded.msgtype,
              body = excluded.body,
              content = excluded.content,
              links = excluded.links,
              body_ts = excluded.body_ts,
              edit_event_id = excluded.edit_event_id
            WHERE excluded.body_ts >= $messagesTable.body_ts
              AND excluded.sender = $messagesTable.sender''',
            [
              change.originalEventId,
              change.roomId,
              change.sender,
              change.editTs,
              change.msgtype,
              change.body,
              change.content,
              change.links,
              change.editTs,
              change.editEventId,
            ],
          );
          batch.delete(
            pendingTable,
            where: 'event_id = ?',
            whereArgs: [change.editEventId],
          );
        case RemoveMessage():
          batch.delete(
            pendingTable,
            where: 'event_id = ?',
            whereArgs: [change.eventId],
          );
          batch.delete(
            messagesTable,
            where: 'event_id = ?',
            whereArgs: [change.eventId],
          );
          batch.rawUpdate(
            '''
            UPDATE $messagesTable SET msgtype = orig_msgtype, body = orig_body,
              content = orig_content, links = orig_links,
              body_ts = origin_server_ts, edit_event_id = NULL,
              orig_msgtype = NULL, orig_body = NULL, orig_content = NULL,
              orig_links = NULL
            WHERE edit_event_id = ? AND original_known = 1''',
            [change.eventId],
          );
          batch.delete(
            messagesTable,
            where: 'edit_event_id = ?',
            whereArgs: [change.eventId],
          );
        case RemoveRoom():
          batch.delete(
            messagesTable,
            where: 'room_id = ?',
            whereArgs: [change.roomId],
          );
          batch.delete(
            pendingTable,
            where: 'room_id = ?',
            whereArgs: [change.roomId],
          );
        case PendingDecryption():
          batch.insert(pendingTable, {
            'event_id': change.eventId,
            'room_id': change.roomId,
            'session_id': change.sessionId,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    await batch.commit(noResult: true);
  }

  static const _isGif =
      "coalesce(json_extract(content, '\$.info.mimetype') = 'image/gif' "
      "OR json_extract(content, '\$.info.\"fi.mau.gif\"') = 1 "
      "OR json_extract(content, '\$.info.\"fi.mau.autoplay\"') = 1, 0)";

  static const _keepEdit =
      '$messagesTable.body_ts > excluded.body_ts '
      'AND $messagesTable.sender = excluded.sender';

  Future<List<MessageSearchHit>> search(
    String query, {
    String? roomId,
    int? before,
    ({int ts, int id})? after,
    int limit = 50,
    int offset = 0,
  }) async {
    final text = _textCondition(query, id: 'm.id', body: 'm.body');
    if (text == null) return [];
    final rows = await _db.rawQuery(
      '''
      SELECT m.id, m.event_id, m.room_id, m.sender, m.origin_server_ts,
        m.msgtype, m.body, m.content
      FROM $messagesTable m
      WHERE ${text.sql} AND m.original_known = 1
        AND m.msgtype != '${MessageTypes.Sticker}'
        ${roomId != null ? 'AND m.room_id = ?' : ''}
        ${before != null ? 'AND m.origin_server_ts < ?' : ''}
        ${after != null ? 'AND (m.origin_server_ts < ? OR (m.origin_server_ts = ? AND m.id < ?))' : ''}
      ORDER BY m.origin_server_ts DESC, m.id DESC
      LIMIT ? OFFSET ?''',
      [
        ...text.args,
        ?roomId,
        ?before,
        if (after != null) ...[after.ts, after.ts, after.id],
        limit,
        offset,
      ],
    );
    return rows.map(_hit).toList();
  }

  Future<List<MessageSearchHit>> messagesOfType(
    Set<String> msgtypes, {
    required String roomId,
    bool includeVoice = true,
    bool? gifs,
    bool distinctUrls = false,
    String? query,
    int limit = 50,
    int offset = 0,
  }) async {
    if (msgtypes.isEmpty) return [];
    final text = query == null
        ? null
        : _textCondition(query, id: 'id', body: 'body');
    final rows = await _db.rawQuery(
      '''
      SELECT id, event_id, room_id, sender, origin_server_ts, msgtype, body,
        content${distinctUrls ? ', MAX(origin_server_ts) AS latest_ts' : ''}
      FROM $messagesTable
      WHERE room_id = ? AND original_known = 1
        AND msgtype IN (${List.filled(msgtypes.length, '?').join(', ')})
        ${includeVoice ? '' : "AND json_type(content, '\$.\"org.matrix.msc3245.voice\"') IS NULL"}
        ${gifs == null ? '' : 'AND ${gifs ? '' : 'NOT '}$_isGif'}
        ${text != null ? 'AND ${text.sql}' : ''}
      ${distinctUrls ? "GROUP BY coalesce(json_extract(content, '\$.url'), json_extract(content, '\$.file.url'), event_id)" : ''}
      ORDER BY ${distinctUrls ? 'latest_ts DESC' : 'origin_server_ts DESC, id DESC'}
      LIMIT ? OFFSET ?''',
      [roomId, ...msgtypes, ...?text?.args, limit, offset],
    );
    return rows.map(_hit).toList();
  }

  static MessageSearchHit _hit(Map<String, Object?> row) => (
    id: row['id'] as int,
    eventId: row['event_id'] as String,
    roomId: row['room_id'] as String,
    sender: row['sender'] as String,
    originServerTs: row['origin_server_ts'] as int,
    msgtype: row['msgtype'] as String,
    body: row['body'] as String,
    content: row['content'] as String?,
  );

  Future<List<MessageSearchLink>> links({
    String? roomId,
    String? query,
    int limit = 50,
    int offset = 0,
  }) async {
    final words = _asciiLower(
      query ?? '',
    ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
    final text = query == null
        ? null
        : _textCondition(query, id: 'm.id', body: 'm.body');
    const linkText = "lower(l.url || ' ' || l.name)";
    final rows = await _db.rawQuery(
      '''
      SELECT m.event_id, l.room_id, m.sender, l.origin_server_ts, l.url, l.name
      FROM $linksTable l JOIN $messagesTable m ON m.id = l.message_id
      WHERE m.original_known = 1
        ${roomId != null ? 'AND l.room_id = ?' : ''}
        ${words.isEmpty ? '' : 'AND ((${[for (final _ in words) "instr($linkText, ?) > 0"].join(' AND ')}) OR (${text!.sql}))'}
      ORDER BY l.origin_server_ts DESC, l.message_id, l.position
      LIMIT ? OFFSET ?''',
      [?roomId, ...words, ...?text?.args, limit, offset],
    );
    return [
      for (final row in rows)
        (
          eventId: row['event_id'] as String,
          roomId: row['room_id'] as String,
          sender: row['sender'] as String,
          originServerTs: row['origin_server_ts'] as int,
          url: row['url'] as String,
          name: row['name'] as String,
        ),
    ];
  }

  Future<String?> getMeta(String key) async {
    final rows = await _db.query(
      _metaTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.firstOrNull?['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    await _db.insert(_metaTable, {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<({String key, String json})>> storedEvents({
    String? after,
    required int limit,
  }) async {
    final tables = await _db.query(
      'sqlite_master',
      columns: ['name'],
      where: 'type = ? AND name = ?',
      whereArgs: ['table', storedEventsTable],
    );
    if (tables.isEmpty) return [];
    final rows = await _db.query(
      storedEventsTable,
      columns: ['k', 'v'],
      where: after == null ? null : 'k > ?',
      whereArgs: after == null ? null : [after],
      orderBy: 'k',
      limit: limit,
    );
    return [
      for (final row in rows)
        if (row['v'] case final String json)
          (key: row['k'] as String, json: json),
    ];
  }

  static final _substringWord = RegExp(
    r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}'
    r'\p{Script=Hangul}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}'
    r'\p{Script=Myanmar}\p{Script=Tibetan}]|[^\p{L}\p{N}\p{M}\p{P}]',
    unicode: true,
  );

  static String _asciiLower(String text) =>
      text.replaceAllMapped(RegExp('[A-Z]'), (m) => m[0]!.toLowerCase());

  static ({String sql, List<Object> args})? _textCondition(
    String query, {
    required String id,
    required String body,
  }) {
    final words = query
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return null;
    final substrings = words.where(_substringWord.hasMatch).toList();
    final match = matchExpression(
      words.where((word) => !_substringWord.hasMatch(word)).join(' '),
    );
    return (
      sql: [
        if (match != null)
          '$id IN (SELECT rowid FROM $ftsTable WHERE $ftsTable MATCH ?)',
        for (final _ in substrings) 'instr(lower($body), ?) > 0',
      ].join(' AND '),
      args: [?match, for (final word in substrings) _asciiLower(word)],
    );
  }

  static String? matchExpression(String query) {
    final words = query
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) => '"${word.replaceAll('"', '""')}"*');
    return words.isEmpty ? null : words.join(' ');
  }
}
