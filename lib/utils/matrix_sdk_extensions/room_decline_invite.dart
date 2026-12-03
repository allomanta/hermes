// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

extension RoomDeclineInvite on Room {
  /// Declines a pending invite and always drops it from the local cache once
  /// the server has answered.
  ///
  /// If the server no longer considers us invited (the invite was withdrawn,
  /// or declined on another device whose leave this device never synced), the
  /// leave is either a server-side no-op or rejected with `M_FORBIDDEN`. In
  /// both cases no leave arrives via sync, so without this the invite would
  /// stay in the chat list forever. A real invite can always be sent again.
  Future<void> declineInvite() async {
    try {
      await leave();
    } on MatrixException catch (e) {
      if (!{
        MatrixError.M_FORBIDDEN,
        MatrixError.M_NOT_FOUND,
      }.contains(e.error)) {
        rethrow;
      }
      Logs().w(
        'Server rejected declining invite for $id, removing it locally',
        e,
      );
    }
    if (client.getRoomById(id)?.membership != Membership.invite) return;
    await client.database.transaction(
      () => client.handleSync(
        SyncUpdate(
          nextBatch: '',
          rooms: RoomsUpdate(leave: {id: LeftRoomUpdate()}),
        ),
      ),
    );
  }
}
