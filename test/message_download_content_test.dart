import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/events/message_download_content.dart';
import 'package:hermes/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = Client(
      'file test',
      database: await MatrixSdkDatabase.init(
        'file test',
        database: await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
        ),
      ),
    );
    room = Room(id: RoomId('!room:example.org'), client: client);
  });

  Event file(String body, {String? mimetype, Map<String, Object?>? info}) =>
      Event(
        content: {
          'msgtype': MessageTypes.File,
          'body': body,
          'url': 'mxc://example.org/file',
          'info': {'mimetype': ?mimetype, ...?info},
        },
        type: EventTypes.Message,
        eventId: EventId('\$file'),
        senderId: UserId('@alice:example.org'),
        originServerTs: DateTime(2026, 12, 12),
        room: room,
      );

  Future<void> mount(WidgetTester tester, Event event) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Center(
            child: MessageDownloadContent(
              event,
              textColor: Colors.black,
              linkColor: Colors.blue,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  test('PDFs are recognised by type or name', () {
    expect(file('report.pdf').isPdf, isTrue);
    expect(file('REPORT.PDF').isPdf, isTrue);
    expect(file('report', mimetype: 'application/pdf').isPdf, isTrue);
    expect(file('notes.txt', mimetype: 'text/plain').isPdf, isFalse);
    expect(file('archive.pdf.zip').isPdf, isFalse);
  });

  testWidgets('a sender thumbnail is shown above the file name', (
    tester,
  ) async {
    await mount(
      tester,
      file(
        'report.pdf',
        mimetype: 'application/pdf',
        info: {
          'thumbnail_url': 'mxc://example.org/thumb',
          'thumbnail_info': {'w': 600, 'h': 300, 'mimetype': 'image/jpeg'},
        },
      ),
    );
    final thumbnail = find.byKey(const Key('file_thumbnail'));
    expect(thumbnail, findsOneWidget);
    expect(
      find.descendant(of: thumbnail, matching: find.byType(MxcImage)),
      findsOneWidget,
    );
    final size = tester.getSize(thumbnail);
    expect(size.height, moreOrLessEquals(size.width / 2));
    expect(
      tester.getTopLeft(thumbnail).dy,
      lessThan(tester.getTopLeft(find.text('report.pdf')).dy),
    );
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
  });

  testWidgets('tall thumbnails are cropped and files without one are plain', (
    tester,
  ) async {
    await mount(
      tester,
      file(
        'scan.pdf',
        info: {
          'thumbnail_url': 'mxc://example.org/thumb',
          'thumbnail_info': {'w': 300, 'h': 900},
        },
      ),
    );
    expect(tester.getSize(find.byKey(const Key('file_thumbnail'))).height, 280);

    await mount(tester, file('notes.txt', mimetype: 'text/plain'));
    expect(find.byKey(const Key('file_thumbnail')), findsNothing);
    expect(find.byType(MxcImage), findsNothing);
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
