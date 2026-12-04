import 'dart:async';

import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:matrix/matrix.dart';

class BackfillService {
  /// Backfill message history for a single [room].
  ///
  /// This paginates older events via the Timeline API and relies on the
  /// SDK/database to persist them locally. Media is not fetched.
  ///
  /// [perRequest] controls how many events to request per pagination call,
  /// [maxEvents] caps the total number of events pulled to avoid unbounded work.
  static Future<void> _running = Future.value();

  static Future<void> _exclusive(Future<void> Function() run) {
    final next = _running.then((_) => run());
    _running = next.catchError((_) {});
    return next;
  }

  static Future<void> backfillRoom(
    Room room, {
    void Function(double?)? setProgress,
    int perRequest = 200,
    int maxEvents = 2000,
    bool includeMedia = false,
    bool Function()? isCancelled,
  }) => _exclusive(
    () => _backfillRoom(
      room,
      setProgress: setProgress,
      perRequest: perRequest,
      maxEvents: maxEvents,
      includeMedia: includeMedia,
      isCancelled: isCancelled,
    ),
  );

  static Future<void> _backfillRoom(
    Room room, {
    void Function(double?)? setProgress,
    required int perRequest,
    required int maxEvents,
    bool includeMedia = false,
    bool Function()? isCancelled,
  }) async {
    if (room.membership != Membership.join || room.isSpace) {
      setProgress?.call(1.0);
      return;
    }

    Timeline? timeline;
    try {
      timeline = await room.getTimeline(onUpdate: () {}, onInsert: (_) {});

      var fetched = 0;
      while (timeline.canRequestHistory &&
          (maxEvents <= 0 || fetched < maxEvents) &&
          isCancelled?.call() != true) {
        final before = timeline.events.length;
        await timeline.requestHistory(historyCount: perRequest);
        final after = timeline.events.length;
        final diff = after - before;
        if (diff <= 0) break;

        if (includeMedia) {
          await _prefetchMedia(
            timeline.events.sublist(before, after),
            isCancelled,
          );
        }

        fetched += diff;
        setProgress?.call(maxEvents > 0 ? fetched / maxEvents : null);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    } catch (e, s) {
      Logs().w('Backfill failed for room ${room.id}', e, s);
    } finally {
      timeline?.cancelSubscriptions();
    }
    setProgress?.call(1.0);
  }

  /// Backfill message history for all joined chats in the given [client].
  ///
  /// You can pass [setProgress] to update a progress indicator in [0,1].
  static Future<void> backfillAllChats(
    Client client, {
    void Function(double?)? setProgress,
    int perRequest = 200,
    int maxPerRoom = 2000,
    bool Function()? isCancelled,
  }) => _exclusive(() async {
    await client.roomsLoading;

    final rooms = client.rooms
        .where((r) => r.membership == Membership.join && !r.isSpace)
        .toList();

    for (final (index, room) in rooms.indexed) {
      if (isCancelled?.call() == true) break;
      await _backfillRoom(
        room,
        perRequest: perRequest,
        maxEvents: maxPerRoom,
        isCancelled: isCancelled,
        setProgress: (progress) =>
            setProgress?.call((index + (progress ?? 0)) / rooms.length),
      );
    }

    setProgress?.call(1.0);
  });

  static Future<void> _prefetchMedia(
    Iterable<Event> events,
    bool Function()? isCancelled,
  ) async {
    for (final event in events) {
      if (isCancelled?.call() == true) return;
      if (!event.hasAttachment) continue;
      try {
        if (event.hasThumbnail && event.isThumbnailSmallEnough) {
          await event.downloadAndDecryptAttachment(getThumbnail: true);
        }
        if (event.isAttachmentSmallEnough) {
          await event.downloadAndDecryptAttachment();
        }
      } catch (e, s) {
        Logs().v('Media prefetch failed for ${event.eventId}', e, s);
      }
    }
  }
}
