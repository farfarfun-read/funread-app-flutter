import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/local_backups.dart';

void main() {
  test('自动备份拒绝目录链接和非法历史名，超长设备名能写入磁盘', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    const provider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(provider, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(provider, null));
    final source = await File('${root.path}/source').writeAsString('1');
    final outside = await Directory('${root.path}/outside').create();
    final link = await Link('${root.path}/FunReadBackups').create(outside.path);
    await expectLater(backupDirectory(automatic: true), throwsA(isA<FileSystemException>()));
    expect(await outside.list().isEmpty, isTrue);
    await link.delete();
    final directory = await backupDirectory(automatic: true);
    for (final name in ['../backup.zip', 'backup2026-12-30-a/b.zip', 'backup2026-12-30-a\nb.zip', 'backup2026-12-30-%2F.zip']) {
      await expectLater(saveLocalBackup(directory, source, latest: false, historyName: name), throwsFormatException);
    }
    final name = dailyBackupName(DateTime(2026, 12, 30), '📖' * 200);
    expect(utf8.encode(name).length, lessThanOrEqualTo(255));
    final saved = await saveLocalBackup(directory, source, latest: false, historyName: name);
    expect((await localBackupFiles()).single.path, saved.path);
  });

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
