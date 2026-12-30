import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mime/mime.dart';

import 'api.dart';
import 'source_reader.dart';
import 'source_session.dart';

// These files only represent automatic page loads. User downloads live in
// media/ and are indexed separately, including upgraded or edited books.
String _key(String value) => sha256.convert(utf8.encode(value)).toString();

Future<Directory?> _root(Library db, {bool create = false}) async {
  // Android can alias the app root. Reject links below it, including databases.
  final directory = Directory(db.directoryPath).absolute;
  final app = directory.parent;
  final path = '${await app.resolveSymbolicLinks()}${directory.path.substring(app.path.length)}';
  if (await directory.resolveSymbolicLinks() != path) return null;
  final cache = Directory('$path/manga-cache');
  return await _directory(cache, create: create) ? cache : null;
}

final _bookName = RegExp(r'^[0-9a-f]{64}$');
final _pageName = RegExp(r'^([0-9a-f]{64})-[0-9a-f]{64}\.img$');
final _pendingName = RegExp(r'^[0-9a-f]{64}-[0-9a-f]{64}\.img\.[0-9a-f]{16}\.part$');
const _limit = 8 << 20;

Future<bool> _directory(Directory folder, {bool create = false}) async {
  final type = await FileSystemEntity.type(folder.path, followLinks: false);
  if (type == FileSystemEntityType.notFound && create) {
    await folder.create();
  } else if (type != FileSystemEntityType.directory) {
    return false;
  }
  return await folder.resolveSymbolicLinks() == folder.path;
}

bool _image(Uint8List bytes) => bytes.isNotEmpty && bytes.length <= _limit &&
    lookupMimeType('', headerBytes: bytes)?.startsWith('image/') == true;

Future<Uint8List?> _read(File file) async {
  if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
      await file.length() > _limit) {
    return null;
  }
  final bytes = await file.readAsBytes();
  return _image(bytes) ? bytes : null;
}

Future<void> _store(File file, Uint8List bytes) async {
  if (!_image(bytes) || !await _directory(file.parent)) return;
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  if (type != FileSystemEntityType.notFound && type != FileSystemEntityType.file) return;
  final random = Random.secure();
  final suffix = List.generate(2, (_) => random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')).join();
  final temp = await File('${file.path}.$suffix.part').create(exclusive: true);
  try {
    await temp.writeAsBytes(bytes);
    await temp.rename(file.path);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

Future<Uint8List> mangaImage(
  Library db, String book, String chapter, String link, Map source, {
  bool refresh = false,
  void Function(int)? progress,
  void Function(void Function())? cancel,
}) async {
  // A preloaded page can become visible or be cancelled during the disk read.
  var stopped = false;
  void Function()? abort;
  cancel?.call(() {
    stopped = true;
    abort?.call();
  });
  File? page;
  final target = sourceUri(link, Uri.tryParse(source['bookSourceUrl'] ?? ''));
  final session = await sourceCookie(source, target);
  try {
    final cache = await _root(db, create: true);
    final folder = cache == null ? null : Directory('${cache.path}/${_key(book)}');
    if (folder != null && await _directory(folder, create: true)) {
      // Separate signed-in pages from guest or other account responses.
      final image = _key(jsonEncode([source['bookSourceUrl'], source['lastUpdateTime'], link, session]));
      page = File('${folder.path}/${_key(chapter)}-$image.img');
      if (!refresh) {
        final bytes = await _read(page);
        if (bytes != null && !stopped && session == await sourceCookie(source, target)) return bytes;
      }
    }
  } on FileSystemException {
    // A read-only or full filesystem must not prevent reading online.
    page = null;
  }
  if (stopped) throw const HttpException('请求已取消');
  final bytes = await sourceImage(link, source, progress: progress, cancel: (callback) => abort = callback);
  if (page != null && !stopped && session == await sourceCookie(source, target)) {
    try {
      await _store(page, bytes);
    } on FileSystemException {
      // Keep the successfully loaded image available to the reader.
    }
  }
  return bytes;
}

/// BookHelp.clearComicCache uses the current TOC order and inclusive bounds.
/// Zero disables chapter trimming. Explicit cleanup only removes managed files.
Future<void> cleanMangaCache(Library db, {int retain = 0, int ahead = 10, bool all = false}) async {
  final cache = await _root(db);
  if (cache == null) return;
  final books = <String, Map>{
    if (!all)
      for (final book in await db.books()) _key(book['bookUrl']): book,
  };
  final stale = DateTime.now().subtract(const Duration(days: 1));
  await for (final folder in cache.list(followLinks: false)) {
    if (folder is! Directory || !_bookName.hasMatch(folder.path.split('/').last) || !await _directory(folder)) continue;
    final book = books[folder.path.split('/').last];
    final keep = <String>{};
    if (book != null) {
      final int type = book['type'];
      if (retain <= 0 || type & 64 == 0 || type & 256 != 0 || book['origin'] == 'loc_book') continue;
      final int current = book['durChapterIndex'];
      for (final row in await db.directory(book['bookUrl'])) {
        final int index = row['index'];
        if (index >= current - retain && index <= current + ahead) keep.add(_key(row['url']));
      }
    }
    await for (final file in folder.list(followLinks: false)) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      final page = _pageName.firstMatch(name);
      if ((page != null && !keep.contains(page[1])) ||
          (_pendingName.hasMatch(name) && (await file.lastModified()).isBefore(stale))) {
        await file.delete();
      }
    }
    if (await folder.list(followLinks: false).isEmpty) {
      try {
        await folder.delete();
      } on FileSystemException {
        // An image may have arrived during cleanup. Never delete recursively.
      }
    }
  }
}
