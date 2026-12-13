import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_links_extension.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:matrix/matrix.dart';

class MessageSearchIndexer {
  MessageSearchIndexer(this.client, this.index) {
    _subscriptions = [
      client.onTimelineEvent.stream.listen(add),
      client.onHistoryEvent.stream.listen(add),
      client.onDecryptedTimelineEvent.stream.listen(add),
      client.onSync.stream.listen(_removeLeftRooms),
    ];
  }

  void _removeLeftRooms(SyncUpdate update) {
    final left = update.rooms?.leave?.keys;
    if (left == null || left.isEmpty) return;
    _pending.addAll(left.map(RemoveRoom.new));
    _flushTimer ??= Timer(flushDelay, flush);
  }

  static const flushDelay = Duration(milliseconds: 200);
  static const storedEventsBatchSize = 250;
  static const storedEventsPause = Duration(milliseconds: 20);
  static const _storedEventsCursor = 'stored_events_cursor';
  static const _storedEventsDone = 'stored_events_done';

  final Client client;
  final MessageSearchIndex index;
  late final List<StreamSubscription<Object>> _subscriptions;
  final _pending = <MessageSearchChange>[];
  final _keySubscriptions = <String, StreamSubscription<String>>{};
  Timer? _flushTimer;
  Future<void> _writing = Future.value();
  bool _disposed = false;
  Future<void>? _storedEvents;

  static final Map<Client, MessageSearchIndexer> _attached = Map.identity();

  static MessageSearchIndexer? attach(Client client) {
    final attached = _attached[client];
    if (attached != null) return attached;
    final index = MessageSearchIndex.forClient(client.clientName);
    if (index == null) return null;
    return _attached[client] = MessageSearchIndexer(client, index);
  }

  static MessageSearchIndexer? of(Client client) => _attached[client];

  static Future<void> flushAll() =>
      Future.wait([for (final indexer in _attached.values) indexer.flush()]);

  void add(Event event) {
    final change = changeFor(event);
    if (change == null) return;
    _queue(change);
    _flushTimer ??= Timer(flushDelay, flush);
  }

  void _queue(MessageSearchChange change) {
    _pending.add(change);
    if (change is PendingDecryption) _watchRoom(change.roomId);
  }

  void _watchRoom(String roomId) {
    if (_disposed || _keySubscriptions.containsKey(roomId)) return;
    final room = client.getRoomById(RoomId(roomId));
    if (room == null) return;
    _keySubscriptions[roomId] = room.onSessionKeyReceived.stream.listen(
      (sessionId) => unawaited(_retryDecryption(room, sessionId)),
    );
  }

  Future<void> _retryDecryption(Room room, String sessionId) async {
    try {
      final encryption = client.encryption;
      if (_disposed || encryption == null) return;
      final session = await encryption.keyManager.loadInboundGroupSession(
        room.id,
        sessionId,
      );
      if (session?.isValid != true) return;
      for (final eventId in await index.pendingEvents(room.id, sessionId)) {
        if (_disposed) return;
        final event = await client.database.getEventById(EventId(eventId), room);
        if (event == null) {
          _queue(RemoveMessage(eventId));
          continue;
        }
        final change = changeFor(encryption.decryptRoomEventSync(event));
        if (change != null && change is! PendingDecryption) _queue(change);
      }
      await flush();
    } catch (e, s) {
      Logs().w('Unable to index messages decrypted later', e, s);
    }
  }

  Future<void> flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pending.isEmpty) return _writing;
    final changes = List.of(_pending);
    _pending.clear();
    return _writing = _writing.then((_) => index.apply(changes)).catchError((
      Object e,
      StackTrace s,
    ) {
      Logs().w('Unable to update the message search index', e, s);
    });
  }

  Future<void> indexStoredEvents() => _storedEvents ??= _indexStoredEvents();

  Future<void> _indexStoredEvents() async {
    try {
      await client.roomsLoading;
      final userId = client.userID;
      if (_disposed || userId == null) return;
      await index.claim(userId);
      if (client.prevBatch != null) {
        await index.retainRooms(
          client.rooms
              .where((room) => room.membership != Membership.leave)
              .map((room) => room.id),
        );
      }
      for (final pending in await index.pendingSessions()) {
        final room = client.getRoomById(RoomId(pending.roomId));
        if (room == null) continue;
        _watchRoom(room.id);
        await _retryDecryption(room, pending.sessionId);
      }
      if (await index.getMeta(_storedEventsDone) != null) return;
      var cursor = await index.getMeta(_storedEventsCursor);
      while (!_disposed) {
        final rows = await index.storedEvents(
          after: cursor,
          limit: storedEventsBatchSize,
        );
        if (rows.isEmpty) {
          await index.setMeta(_storedEventsDone, '1');
          return;
        }
        for (final row in rows) {
          final change = _storedEventChange(row.key, row.json);
          if (change != null) _queue(change);
        }
        await flush();
        cursor = rows.last.key;
        await index.setMeta(_storedEventsCursor, cursor);
        await Future<void>.delayed(storedEventsPause);
      }
    } catch (e, s) {
      Logs().w('Unable to index stored messages for search', e, s);
    }
  }

  MessageSearchChange? _storedEventChange(String key, String json) {
    final separator = key.indexOf('|');
    if (separator < 0) return null;
    final room = client.getRoomById(RoomId(key.substring(0, separator)));
    if (room == null) return null;
    try {
      return changeFor(
        Event.fromJson(jsonDecode(json) as Map<String, Object?>, room),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose({bool discardPending = false}) async {
    _disposed = true;
    if (identical(_attached[client], this)) _attached.remove(client);
    for (final subscription in [
      ..._subscriptions,
      ..._keySubscriptions.values,
    ]) {
      await subscription.cancel();
    }
    _keySubscriptions.clear();
    await _storedEvents;
    if (discardPending) {
      _flushTimer?.cancel();
      _flushTimer = null;
      _pending.clear();
    }
    await flush();
  }

  static const contentMsgtypes = {
    MessageTypes.Image,
    MessageTypes.Video,
    MessageTypes.File,
    MessageTypes.Audio,
    MessageTypes.Sticker,
  };

  static String? _content(Event event) =>
      contentMsgtypes.contains(event.messageType)
      ? jsonEncode(event.content)
      : null;

  static String? _links(Event event) {
    final links = event.sharedLinks;
    if (links.isEmpty) return null;
    return jsonEncode([
      for (final link in links) {'url': link.url, 'name': link.name},
    ]);
  }

  static const _skippedMsgtypes = {
    MessageTypes.BadEncrypted,
    'm.key.verification.request',
  };

  @visibleForTesting
  static MessageSearchChange? changeFor(Event event) {
    if (!event.status.isSynced) return null;

    if (event.type == EventTypes.Redaction) {
      final redacts = event.redacts ?? event.content.tryGet<String>('redacts');
      return redacts == null ? null : RemoveMessage(redacts);
    }
    if (event.type == EventTypes.Encrypted) {
      if (event.redacted) return RemoveMessage(event.eventId);
      final sessionId = event.content.tryGet<String>('session_id');
      return sessionId == null
          ? null
          : PendingDecryption(
              eventId: event.eventId,
              roomId: event.room.id,
              sessionId: sessionId,
            );
    }
    if (event.type != EventTypes.Message && event.type != EventTypes.Sticker) {
      return null;
    }
    if (event.redacted) return RemoveMessage(event.eventId);

    if (event.relationshipType == RelationshipTypes.edit) {
      final originalEventId = event.relationshipEventId;
      final newContent = event.content.tryGetMap<String, Object?>(
        'm.new_content',
      );
      if (originalEventId == null || newContent == null) return null;
      final edited = Event.fromJson({
        ...event.toJson(),
        'content': newContent,
      }, event.room);
      final body = searchText(edited);
      if (body == null) return null;
      return IndexEdit(
        editEventId: event.eventId,
        originalEventId: originalEventId,
        roomId: event.room.id,
        sender: event.senderId,
        editTs: event.originServerTs.millisecondsSinceEpoch,
        msgtype: edited.messageType,
        body: body,
        content: _content(edited),
        links: _links(edited),
      );
    }

    final body = searchText(event);
    if (body == null) return null;
    return IndexMessage(
      eventId: event.eventId,
      roomId: event.room.id,
      sender: event.senderId,
      originServerTs: event.originServerTs.millisecondsSinceEpoch,
      msgtype: event.messageType,
      body: body,
      content: _content(event),
      links: _links(event),
    );
  }

  @visibleForTesting
  static String? searchText(Event event) {
    if (_skippedMsgtypes.contains(event.messageType)) return null;
    // plaintextBody strips the HTML reply fallback; strip the plain one too.
    var text = event.plaintextBody;
    final isReply =
        event.content
            .tryGetMap<String, Object?>('m.relates_to')
            ?.tryGetMap<String, Object?>('m.in_reply_to') !=
        null;
    if (isReply && event.content['format'] == null) {
      final lines = text.split('\n');
      final quoted = lines.takeWhile((line) => line.startsWith('>')).length;
      if (quoted > 0) text = lines.skip(quoted).join('\n');
    }
    text = text.trim();
    return text.isEmpty ? null : text;
  }
}
