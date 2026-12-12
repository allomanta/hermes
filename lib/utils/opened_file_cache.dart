import 'dart:io';

import 'package:path/path.dart';

Future<File> writeFileToOpen(
  Directory cache, {
  required String eventId,
  required String fileName,
  required List<int> bytes,
  DateTime? now,
  Duration keepFor = const Duration(days: 1),
}) async {
  final cutoff = (now ?? DateTime.now()).subtract(keepFor);
  if (await cache.exists()) {
    await for (final entry in cache.list()) {
      try {
        if ((await entry.stat()).modified.isBefore(cutoff)) {
          await entry.delete(recursive: true);
        }
      } on FileSystemException catch (_) {}
    }
  }
  final folder = Directory(
    join(cache.path, eventId.replaceAll(RegExp(r'[^\w.-]'), '_')),
  );
  if (await folder.exists()) await folder.delete(recursive: true);
  await folder.create(recursive: true);
  final file = File(join(folder.path, _safeName(fileName)));
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

String _safeName(String name) {
  final safe = name
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\x00-\x1f:*?"<>|]'), '_');
  return safe.isEmpty || safe == '.' || safe == '..' ? 'file' : safe;
}
