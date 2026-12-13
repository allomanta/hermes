import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/pages/chat/events/video_player.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_video_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Client> _client() async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  return Client(
    'gif test',
    database: await MatrixSdkDatabase.init(
      'gif test',
      database: await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
      ),
    ),
  );
}

Event _video(Client client, Map<String, Object?> info) => Event(
  content: {
    'msgtype': MessageTypes.Video,
    'body': 'video.mp4',
    'url': 'mxc://example.org/video',
    'info': {'mimetype': 'video/mp4', 'w': 270, 'h': 480, ...info},
  },
  type: EventTypes.Message,
  eventId: EventId(r'$video'),
  senderId: UserId('@signal_friend:example.org'),
  originServerTs: DateTime(2026, 12, 4),
  room: Room(id: RoomId('!room:example.org'), client: client),
);

const _bridgedGif = {
  'fi.mau.autoplay': true,
  'fi.mau.gif': true,
  'fi.mau.hide_controls': true,
  'fi.mau.loop': true,
  'fi.mau.no_audio': true,
};

void main() {
  test('bridge flags describe GIF videos', () async {
    final client = await _client();
    final gif = _video(client, _bridgedGif);
    expect(gif.isGifVideo, isTrue);
    expect(gif.loopsVideo, isTrue);
    expect(gif.hidesVideoControls, isTrue);

    final video = _video(client, {});
    expect(video.isGifVideo, isFalse);
    expect(video.loopsVideo, isNull);
    expect(video.hidesVideoControls, isFalse);
    expect(_video(client, {'fi.mau.loop': false}).loopsVideo, isFalse);
  });

  for (final autoplay in [true, false]) {
    testWidgets('a bridged GIF ${autoplay ? 'plays inline' : 'waits for a tap'}'
        ' when autoplay is ${autoplay ? 'on' : 'off'}', (tester) async {
      final client = await _client();
      await AppSettings.autoplayImages.setItem(autoplay);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: EventVideoPlayer(_video(client, _bridgedGif))),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.play_arrow_outlined),
        autoplay ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ordinary videos keep the play button', (tester) async {
    final client = await _client();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: EventVideoPlayer(_video(client, {})))),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.play_arrow_outlined), findsOneWidget);
  });

  test('video files appear only when completely written', () async {
    final dir = Directory.systemTemp.createTempSync('hermes_video');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/clip.mp4';
    final bytes = Uint8List.fromList(List.filled(1 << 20, 7));

    final first = writeVideoFile(path, bytes);
    final second = writeVideoFile(path, bytes);
    expect(File(path).existsSync(), isFalse);
    expect(identical(first, second), isTrue);
    final file = await first;
    expect(file.lengthSync(), bytes.length);
    expect(dir.listSync().map((entry) => entry.path), [path]);

    await writeVideoFile(path, Uint8List(1));
    expect(File(path).lengthSync(), bytes.length);
  });
}
