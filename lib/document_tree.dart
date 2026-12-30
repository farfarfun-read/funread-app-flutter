import 'dart:io';
import 'dart:isolate';

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';

typedef StorageDocument = ({Uri parent, Uri uri, String name, bool folder, int size, int modified});

// MediaStore and SAF often expose only a numeric ID in the URI. Ask for
// OpenableColumns.DISPLAY_NAME without opening the shared file or retaining access.
Future<String?> documentDisplayName(Uri uri) async {
  if (uri.scheme != 'content' || !Platform.isAndroid) return null;
  return Isolate.run(() {
    try {
      return using((arena) {
        JClass type(String name) => JClass.forName(name)..releasedBy(arena);
        JString string(String value) => value.toJString()..releasedBy(arena);
        final context = androidApplicationContext..releasedBy(arena);
        final resolver = type('android/content/Context').instanceMethodId(
          'getContentResolver', '()Landroid/content/ContentResolver;',
        )(context, JObject.type, [])..releasedBy(arena);
        final uris = type('android/net/Uri');
        final file = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(
          uris, JObject.type, [string(uri.toString())])..releasedBy(arena);
        final name = string('_display_name');
        final columns = JArray.of(JString.type, [name])..releasedBy(arena);
        final cursors = type('android/database/Cursor');
        final cursor = type('android/content/ContentResolver').instanceMethodId(
          'query',
          '(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;',
        )(resolver, JObject.type, [file, columns, null, null, null])..releasedBy(arena);
        try {
          if (!cursors.instanceMethodId('moveToFirst', '()Z')(cursor, jboolean.type, [])) return null;
          final index = cursors.instanceMethodId('getColumnIndex', '(Ljava/lang/String;)I')(cursor, jint.type, [name]);
          if (index < 0) return null;
          return cursors.instanceMethodId('getString', '(I)Ljava/lang/String;')(
              cursor, JString.type, [JValueInt(index)]).toDartString(releaseOriginal: true);
        } finally {
          cursors.instanceMethodId('close', '()V')(cursor, jvoid.type, []);
        }
      });
    } on JThrowable catch (error) {
      error.release();
      return null;
    } on JNullError {
      return null;
    }
  });
}

Future<List<StorageDocument>> documentChildren(Uri folder, {bool persist = false, bool writable = false}) async {
  if (folder.scheme == 'content' && folder.pathSegments.firstOrNull == 'tree') {
    return Isolate.run(() => _treeFiles(folder, persist, writable));
  }
  if (folder.scheme != 'file') throw const FormatException('请选择文件夹');
  final directory = Directory(await Directory.fromUri(folder).resolveSymbolicLinks());
  if (directory.uri != folder) throw const FileSystemException('所选目录已变化');
  final result = <StorageDocument>[];
  await for (final entry in directory.list(followLinks: false)) {
    if (entry is! File && entry is! Directory) continue;
    final info = await entry.stat();
    if (info.type == FileSystemEntityType.notFound) continue;
    result.add((
      name: entry.path.split(Platform.pathSeparator).last,
      parent: folder,
      uri: entry.uri,
      folder: entry is Directory,
      size: info.size,
      modified: info.modified.millisecondsSinceEpoch,
    ));
  }
  return result;
}

// ACTION_OPEN_DOCUMENT_TREE supplies document IDs, not filesystem paths.
List<StorageDocument> _treeFiles(Uri folder, bool persist, bool writable) {
  try {
    return using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final resolver = type('android/content/Context').instanceMethodId(
        'getContentResolver',
        '()Landroid/content/ContentResolver;',
      )(context, JObject.type, [])..releasedBy(arena);
      final provider = type('android/content/ContentResolver');
      final uris = type('android/net/Uri');
      final tree = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(uris, JObject.type, [
        string(folder.toString()),
      ])..releasedBy(arena);
      final docs = type('android/provider/DocumentsContract');
      final nested = folder.pathSegments.length == 4 && folder.pathSegments[2] == 'document';
      final id = docs.staticMethodId(
        nested ? 'getDocumentId' : 'getTreeDocumentId',
        '(Landroid/net/Uri;)Ljava/lang/String;',
      )(docs, JString.type, [tree])..releasedBy(arena);
      const build = '(Landroid/net/Uri;Ljava/lang/String;)Landroid/net/Uri;';
      final children = docs.staticMethodId('buildChildDocumentsUriUsingTree', build)(docs, JObject.type, [tree, id])
        ..releasedBy(arena);
      final document = docs.staticMethodId('buildDocumentUriUsingTree', build);
      final cursor = provider.instanceMethodId(
        'query',
        '(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;',
      )(resolver, JObject.type, [children, null, null, null, null])..releasedBy(arena);
      final cursors = type('android/database/Cursor');
      final files = <StorageDocument>[];
      try {
        final column = cursors.instanceMethodId('getColumnIndexOrThrow', '(Ljava/lang/String;)I');
        JValueInt index(String name) => JValueInt(column(cursor, jint.type, [string(name)]));
        final title = index('_display_name'), key = index('document_id'), mime = index('mime_type');
        final optional = cursors.instanceMethodId('getColumnIndex', '(Ljava/lang/String;)I');
        final number = cursors.instanceMethodId('getLong', '(I)J');
        final size = optional(cursor, jint.type, [string('_size')]);
        final modified = optional(cursor, jint.type, [string('last_modified')]);
        int read(int i) => i < 0 ? 0 : number(cursor, jlong.type, [JValueInt(i)]);
        final next = cursors.instanceMethodId('moveToNext', '()Z');
        final get = cursors.instanceMethodId('getString', '(I)Ljava/lang/String;');
        while (next(cursor, jboolean.type, [])) {
          final name = get(cursor, JString.type, [title]).toDartString(releaseOriginal: true);
          final isDir =
              get(cursor, JString.type, [mime]).toDartString(releaseOriginal: true) == 'vnd.android.document/directory';
          final path = get(cursor, JString.type, [key]);
          final uri = path.use((p) => document(docs, JObject.type, [tree, p]).use((u) => Uri.parse(u.toString())));
          files.add((name: name, parent: folder, uri: uri, folder: isDir, size: read(size), modified: read(modified)));
        }
      } finally {
        cursors.instanceMethodId('close', '()V')(cursor, jvoid.type, []);
      }
      if (persist) {
        final retain = provider.instanceMethodId('takePersistableUriPermission', '(Landroid/net/Uri;I)V');
        try {
          retain(resolver, jvoid.type, [tree, JValueInt(writable ? 3 : 1)]);
        } on JThrowable catch (error) {
          if (!writable) rethrow;
          error.release();
          // Read-only providers can still supply books after restarting the app.
          retain(resolver, jvoid.type, [tree, JValueInt(1)]);
        }
      }
      return files;
    });
  } on JThrowable catch (error) {
    error.release();
    throw const FileSystemException('无法读取文件夹，请重新授权');
  } on JNullError {
    throw const FileSystemException('文件夹不可用');
  }
}

// Only delete the files confirmed by the user, never a directory or a replacement at the same path.
Future<void> deleteDocuments(Iterable<StorageDocument> selected) async {
  final files = selected.toSet();
  if (files.any((doc) => doc.folder)) throw const FileSystemException('不能删除目录');
  for (final parent in files.map((doc) => doc.parent).toSet()) {
    final current = (await documentChildren(parent)).toSet();
    if (!current.containsAll(files.where((doc) => doc.parent == parent))) {
      throw const FileSystemException('文件已变化，请刷新列表');
    }
  }
  for (final doc in files) {
    if (doc.uri.scheme == 'file') {
      final file = File.fromUri(doc.uri);
      if (await file.resolveSymbolicLinks() != file.path) throw const FileSystemException('文件路径已变化');
      await file.delete();
    } else {
      await Isolate.run(() => _removeTreeFile(doc.uri));
    }
  }
}

void _removeTreeFile(Uri file) {
  if (file.scheme != 'content' ||
      file.pathSegments.length != 4 ||
      file.pathSegments.first != 'tree' ||
      file.pathSegments[2] != 'document') {
    throw const FileSystemException('无效的文件地址');
  }
  try {
    using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final resolver = type('android/content/Context').instanceMethodId(
        'getContentResolver',
        '()Landroid/content/ContentResolver;',
      )(context, JObject.type, [])..releasedBy(arena);
      final uris = type('android/net/Uri');
      final uri = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(uris, JObject.type, [
        file.toString().toJString()..releasedBy(arena),
      ])..releasedBy(arena);
      final docs = type('android/provider/DocumentsContract');
      final remove = docs.staticMethodId('deleteDocument', '(Landroid/content/ContentResolver;Landroid/net/Uri;)Z');
      if (!remove(docs, jboolean.type, [resolver, uri])) throw const FileSystemException('删除文件失败');
    });
  } on JThrowable catch (error) {
    error.release();
    throw const FileSystemException('删除失败，请检查文件夹授权');
  }
}
