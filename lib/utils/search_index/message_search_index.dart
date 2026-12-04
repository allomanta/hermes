import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

sealed class MessageSearchChange {
  const MessageSearchChange();
}

class IndexMessage extends MessageSearchChange {
  final String eventId, roomId, sender, msgtype, body;
  final String? content;
  final int originServerTs;

  const IndexMessage({
    required this.eventId,
    required this.roomId,
    required this.sender,
    required this.originServerTs,
    required this.msgtype,
    required this.body,
    this.content,
  });
}

class IndexEdit extends MessageSearchChange {
  final String originalEventId, roomId, sender, msgtype, body;
  final String? content;
  final int editTs;

  const IndexEdit({
    required this.originalEventId,
    required this.roomId,
    required this.sender,
    required this.editTs,
    required this.msgtype,
    required this.body,
    this.content,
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

typedef MessageSearchHit = ({
  String eventId,
  String roomId,
  String sender,
  int originServerTs,
  String msgtype,
  String body,
  String? content,
});

extension MessageSearchHitEvent on MessageSearchHit {
  Event toEvent(Room room) => Event(
    content: switch (content) {
      final String json => jsonDecode(json) as Map<String, Object?>,
      null => {'msgtype': msgtype, 'body': body},
    },
    type: EventTypes.Message,
    eventId: eventId,
    senderId: sender,
    originServerTs: DateTime.fromMillisecondsSinceEpoch(originServerTs),
    room: room,
  );
}

class MessageSearchIndex {
  MessageSearchIndex._(this._db);

  final Database _db;

  static const schemaVersion = 2;
  static const messagesTable = 'hermes_search_messages';
  static const ftsTable = 'hermes_search_messages_fts';
  static const _metaTable = 'hermes_search_meta';
  static const storedEventsTable = 'box_events';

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

    for (final suffix in ['ai', 'ad', 'au']) {
      await txn.execute('DROP TRIGGER IF EXISTS ${messagesTable}_$suffix');
    }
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
        body_ts INTEGER NOT NULL,
        original_known INTEGER NOT NULL
      )''');
    await txn.execute(
      'CREATE INDEX ${messagesTable}_room_ts '
      'ON $messagesTable (room_id, origin_server_ts)',
    );
    await txn.execute('''
      CREATE VIRTUAL TABLE $ftsTable USING fts5(
        body,
        content = '$messagesTable',
        content_rowid = 'id',
        tokenize = 'unicode61 remove_diacritics 2'
      )''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_ai AFTER INSERT ON $messagesTable BEGIN
        INSERT INTO $ftsTable (rowid, body) VALUES (new.id, new.body);
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_ad AFTER DELETE ON $messagesTable BEGIN
        INSERT INTO $ftsTable ($ftsTable, rowid, body)
          VALUES ('delete', old.id, old.body);
      END''');
    await txn.execute('''
      CREATE TRIGGER ${messagesTable}_au AFTER UPDATE OF body ON $messagesTable
      BEGIN
        INSERT INTO $ftsTable ($ftsTable, rowid, body)
          VALUES ('delete', old.id, old.body);
        INSERT INTO $ftsTable (rowid, body) VALUES (new.id, new.body);
      END''');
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
              origin_server_ts, msgtype, body, content, body_ts,
              original_known)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1)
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
              body_ts = CASE WHEN $_keepEdit THEN $messagesTable.body_ts
                ELSE excluded.body_ts END,
              sender = excluded.sender''',
            [
              change.eventId,
              change.roomId,
              change.sender,
              change.originServerTs,
              change.msgtype,
              change.body,
              change.content,
              change.originServerTs,
            ],
          );
        case IndexEdit():
          batch.rawInsert(
            '''
            INSERT INTO $messagesTable (event_id, room_id, sender,
              origin_server_ts, msgtype, body, content, body_ts,
              original_known)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
            ON CONFLICT (event_id) DO UPDATE SET
              msgtype = excluded.msgtype,
              body = excluded.body,
              content = excluded.content,
              body_ts = excluded.body_ts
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
              change.editTs,
            ],
          );
        case RemoveMessage():
          batch.delete(
            messagesTable,
            where: 'event_id = ?',
            whereArgs: [change.eventId],
          );
        case RemoveRoom():
          batch.delete(
            messagesTable,
            where: 'room_id = ?',
            whereArgs: [change.roomId],
          );
      }
    }
    await batch.commit(noResult: true);
  }

  static const _keepEdit =
      '$messagesTable.body_ts > excluded.body_ts '
      'AND $messagesTable.sender = excluded.sender';

  Future<List<MessageSearchHit>> search(
    String query, {
    String? roomId,
    int? before,
    int limit = 50,
    int offset = 0,
  }) async {
    final match = matchExpression(query);
    if (match == null) return [];
    final rows = await _db.rawQuery(
      '''
      SELECT m.event_id, m.room_id, m.sender, m.origin_server_ts, m.msgtype,
        m.body, m.content
      FROM $ftsTable f JOIN $messagesTable m ON m.id = f.rowid
      WHERE $ftsTable MATCH ? AND m.original_known = 1
        ${roomId != null ? 'AND m.room_id = ?' : ''}
        ${before != null ? 'AND m.origin_server_ts < ?' : ''}
      ORDER BY m.origin_server_ts DESC
      LIMIT ? OFFSET ?''',
      [match, ?roomId, ?before, limit, offset],
    );
    return [
      for (final row in rows)
        (
          eventId: row['event_id'] as String,
          roomId: row['room_id'] as String,
          sender: row['sender'] as String,
          originServerTs: row['origin_server_ts'] as int,
          msgtype: row['msgtype'] as String,
          body: row['body'] as String,
          content: row['content'] as String?,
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

  static String? matchExpression(String query) {
    final words = query
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) => '"${word.replaceAll('"', '""')}"*');
    return words.isEmpty ? null : words.join(' ');
  }
}
