import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uri_content/uri_content.dart';

import 'document_tree.dart';
import 'export_files.dart';

const _storage = FlutterSecureStorage();
const _folderKey = 'funread.backupFolder';

Future<Uri?> selectedBackupFolder() async => savedBookFolder(await _storage.read(key: _folderKey));

Future<void> setBackupFolder(Uri? folder) async {
  if (folder == null) return _storage.delete(key: _folderKey);
  if (savedBookFolder(folder.toString()) != folder || !await retainBookExportFolder(folder)) {
    throw const FileSystemException('请选择可长期读写的文件夹');
  }
  if (folder.scheme == 'file') {
    final directory = Directory.fromUri(folder);
    if (!await directory.exists() || Directory(await directory.resolveSymbolicLinks()).uri != folder) {
      throw const FileSystemException('备份目录不能是链接');
    }
  }
  await _storage.write(key: _folderKey, value: folder.toString());
}

Future<Directory> backupDirectory({bool automatic = false}) async {
  final root = Platform.isAndroid ? await getExternalStorageDirectory() : await getApplicationSupportDirectory();
  if (root == null) throw const FileSystemException('应用专属目录不可用');
  var directory = Directory(await root.resolveSymbolicLinks());
  for (final name in ['FunReadBackups', if (automatic) 'automatic']) {
    directory = Directory('${directory.path}/$name');
    await directory.create();
    if (await directory.resolveSymbolicLinks() != directory.path) throw const FileSystemException('备份目录不可用');
  }
  return directory;
}

String dailyBackupName(DateTime date, String device) {
  final day = date.toIso8601String().split('T').first;
  final suffix = String.fromCharCodes(device.trim().runes.take(56)).replaceAll(RegExp(r'[\x00-\x1f\x7f\\/:*?"<>|%]'), '_');
  return suffix.isEmpty ? 'backup$day.zip' : 'backup$day-$suffix.zip';
}

final _backupName = RegExp(r'^(?:backup(?:\d{4}-\d{2}-\d{2}(?:-[^\x00-\x1f\x7f\\/:*?"<>|%]+)?)?|FunRead-\d+)\.zip$');

Future<List<File>> localBackupFiles() async {
  final copies = <File>[];
  for (final automatic in [false, true]) {
    final folder = await backupDirectory(automatic: automatic);
    await for (final file in folder.list(followLinks: false)) {
      if (file is File && _backupName.hasMatch(file.uri.pathSegments.last)) copies.add(file);
    }
  }
  copies.sort((a, b) => b.path.compareTo(a.path));
  return copies;
}

Future<File> saveLocalBackup(Directory directory, File archive, {required bool latest, String? historyName}) async {
  final name = latest ? 'backup.zip' : historyName ?? 'FunRead-${DateTime.now().microsecondsSinceEpoch}.zip';
  if (!_backupName.hasMatch(name)) throw const FormatException('备份文件名无效');
  // Finish the copy on the destination volume before replacing the previous ZIP.
  final stage = await directory.createTemp('.saving-');
  try {
    final copy = await archive.copy('${stage.path}/backup.zip');
    return await copy.rename('${directory.path}/$name');
  } finally {
    await stage.delete(recursive: true);
  }
}

Future<String> _fingerprint(StorageDocument doc) async {
  final uri = doc.uri;
  if (uri.scheme == 'file' && await File.fromUri(uri).resolveSymbolicLinks() != uri.toFilePath()) {
    throw const FileSystemException('备份文件路径已变化');
  }
  final stream = uri.scheme == 'file' ? File.fromUri(uri).openRead() :
      UriContent().getContentStream(uri, bufferSize: 512 << 10);
  return (await sha256.bind(stream).single).toString();
}

// Never replace a user's backup.zip. Rotate only a verified, unchanged copy from this installation.
Future<String> copyBackupToFolder(File archive, Uri folder, {required bool latest, required bool automatic}) async {
  final key = automatic ? 'funread.lastDailyCopy' : 'funread.lastManualCopy';
  final name = archive.uri.pathSegments.last;
  if (!_backupName.hasMatch(name)) throw const FormatException('备份文件名无效');
  if (folder == archive.parent.uri) return name;
  final files = await documentChildren(folder);
  final target = files.any((f) => f.name == name) ? 'FunRead-${DateTime.now().microsecondsSinceEpoch}.zip' : name;
  if (await selectedBackupFolder() != folder) throw const FileSystemException('备份路径已更改');
  await saveSharedBook(archive, target, folder);
  if (!latest) return target;
  final copy = (await documentChildren(folder)).singleWhere((doc) => !doc.folder && doc.name == target);
  final digest = (await sha256.bind(archive.openRead()).single).toString();
  if (await _fingerprint(copy) != digest) throw const FileSystemException('备份副本校验失败');
  final previous = await _storage.read(key: key);
  await _storage.write(key: key, value: jsonEncode([copy.uri.toString(), copy.size, copy.modified, digest]));
  if (previous != null && await selectedBackupFolder() == folder) {
    if (jsonDecode(previous) case [String uri, int size, int modified, String hash]) {
      final old = files.where((f) => f.uri.toString() == uri && !f.folder && _backupName.hasMatch(f.name) &&
          f.uri != copy.uri && f.size == size && f.modified == modified).firstOrNull;
      if (old != null && await _fingerprint(old) == hash) await deleteDocuments([old]);
    }
  }
  return target;
}
