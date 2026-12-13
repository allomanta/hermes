import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/backfill_service.dart';
import 'package:matrix/matrix.dart';

class _Timeline extends Fake implements Timeline {
  _Timeline(this.room, {this.pages = 3, this.failAt});

  @override
  final _Room room;
  final int pages;
  final int? failAt;
  int requests = 0;
  bool cancelled = false;

  @override
  final List<Event> events = [];

  @override
  bool get canRequestHistory => requests < pages;

  @override
  Future<void> requestHistory({
    int historyCount = Room.defaultHistoryCount,
    StateFilter? filter,
    Direction direction = Direction.b,
  }) async {
    requests++;
    room.onRequest?.call();
    if (requests == failAt) throw Exception('network');
    for (var i = 0; i < historyCount; i++) {
      events.add(
        Event(
          content: {'msgtype': MessageTypes.Text, 'body': '$i'},
          type: EventTypes.Message,
          eventId: EventId('\$${room.id}-$requests-$i'),
          senderId: UserId('@alice:example.org'),
          originServerTs: DateTime(2026),
          room: room,
        ),
      );
    }
  }

  @override
  void cancelSubscriptions() => cancelled = true;
}

class _Room extends Fake implements Room {
  _Room(this.id, {this.pages = 3, this.failAt});

  @override
  final RoomId id;
  final int pages;
  final int? failAt;
  final timelines = <_Timeline>[];
  void Function()? onRequest;

  @override
  Membership get membership => Membership.join;
  @override
  bool get isSpace => false;

  @override
  Future<Timeline> getTimeline({
    void Function(int index)? onChange,
    void Function(int index)? onRemove,
    void Function(int insertID)? onInsert,
    void Function()? onNewEvent,
    void Function()? onUpdate,
    String? eventContextId,
    int? limit = Room.defaultHistoryCount,
  }) async {
    final timeline = _Timeline(this, pages: pages, failAt: failAt);
    timelines.add(timeline);
    return timeline;
  }
}

class _Client extends Fake implements Client {
  _Client(this.rooms);
  @override
  final List<Room> rooms;
  @override
  Future<void>? get roomsLoading => null;
}

void main() {
  test('a room is paged until its history ends and then released', () async {
    final room = _Room(RoomId('!a'), pages: 3);
    final progress = <double?>[];
    await BackfillService.backfillRoom(
      room,
      perRequest: 10,
      maxEvents: 0,
      setProgress: progress.add,
    );
    expect(room.timelines.single.requests, 3);
    expect(room.timelines.single.cancelled, isTrue);
    expect(progress.last, 1.0);
  });

  test('a failing room still releases its timeline', () async {
    final room = _Room(RoomId('!a'), pages: 5, failAt: 2);
    await BackfillService.backfillRoom(room, perRequest: 10);
    expect(room.timelines.single.requests, 2);
    expect(room.timelines.single.cancelled, isTrue);
  });

  test('all chats reuse the room backfill and can be cancelled', () async {
    var cancelled = false;
    final rooms = [
      _Room(RoomId('!a'), pages: 2),
      _Room(RoomId('!b'), pages: 5),
      _Room(RoomId('!c'), pages: 2),
    ];
    rooms[1].onRequest = () {
      if (rooms[1].timelines.single.requests == 2) cancelled = true;
    };
    final progress = <double?>[];
    await BackfillService.backfillAllChats(
      _Client(rooms),
      perRequest: 10,
      maxPerRoom: 0,
      isCancelled: () => cancelled,
      setProgress: progress.add,
    );
    expect(rooms[0].timelines.single.requests, 2);
    expect(rooms[1].timelines.single.requests, 2);
    expect(rooms[1].timelines.single.cancelled, isTrue);
    expect(rooms[2].timelines, isEmpty);
    expect(progress.where((p) => p != null && p > 1), isEmpty);
    expect(progress.last, 1.0);
  });

  test('a second backfill waits for the first one to stop', () async {
    final order = <String>[];
    final first = _Room(RoomId('!a'), pages: 3)
      ..onRequest = () => order.add('a');
    final second = _Room(RoomId('!b'), pages: 3)
      ..onRequest = () => order.add('b');
    await Future.wait([
      BackfillService.backfillRoom(first, perRequest: 10, maxEvents: 0),
      BackfillService.backfillRoom(second, perRequest: 10, maxEvents: 0),
    ]);
    expect(order, ['a', 'a', 'a', 'b', 'b', 'b']);
  });
}
