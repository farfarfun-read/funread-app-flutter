import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<Directory> backupDirectory() async {
  final root = await getExternalStorageDirectory();
  if (root == null) throw const FileSystemException('应用专属目录不可用');
  final directory = Directory('${root.path}/FunReadBackups');
  await directory.create();
  if (await directory.resolveSymbolicLinks() != '${await root.resolveSymbolicLinks()}/FunReadBackups') {
    throw const FileSystemException('备份目录不可用');
  }
  return directory;
}

Future<File> saveLocalBackup(Directory directory, File archive, {required bool latest}) async {
  // Finish the copy on the destination volume before replacing the previous ZIP.
  final stage = await directory.createTemp('.saving-');
  try {
    final copy = await archive.copy('${stage.path}/backup.zip');
    final name = latest ? 'backup.zip' : 'FunRead-${DateTime.now().microsecondsSinceEpoch}.zip';
    return await copy.rename('${directory.path}/$name');
  } finally {
    await stage.delete(recursive: true);
  }
}
