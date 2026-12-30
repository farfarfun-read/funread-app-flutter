import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:uri_content/uri_content.dart';

import 'api.dart' show sourceManagementOrder;
import 'document_tree.dart';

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
    for (final doc in await documentChildren(folder, persist: persist)) {
      if (!doc.folder && isFontName(doc.name)) files[doc.name] = doc.uri;
    }
  } else {
    throw const FormatException('请选择字体文件夹');
  }
  if (local != null && await local.exists()) await add(local);
  if (files.length < 2) return files;
  final names = files.keys.toList();
  final order = sourceManagementOrder(1, true, List.filled(names.length, 0), names);
  return {for (final i in order.first) names[i]: files[names[i]]!};
}
