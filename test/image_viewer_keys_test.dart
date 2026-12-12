import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/image_viewer/image_viewer.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Matrix extends Fake with Diagnosticable implements MatrixState {
  _Matrix(this.client);
  @override
  final Client client;
}

Future<ImageViewerController> _openViewer(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final client = Client(
    'viewer test',
    database: await MatrixSdkDatabase.init(
      'viewer test',
      database: await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
      ),
    ),
  );
  final room = Room(id: '!room:example.org', client: client);
  final events = [
    for (var i = 3; i >= 1; i--)
      Event(
        content: {
          'msgtype': MessageTypes.Image,
          'body': 'image $i.png',
          'url': 'mxc://example.org/$i',
        },
        type: EventTypes.Message,
        eventId: '\$image$i',
        senderId: '@alice:example.org',
        originServerTs: DateTime(2026, 12, 4, 12, i),
        room: room,
      ),
  ];
  final timeline = Timeline(
    room: room,
    chunk: TimelineChunk(events: events),
  );
  addTearDown(timeline.cancelSubscriptions);

  await tester.pumpWidget(
    Provider<MatrixState>.value(
      value: _Matrix(client),
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => ImageViewer(
            events.last,
            timeline: timeline,
            outerContext: context,
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  final viewer = tester.state<ImageViewerController>(find.byType(ImageViewer));
  expect(viewer.currentEvent.eventId, r'$image1');
  return viewer;
}

void main() {
  testWidgets('j/k and the arrow keys move between images', (tester) async {
    final viewer = await _openViewer(tester);

    for (final (key, expected) in [
      (LogicalKeyboardKey.keyJ, r'$image2'),
      (LogicalKeyboardKey.arrowDown, r'$image3'),
      (LogicalKeyboardKey.keyJ, r'$image3'),
      (LogicalKeyboardKey.keyK, r'$image2'),
      (LogicalKeyboardKey.arrowUp, r'$image1'),
      (LogicalKeyboardKey.keyK, r'$image1'),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(viewer.currentEvent.eventId, expected, reason: '$key');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a zoomed image does not swipe to the next one', (tester) async {
    final viewer = await _openViewer(tester);
    Future<void> swipeUp() async {
      await tester.drag(find.byType(PageView), const Offset(0, -400));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    viewer.zoomFor(viewer.currentEvent).value = Matrix4.diagonal3Values(
      2,
      2,
      1,
    );
    await tester.pump();
    expect(viewer.zoomed.value, isTrue);
    await swipeUp();
    expect(viewer.currentEvent.eventId, r'$image1');

    viewer.zoomFor(viewer.currentEvent).value = Matrix4.identity();
    await tester.pump();
    expect(viewer.zoomed.value, isFalse);
    await swipeUp();
    expect(viewer.currentEvent.eventId, r'$image2');
    expect(tester.takeException(), isNull);
  });
}
