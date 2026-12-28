import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/local_backups.dart';

void main() {
  test('只替换最新备份，写入失败仍保留上一个 ZIP 和历史副本', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final source = await File('${directory.path}/source').writeAsString('first');
    final history = await saveLocalBackup(directory, source, latest: false);
    final latest = await saveLocalBackup(directory, source, latest: true);
    await source.writeAsString('second');
    expect((await saveLocalBackup(directory, source, latest: true)).path, latest.path);
    await source.delete();
    await expectLater(saveLocalBackup(directory, source, latest: true), throwsA(isA<FileSystemException>()));
    expect(await history.readAsString(), 'first');
    expect(await latest.readAsString(), 'second');
    expect(await directory.list().length, 2);
  });
}
