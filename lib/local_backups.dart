import 'dart:io';

import 'package:path_provider/path_provider.dart';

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
