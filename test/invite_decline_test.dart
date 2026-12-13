import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_decline_invite.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

const _roomId = '!invite:fakeServer.notExisting';
const _leavePath = '/client/v3/rooms/!invite%3AfakeServer.notExisting/leave';

Future<Room> _invite(Client client) async {
  await client.database.transaction(
    () => client.handleSync(
      SyncUpdate(
        nextBatch: '',
        rooms: RoomsUpdate(
          invite: {
            _roomId: InvitedRoomUpdate(
              inviteState: [
                StrippedStateEvent(
                  type: EventTypes.RoomMember,
                  stateKey: client.userID,
                  senderId: UserId('@alice:fakeServer.notExisting'),
                  content: {'membership': 'invite'},
                ),
              ],
            ),
          },
        ),
      ),
    ),
  );
  final room = client.getRoomById(RoomId(_roomId))!;
  expect(room.membership, Membership.invite);
  return room;
}

void main() {
  late Client client;

  setUp(() async {
    client = await prepareTestClient(loggedIn: true);
  });
  tearDown(() => client.dispose());

  Map<String, dynamic> postApi() =>
      ((client.httpClient as TimeoutHttpClient).inner as FakeMatrixApi)
          .api['POST']!;

  for (final (name, response) in [
    ('accepted without a synced leave', <String, Object?>{}),
    ('rejected as forbidden', {'errcode': 'M_FORBIDDEN'}),
    ('rejected as not found', {'errcode': 'M_NOT_FOUND'}),
  ]) {
    test('a declined invite is removed locally when $name', () async {
      final room = await _invite(client);
      postApi()[_leavePath] = (_) => response;
      await room.declineInvite();
      expect(
        client.getRoomById(RoomId(_roomId))?.membership,
        isNot(Membership.invite),
      );
    });
  }

  test('other errors keep the invite and are reported', () async {
    final room = await _invite(client);
    postApi()[_leavePath] = (_) => {'errcode': 'M_BAD_JSON'};
    await expectLater(room.declineInvite(), throwsA(isA<MatrixException>()));
    expect(client.getRoomById(RoomId(_roomId))?.membership, Membership.invite);
  });
}
