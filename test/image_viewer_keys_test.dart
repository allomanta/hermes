import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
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

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = Colors.red,
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<ImageViewerController> _openViewer(
  WidgetTester tester, {
  bool loadImages = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final files = loadImages
      ? await tester.runAsync(() => Directory.systemTemp.createTemp('viewer'))
      : null;
  if (files != null) {
    addTearDown(() => tester.runAsync(() => files.delete(recursive: true)));
  }
  final client = Client(
    'viewer test',
    database: await MatrixSdkDatabase.init(
      'viewer test',
      database: await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
      ),
      maxFileSize: 1 << 20,
      fileStorageLocation: files?.uri,
    ),
  );
  final png = loadImages ? await tester.runAsync(() => _png(400, 300)) : null;
  if (loadImages) client.accessToken = 'token';
  final room = Room(id: RoomId('!room:example.org'), client: client);
  final events = [
    for (var i = 3; i >= 1; i--)
      Event(
        content: {
          'msgtype': MessageTypes.Image,
          'body': 'image $i.png',
          'url': 'mxc://example.org/$i',
          if (png != null)
            'info': {'size': png.length, 'mimetype': 'image/png'},
        },
        type: EventTypes.Message,
        eventId: EventId('\$image$i'),
        senderId: UserId('@alice:example.org'),
        originServerTs: DateTime(2026, 12, 4, 12, i),
        room: room,
      ),
  ];
  if (png != null) {
    await tester.runAsync(() async {
      for (var i = 1; i <= 3; i++) {
        await client.database.storeFile(
          Uri.parse('mxc://example.org/$i'),
          png,
          0,
        );
      }
    });
  }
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
  if (loadImages) {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }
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

  testWidgets('double tapping an image zooms in there and back out', (
    tester,
  ) async {
    final viewer = await _openViewer(tester, loadImages: true);
    final image = find.byType(Image);
    expect(tester.getSize(image.first), const Size(400, 300));
    final target = tester.getCenter(image.first) + const Offset(60, 40);
    var time = Duration.zero;
    Future<void> tap() async {
      final gesture = await tester.startGesture(
        target,
        kind: PointerDeviceKind.mouse,
      );
      time += const Duration(milliseconds: 20);
      await gesture.up(timeStamp: time);
      time += const Duration(milliseconds: 80);
    }

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> doubleTap() async {
      await tap();
      await tester.pump(const Duration(milliseconds: 50));
      await tap();
      await settle();
    }

    await tap();
    await settle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(viewer.zoomed.value, isFalse);

    await doubleTap();
    final zoom = viewer.zoomFor(viewer.currentEvent);
    expect(viewer.zoomed.value, isTrue);
    expect(
      zoom.value.getMaxScaleOnAxis(),
      ImageViewerController.doubleTapScale,
    );
    final viewport = tester.renderObject<RenderBox>(
      find.byType(InteractiveViewer).first,
    );
    final local = viewport.globalToLocal(target);
    final scene = zoom.toScene(local);
    expect(scene.dx, moreOrLessEquals(local.dx));
    expect(scene.dy, moreOrLessEquals(local.dy));
    expect(find.byType(ImageViewer), findsOneWidget);

    await doubleTap();
    expect(viewer.zoomed.value, isFalse);
    expect(zoom.value, Matrix4.identity());
    expect(tester.takeException(), isNull);
  });
}
