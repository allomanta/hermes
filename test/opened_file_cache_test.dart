import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/opened_file_cache.dart';
import 'package:path/path.dart';

void main() {
  late Directory cache;

  setUp(() async {
    cache = Directory(
      join((await Directory.systemTemp.createTemp('opened')).path, 'opened'),
    );
  });

  tearDown(() => cache.parent.delete(recursive: true));

  test('writes the file under its event with a safe name', () async {
    final file = await writeFileToOpen(
      cache,
      eventId: r'$abc/def:example.org',
      fileName: '../../secret/report.pdf',
      bytes: [1, 2, 3],
    );
    expect(file.readAsBytesSync(), [1, 2, 3]);
    expect(basename(file.path), 'report.pdf');
    expect(file.parent.parent.path, cache.path);
    expect(basename(file.parent.path), '_abc_def_example.org');

    for (final name in ['', '.', '..', 'a\\..']) {
      final odd = await writeFileToOpen(
        cache,
        eventId: 'e',
        fileName: name,
        bytes: [0],
      );
      expect(odd.parent.parent.path, cache.path);
      expect(odd.existsSync(), isTrue);
    }
  });

  test('opening again replaces the copy and old copies are removed', () async {
    final first = await writeFileToOpen(
      cache,
      eventId: 'old',
      fileName: 'a.pdf',
      bytes: [1],
    );
    final again = await writeFileToOpen(
      cache,
      eventId: 'old',
      fileName: 'b.pdf',
      bytes: [2],
    );
    expect(first.existsSync(), isFalse);
    expect(again.readAsBytesSync(), [2]);

    final fresh = await writeFileToOpen(
      cache,
      eventId: 'new',
      fileName: 'c.pdf',
      bytes: [3],
      now: DateTime.now().add(const Duration(days: 2)),
    );
    expect(again.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(cache.listSync().map((e) => basename(e.path)), ['new']);
  });
}
