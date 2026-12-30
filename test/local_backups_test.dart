import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/local_backups.dart';

void main() {
  test('自选目录仅轮换本机未改动的同类副本，原有 ZIP、别名和已撤销目录不写入', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final folder = await Directory('${root.path}/副本').create();
    final alias = await Link('${root.path}/alias').create(folder.path);
    final private = await Directory('${root.path}/FunReadBackups').create();
    final source = await File('${private.path}/backup.zip').writeAsString('第一份');
    final other = await File('${folder.path}/backup.zip').writeAsString('不是本机备份');
    final denied = throwsA(isA<FileSystemException>());
    await expectLater(setBackupFolder(Directory(alias.path).uri), denied);
    await expectLater(setBackupFolder(Uri.parse('https://example.invalid/')), denied);
    expect(await selectedBackupFolder(), isNull);
    Future<File> copy({bool automatic = false, bool latest = true}) async {
      final name = await copyBackupToFolder(source, folder.uri, latest: latest, automatic: automatic);
      return File('${folder.path}/$name');
    }
    await expectLater(copy(), denied);
    await setBackupFolder(folder.uri);
    expect(await selectedBackupFolder(), folder.uri);
    final first = await copy();
    final daily = await copy(automatic: true);
    await source.writeAsString('第二份');
    final second = await copy();
    expect(await first.exists(), isFalse);
    expect(await second.readAsString(), '第二份');
    expect(await daily.readAsString(), '第一份');
    final modified = await second.lastModified();
    await second.writeAsString('已修改');
    await second.setLastModified(modified);
    final third = await copy();
    expect(await second.readAsString(), '已修改');
    await copy(latest: false);
    expect(await third.readAsString(), '第二份');
    await setBackupFolder(null);
    await expectLater(copy(), denied);
    expect(await other.readAsString(), '不是本机备份');
    expect(await folder.list().length, 5);
  });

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
