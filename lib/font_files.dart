import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';
import 'package:uri_content/uri_content.dart';

import 'api.dart' show sourceManagementOrder;

const maxFontBytes = 32 << 20;

bool isFontName(String name) => !name.contains(RegExp(r'[/\\\x00]')) &&
    const {'ttf', 'otf', 'ttc'}.contains(name.split('.').last.toLowerCase()) && name.contains('.');

void checkFont(Uint8List bytes) {
  if (bytes.length > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
  if (bytes.length < 12 ||
      ![0x00010000, 0x4f54544f, 0x74746366].contains(ByteData.sublistView(bytes).getUint32(0))) {
    throw const FormatException('无效的字体文件');
  }
}

Future<String> loadReaderFont(Uint8List bytes) async {
  checkFont(bytes);
  final family = 'FunRead${DateTime.now().microsecondsSinceEpoch}';
  await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  return family;
}

// Flutter cannot unload registered typefaces. Keep previews bounded even when the folder is large.
final _families = <Uri, String>{};
int _previewBytes = 0;
Future<String?> fontPreview(String name, Uri uri) async {
  if (_families.containsKey(uri)) return _families[uri];
  if (_previewBytes >= maxFontBytes) return null;
  final file = await fontFile(name, uri);
  if (await file.length() + _previewBytes > maxFontBytes) return null;
  final bytes = await file.readAsBytes();
  if (_previewBytes + bytes.length > maxFontBytes) return null;
  _previewBytes += bytes.length;
  try {
    return _families[uri] = await loadReaderFont(bytes);
  } catch (_) {
    _previewBytes -= bytes.length;
    rethrow;
  }
}

Future<XFile> fontFile(String name, Uri uri) async {
  if (!isFontName(name)) throw const FormatException('无效的字体文件名');
  if (uri.scheme == 'file') {
    final file = File.fromUri(uri);
    if (await file.resolveSymbolicLinks() != file.path) throw const FileSystemException('字体路径已变化');
    return XFile(file.path);
  }
  if (uri.scheme != 'content') throw const FormatException('无效的字体地址');
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in UriContent().getContentStream(uri, bufferSize: 512 << 10)) {
    if (bytes.length + chunk.length > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
    bytes.add(chunk);
  }
  return XFile.fromData(bytes.takeBytes(), path: name);
}

Future<Map<String, Uri>> fontFiles(Uri folder, Directory? local, {bool persist = false}) async {
  final files = <String, Uri>{};
  Future<void> add(Directory directory) async {
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (isFontName(name)) files.putIfAbsent(name, () => entry.uri);
    }
  }
  if (folder.scheme == 'file') {
    await add(Directory.fromUri(folder));
  } else if (folder.scheme == 'content' && folder.pathSegments.firstOrNull == 'tree') {
    files.addAll(await Isolate.run(() => _treeFonts(folder, persist)));
  } else {
    throw const FormatException('请选择字体文件夹');
  }
  if (local != null && await local.exists()) await add(local);
  if (files.length < 2) return files;
  final names = files.keys.toList();
  final order = sourceManagementOrder(1, true, List.filled(names.length, 0), names);
  return {for (final i in order.first) names[i]: files[names[i]]!};
}

// ACTION_OPEN_DOCUMENT_TREE supplies document IDs, not filesystem paths.
Map<String, Uri> _treeFonts(Uri folder, bool persist) {
  try {
    return using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final resolver = type('android/content/Context')
          .instanceMethodId('getContentResolver', '()Landroid/content/ContentResolver;')(
              context, JObject.type, [])..releasedBy(arena);
      final provider = type('android/content/ContentResolver');
      final uris = type('android/net/Uri');
      final tree = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(
          uris, JObject.type, [string(folder.toString())])..releasedBy(arena);
      final docs = type('android/provider/DocumentsContract');
      final id = docs.staticMethodId('getTreeDocumentId', '(Landroid/net/Uri;)Ljava/lang/String;')(
          docs, JString.type, [tree])..releasedBy(arena);
      const build = '(Landroid/net/Uri;Ljava/lang/String;)Landroid/net/Uri;';
      final children = docs.staticMethodId('buildChildDocumentsUriUsingTree', build)(
          docs, JObject.type, [tree, id])..releasedBy(arena);
      final document = docs.staticMethodId('buildDocumentUriUsingTree', build);
      final cursor = provider.instanceMethodId('query',
          '(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;')(
          resolver, JObject.type, [children, null, null, null, null])..releasedBy(arena);
      final cursors = type('android/database/Cursor');
      final files = <String, Uri>{};
      try {
        final column = cursors.instanceMethodId('getColumnIndexOrThrow', '(Ljava/lang/String;)I');
        JValueInt index(String name) => JValueInt(column(cursor, jint.type, [string(name)]));
        final title = index('_display_name'), key = index('document_id'), mime = index('mime_type');
        final next = cursors.instanceMethodId('moveToNext', '()Z');
        final get = cursors.instanceMethodId('getString', '(I)Ljava/lang/String;');
        while (next(cursor, jboolean.type, [])) {
          final name = get(cursor, JString.type, [title]).toDartString(releaseOriginal: true);
          if (!isFontName(name) || get(cursor, JString.type, [mime])
              .toDartString(releaseOriginal: true) == 'vnd.android.document/directory') {
            continue;
          }
          final path = get(cursor, JString.type, [key]);
          files[name] = path.use((p) => document(docs, JObject.type, [tree, p]).use((u) => Uri.parse(u.toString())));
        }
      } finally {
        cursors.instanceMethodId('close', '()V')(cursor, jvoid.type, []);
      }
      if (persist) {
        provider.instanceMethodId('takePersistableUriPermission', '(Landroid/net/Uri;I)V')(
            resolver, jvoid.type, [tree, JValueInt(1)]);
      }
      return files;
    });
  } on JThrowable catch (error) {
    error.release();
    throw const FileSystemException('无法读取字体文件夹，请重新授权');
  } on JNullError {
    throw const FileSystemException('字体文件夹不可用');
  }
}
