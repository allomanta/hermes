import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/matrix_sdk_extensions/space_rooms_extension.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/space_child.dart';

class _Room extends Fake implements Room {
  _Room(
    this.id,
    this.client, {
    this.isSpace = false,
    this.membership = Membership.join,
    this.childIds = const [],
  });

  @override
  final RoomId id;
  @override
  final _Client client;
  @override
  final bool isSpace;
  @override
  final Membership membership;
  final List<String> childIds;

  @override
  List<SpaceChild> get spaceChildren => [
    for (final childId in childIds)
      SpaceChild.fromState(
        StrippedStateEvent(
          type: EventTypes.SpaceChild,
          stateKey: childId,
          senderId: UserId('@me:example.org'),
          content: {
            'via': ['example.org'],
          },
        ),
      ),
  ];
}

class _Client extends Fake implements Client {
  @override
  final rooms = <Room>[];

  @override
  Room? getRoomById(String id) => rooms.where((r) => r.id == id).firstOrNull;

  @override
  Future<GetSpaceHierarchyResponse> getSpaceHierarchy(
    String roomId, {
    bool? suggestedOnly,
    int? limit,
    int? maxDepth,
    String? from,
  }) => throw StateError('no hierarchy requests');
}

void main() {
  test('lists the chats the space page shows, in room order', () {
    final client = _Client();
    final space = _Room(
      RoomId('!space'),
      client,
      isSpace: true,
      childIds: ['!b', '!sub', '!left', '!invite', '!unknown'],
    );
    client.rooms.addAll([
      _Room(RoomId('!c'), client),
      _Room(RoomId('!sub'), client, isSpace: true, childIds: ['!c', '!deep']),
      _Room(RoomId('!b'), client),
      _Room(RoomId('!left'), client, membership: Membership.leave),
      _Room(RoomId('!invite'), client, membership: Membership.invite),
      _Room(RoomId('!deep'), client, isSpace: true, childIds: ['!a']),
      _Room(RoomId('!a'), client),
      _Room(RoomId('!other'), client),
      space,
    ]);

    expect(space.spaceViewRooms().map((r) => r.id), ['!b', '!invite']);
  });

  test('chats outside spaces can hide space children', () {
    final client = _Client();
    client.rooms.addAll([
      _Room(RoomId('!a'), client),
      _Room(RoomId('!space'), client, isSpace: true, childIds: ['!b']),
      _Room(RoomId('!b'), client),
      _Room(RoomId('!c'), client),
    ]);
    expect(client.navigableChats(hideRoomsInSpaces: false).map((r) => r.id), [
      '!a',
      '!b',
      '!c',
    ]);
    expect(client.navigableChats(hideRoomsInSpaces: true).map((r) => r.id), [
      '!a',
      '!c',
    ]);
  });

  test('the next chat wraps around and starts at an edge', () {
    final client = _Client();
    final rooms = [
      _Room(RoomId('!a'), client),
      _Room(RoomId('!b'), client),
      _Room(RoomId('!c'), client),
    ];
    expect(rooms.nextAfter('!a', reverse: false)?.id, '!b');
    expect(rooms.nextAfter('!c', reverse: false)?.id, '!a');
    expect(rooms.nextAfter('!a', reverse: true)?.id, '!c');
    expect(rooms.nextAfter('!other', reverse: false)?.id, '!a');
    expect(rooms.nextAfter('!other', reverse: true)?.id, '!c');
    expect(<Room>[].nextAfter('!a', reverse: false), isNull);
  });
}
