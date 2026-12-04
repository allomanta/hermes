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
  final String id;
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
          senderId: '@me:example.org',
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
  test('lists joined rooms of a space and its subspaces in room order', () {
    final client = _Client();
    final space = _Room(
      '!space',
      client,
      isSpace: true,
      childIds: ['!b', '!sub', '!left', '!unknown'],
    );
    client.rooms.addAll([
      _Room('!c', client),
      _Room('!sub', client, isSpace: true, childIds: ['!c', '!deep']),
      _Room('!b', client),
      _Room('!left', client, membership: Membership.leave),
      _Room('!deep', client, isSpace: true, childIds: ['!a']),
      _Room('!a', client),
      _Room('!other', client),
      space,
    ]);

    expect(space.joinedSpaceRooms().map((r) => r.id), ['!c', '!b']);
  });
}
