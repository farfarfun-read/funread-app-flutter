import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';
import 'package:mime/mime.dart';
import 'package:uri_content/uri_content.dart';

import 'document_tree.dart';

// Android looks for chapter templates in Asset/Text and resource files one directory deep.
Future<List<List<String>>?> epubDirectoryAssets(Uri folder) async {
  final assets = <String, Uri>{};
  if (folder.scheme == 'file') {
    final root = Directory.fromUri(folder);
    final directory = Directory(await root.resolveSymbolicLinks());
    if (directory.uri != root.uri) throw const FileSystemException('导出目录不能是链接');
    final template = Directory('${directory.path}/Asset');
    if (!await template.exists()) return null;
    Future<void> scan(Directory current, String prefix) async {
      if (await current.resolveSymbolicLinks() != current.path) throw const FileSystemException('模板目录不能是链接');
      await for (final entry in current.list(followLinks: false)) {
        final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.startsWith('.')) continue;
        if (entry is Directory && prefix.isEmpty) {
          await scan(entry, '$name/');
        } else if (entry is File) {
          _addAsset(assets, '$prefix$name', entry.uri);
        } else if (entry is Link) {
          throw const FileSystemException('模板文件不能是链接');
        }
      }
    }
    await scan(template, '');
  } else if (folder.scheme == 'content' && folder.pathSegments.firstOrNull == 'tree') {
    assets.addAll(await Isolate.run(() {
      final result = <String, Uri>{};
      _accessTree(folder, assets: result);
      return result;
    }));
  } else {
    throw const FileSystemException('导出目录无效');
  }
  if (assets.isEmpty) return null;
  final result = <List<String>>[];
  var total = 0;
  for (final entry in assets.entries) {
    final path = entry.key, uri = entry.value;
    final bytes = BytesBuilder(copy: false);
    if (uri.scheme == 'file') {
      final file = File.fromUri(uri);
      if (await file.resolveSymbolicLinks() != file.path) throw const FileSystemException('模板文件路径已变更');
    }
    final data = uri.scheme == 'file' ? File.fromUri(uri).openRead() :
        UriContent().getContentStream(uri, bufferSize: 256 << 10);
    await for (final chunk in data) {
      total += chunk.length;
      if (total > 32 << 20) throw const FormatException('EPUB 模板资源总大小超过 32 MB');
      bytes.add(chunk);
    }
    final section = path.startsWith('Text/') && path.toLowerCase().endsWith('html');
    result.add([path, base64Encode(bytes.takeBytes()), section ? path.substring(5, path.lastIndexOf('.')) : '']);
  }
  return result;
}

void _addAsset(Map<String, Uri> assets, String path, Uri uri) {
  if (path.split('/').length > 2 || path.contains(RegExp(r'[\\:\x00-\x1f]')) || assets.containsKey(path)) {
    throw const FormatException('EPUB 模板资源文件名无效或重名');
  }
  if (!const {'html', 'xhtml', 'htm', 'css', 'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'avif', 'svg',
      'ttf', 'otf', 'woff', 'woff2', 'js', 'mp3', 'mp4', 'xml'}.contains(path.split('.').last.toLowerCase())) {
    return;
  }
  if (assets.length >= 1024) throw const FormatException('EPUB 模板资源过多');
  assets[path] = uri;
}

Future<bool> retainBookExportFolder(Uri folder) async {
  if (folder.scheme == 'file') return true;
  if (folder.scheme != 'content' || folder.pathSegments.firstOrNull != 'tree') return false;
  try {
    await Isolate.run(() => _accessTree(folder));
    return true;
  } on FileSystemException {
    // Some providers grant access only until the current activity is closed.
    return false;
  }
}

// Only local paths and the tree returned by ACTION_OPEN_DOCUMENT_TREE can
// represent a persistent book folder. Grants never travel with a backup.
Uri? savedBookFolder(Object? raw) {
  if (raw is! String || raw.isEmpty || raw.length > 8192) return null;
  final folder = Uri.tryParse(raw);
  if (folder == null || folder.userInfo.isNotEmpty || folder.hasPort || folder.hasQuery || folder.hasFragment) {
    return null;
  }
  try {
    if (folder.scheme == 'content' && folder.host.isNotEmpty && folder.pathSegments.length == 2 &&
        folder.pathSegments.first == 'tree' && folder.pathSegments.last.isNotEmpty && !folder.pathSegments.last.contains(RegExp(r'[\x00-\x1f]'))) {
      return folder;
    }
    if (folder.scheme != 'file' || folder.host.isNotEmpty || !folder.hasAbsolutePath ||
        folder.pathSegments.any((part) => part.contains(RegExp(r'[/\\\x00-\x1f]')))) {
      return null;
    }
    return Directory.fromUri(folder).uri;
  } on FormatException {
    return null;
  }
}

/// Copy one validated book or archive. Never include its private siblings.
Future<void> saveSharedBook(File source, String name, Uri destination, {Directory? library}) async {
  if (library != null) {
    // Android may address the same private app directory via /data/user/0 and /data/data.
    // Resolve only the trusted library root. A link anywhere below it is still rejected.
    if (source.parent.parent.path != '${library.path}/books') throw const FileSystemException('书籍不在本地书库中');
    source = File('${await library.resolveSymbolicLinks()}${source.path.substring(library.path.length)}');
  }
  if (name.isEmpty || name.length > 512 || name == '.' || name == '..' || name.contains(RegExp(r'[/\\\x00-\x1f]')) ||
      !await source.exists() || await source.resolveSymbolicLinks() != source.path) {
    throw const FileSystemException('文件名或书籍路径无效');
  }
  final folder = savedBookFolder(destination.toString());
  if (folder == null) throw const FileSystemException('保存目录无效');
  if (folder.scheme == 'content' && (await documentChildren(folder)).any((doc) => doc.name == name)) {
    throw const FileSystemException('保存目录已有同名文件');
  }
  await _copyToFolder([source], source.parent, folder, singleName: name);
}

// Each successful export owns one private staging folder, including any TXT sidecars.
Future<void> saveBookExport(File book, Uri destination) async {
  final stage = book.parent;
  if (!stage.parent.path.endsWith('/exports') || !stage.path.startsWith('${stage.parent.path}/share-') ||
      !await book.exists() || await book.resolveSymbolicLinks() != book.path) {
    throw const FileSystemException('导出路径无效');
  }
  final files = <FileSystemEntity>[book];
  await for (final entry in stage.list(followLinks: false)) {
    if (entry.path == book.path) continue;
    if (entry is! Directory) throw const FileSystemException('导出目录含有未知文件');
    files.add(entry);
  }
  await _copyToFolder(files, stage, destination);
}

Future<void> _copyToFolder(List<FileSystemEntity> files, Directory stage, Uri destination, {String? singleName}) async {
  if (destination.scheme == 'content' && destination.pathSegments.firstOrNull == 'tree') {
    await Isolate.run(() => _accessTree(destination, files: files, singleName: singleName));
    return;
  }
  if (destination.scheme != 'file') throw const FileSystemException('保存目录无效');
  final root = Directory.fromUri(destination);
  final folder = Directory(await root.resolveSymbolicLinks());
  if (folder.uri != root.uri) throw const FileSystemException('导出目录不能是链接');
  if (folder.path == stage.path || folder.path.startsWith('${stage.path}/')) {
    throw const FileSystemException('不能将书籍导出到临时目录');
  }
  final created = <FileSystemEntity>[];
  Future<void> copy(FileSystemEntity entry, Directory parent) async {
    final name = singleName ?? entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
    final target = '${parent.path}/$name';
    if (entry is Directory) {
      final child = Directory(target);
      if (!await child.exists()) created.add(await child.create());
      if (await child.resolveSymbolicLinks() != child.path) throw const FileSystemException('导出目录不能是链接');
      await for (final item in entry.list(followLinks: false)) {
        await copy(item, child);
      }
    } else if (entry is File) {
      final file = await File(target).create(exclusive: true);
      created.add(file);
      await entry.openRead().pipe(file.openWrite());
    } else {
      throw const FileSystemException('不能导出文件链接');
    }
  }

  try {
    for (final entry in files) {
      await copy(entry, folder);
    }
  } catch (_) {
    for (final item in created.reversed) {
      try {
        await item.delete();
      } on FileSystemException {
        // Never remove unrelated files added by another process.
      }
    }
    rethrow;
  }
}

// Android's file dialog saves a single document. SAF child IDs preserve the chapter directories.
void _accessTree(Uri folder, {List<FileSystemEntity>? files, Map<String, Uri>? assets, String? singleName}) {
  try {
    using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final resolver = type('android/content/Context')
          .instanceMethodId('getContentResolver', '()Landroid/content/ContentResolver;')(
              context, JObject.type, [])..releasedBy(arena);
      final provider = type('android/content/ContentResolver');
      final uris = type('android/net/Uri');
      final uri = folder.toString().toJString()..releasedBy(arena);
      final tree = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(
          uris, JObject.type, [uri])..releasedBy(arena);
      if (files == null && assets == null) {
        provider.instanceMethodId('takePersistableUriPermission', '(Landroid/net/Uri;I)V')(
            resolver, jvoid.type, [tree, JValueInt(3)]);
        return;
      }
      final docs = type('android/provider/DocumentsContract');
      final id = docs.staticMethodId('getTreeDocumentId', '(Landroid/net/Uri;)Ljava/lang/String;')(
          docs, JString.type, [tree])..releasedBy(arena);
      if (assets != null) {
        final cursors = type('android/database/Cursor');
        const build = '(Landroid/net/Uri;Ljava/lang/String;)Landroid/net/Uri;';
        final children = docs.staticMethodId('buildChildDocumentsUriUsingTree', build);
        final document = docs.staticMethodId('buildDocumentUriUsingTree', build);
        final query = provider.instanceMethodId('query',
            '(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;');
        final column = cursors.instanceMethodId('getColumnIndexOrThrow', '(Ljava/lang/String;)I');
        final next = cursors.instanceMethodId('moveToNext', '()Z');
        final get = cursors.instanceMethodId('getString', '(I)Ljava/lang/String;');
        void scan(JString parent, String? prefix) {
          using((level) {
            final list = children(docs, JObject.type, [tree, parent])..releasedBy(level);
            final cursor = query(resolver, JObject.type, [list, null, null, null, null])..releasedBy(level);
            try {
              JValueInt index(String name) => JValueInt(column(cursor, jint.type, [name.toJString()..releasedBy(level)]));
              final title = index('_display_name'), key = index('document_id'), mime = index('mime_type');
              while (next(cursor, jboolean.type, [])) {
                final name = get(cursor, JString.type, [title]).toDartString(releaseOriginal: true);
                if (name.isEmpty || name.startsWith('.') || name.contains('/') || prefix == null && name != 'Asset') continue;
                final directory = get(cursor, JString.type, [mime]).toDartString(releaseOriginal: true)
                    == 'vnd.android.document/directory';
                get(cursor, JString.type, [key]).use((child) {
                  if (directory && (prefix == null || prefix.isEmpty)) {
                    scan(child, prefix == null ? '' : '$name/');
                  } else if (!directory && prefix != null) {
                    final path = document(docs, JObject.type, [tree, child]).use((uri) => Uri.parse(uri.toString()));
                    _addAsset(assets, '$prefix$name', path);
                  }
                });
              }
            } finally {
              cursors.instanceMethodId('close', '()V')(cursor, jvoid.type, []);
            }
          });
        }
        scan(id, null);
        return;
      }
      final root = docs.staticMethodId('buildDocumentUriUsingTree',
          '(Landroid/net/Uri;Ljava/lang/String;)Landroid/net/Uri;')(docs, JObject.type, [tree, id])..releasedBy(arena);
      final create = docs.staticMethodId('createDocument',
          '(Landroid/content/ContentResolver;Landroid/net/Uri;Ljava/lang/String;Ljava/lang/String;)Landroid/net/Uri;');
      final delete = docs.staticMethodId('deleteDocument', '(Landroid/content/ContentResolver;Landroid/net/Uri;)Z');
      final open = provider.instanceMethodId('openOutputStream', '(Landroid/net/Uri;)Ljava/io/OutputStream;');
      final stream = type('java/io/OutputStream');
      final write = stream.instanceMethodId('write', '([BII)V');
      final close = stream.instanceMethodId('close', '()V');
      final inputs = type('java/io/FileInputStream');
      final openInput = inputs.constructorId('(Ljava/lang/String;)V');
      final read = inputs.instanceMethodId('read', '([B)I');
      final closeInput = inputs.instanceMethodId('close', '()V');
      final bytes = JByteArray(256 << 10)..releasedBy(arena);
      final created = <JObject>[];

      void copy(List<FileSystemEntity> source, JObject parent) {
        for (final entry in source) {
          if (entry is! Directory && entry is! File) throw const FileSystemException('不能导出文件链接');
          final name = singleName ?? entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
          final mime = entry is Directory ? 'vnd.android.document/directory' : lookupMimeType(name) ?? 'application/octet-stream';
          using((item) {
            final doc = create(docs, JObject.type, [
              resolver, parent, mime.toJString()..releasedBy(item), name.toJString()..releasedBy(item),
            ])..releasedBy(identical(parent, root) ? arena : item);
            if (identical(parent, root)) created.add(doc);
            if (entry is Directory) return copy(entry.listSync(followLinks: false), doc);
            final output = open(resolver, JObject.type, [doc])..releasedBy(item);
            try {
              final input = openInput(inputs, [entry.path.toJString()..releasedBy(item)])..releasedBy(item);
              try {
                while (true) {
                  final n = read(input, jint.type, [bytes]);
                  if (n < 0) break;
                  write(output, jvoid.type, [bytes, JValueInt(0), JValueInt(n)]);
                }
              } finally {
                closeInput(input, jvoid.type, []);
              }
            } finally {
              close(output, jvoid.type, []);
            }
          });
        }
      }
      try {
        copy(files!, root);
      } catch (_) {
        // Delete only roots returned by createDocument in this invocation.
        for (final doc in created.reversed) {
          try {
            delete(docs, jboolean.type, [resolver, doc]);
          } on JThrowable catch (error) {
            error.release();
          }
        }
        rethrow;
      }
    });
  } on JThrowable catch (error) {
    error.release();
    throw const FileSystemException('文件夹写入失败，请检查授权和剩余空间');
  } on JNullError {
    throw const FileSystemException('无法创建文件，请重新选择导出文件夹');
  }
}
