import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/local_backups.dart';
import 'package:funread_app_flutter/local_book_files.dart';
import 'package:funread_app_flutter/servers.dart';

import 'archive_fixture.dart';

const _largeId = 4611686018427387906;
const _serverKey = 'funread.webdav.servers';
const _accountKey = 'funread.webdav';
const _colors = {
  'background': 0xfff6f7fb, 'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff006699,
};

class _NoNetwork extends HttpOverrides {
  final requests = <(String, Uri)>[];
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(requests);
}

class _Client extends Fake implements HttpClient {
  _Client(this.requests);
  final List<(String, Uri)> requests;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requests.add((method, url));
    throw const HttpException('未连接到模拟服务器');
  }
  @override
  void close({bool force = false}) {}
}

class _Shelf extends Fake implements Library {
  String? archive;
  @override
  Future<List<Map>> servers() async => [
    for (final name in ['甲', '乙'])
      {'name':name, 'type':'WEBDAV', 'config':jsonEncode({
        'url':'https://${name == '甲' ? 'a' : 'b'}.example.org/', 'username':'reader', 'password':'new-secret',
      })},
  ];
  @override
  Future<List<Map>> books() async => [
    {'origin': 'loc_book', 'originName': '已入架.txt', 'bookUrl': 'private'},
    {'origin': 'network', 'originName': '第10卷.txt', 'bookUrl': 'remote'},
    if (archive != null) {'origin': 'loc_book', 'originName': '诗.txt', 'bookUrl': 'archive-book',
      'readConfig': {'archiveName': archive}},
  ];
}

class _Books extends Fake implements Dav {
  final requests = <String>[];
  final downloads = <String>[];

  @override
  Future<List<RemoteFile>> remoteBooks(List<String> names) async {
    requests.add(names.join('/'));
    if (names.lastOrNull == '子目录') return [const RemoteFile('诗集.7z')];
    return const [
      RemoteFile('子目录', folder: true),
      RemoteFile('第2卷.txt', size: 1300, modified: 2),
      RemoteFile('第10卷.txt', modified: 3),
      RemoteFile('已入架.txt', modified: 1),
    ];
  }

  @override
  Future<void> downloadBook(List<String> names, RemoteFile row, File target) async {
    downloads.add([...names, row.name].join('/'));
  }
}

class _Downloads extends _Books {
  @override
  Future<List<RemoteFile>> remoteBooks(List<String> names) async =>
      const [RemoteFile('晴.txt'), RemoteFile('雨.txt')];

  @override
  Future<void> downloadBook(List<String> names, RemoteFile row, File target) async {
    downloads.add(row.name);
    await target.writeAsString('第一章\n${row.name} 正文');
  }
}

class _RemoteArchive extends _Books {
  File? concurrent;

  @override
  Future<List<RemoteFile>> remoteBooks(List<String> names) async => const [RemoteFile('选集.zip', revision: '"r1"')];

  @override
  Future<void> downloadBook(List<String> names, RemoteFile row, File target) async {
    expect(row.revision, '"r1"');
    downloads.add([...names, row.name].join('/'));
    await concurrent?.writeAsString('其他程序新建的原件');
    await target.writeAsString('本地压缩包');
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('备份目录只在本机确认后生效，取消或清除不改变已有文件', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp()))!;
    addTearDown(() => root.delete(recursive: true));
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('flutter_file_dialog');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickDirectory');
      return root.uri.toString();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final settings = {'backupUri': root.uri.toString(), 'backupFolder': root.uri.toString()};
    expect(portableSettings(settings), isEmpty);
    expect(androidConfig(settings), isNot(contains(root.path)));
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      colors: _colors, library: _Shelf(), directory: Directory('unused'),
      settings: settings, onSettings: (values) async => fail('授权不得写到可移植偏好中'),
    )));
    await tester.pumpAndSettle();
    final path = find.text('备份路径');
    for (final action in ['取消', '确定']) {
      await tester.scrollUntilVisible(path, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(path);
      await tester.pumpAndSettle();
      await _tap(tester, path);
      expect(find.text('手动输入'), findsOneWidget);
      expect(find.text('自带文件夹选择器'), findsOneWidget);
      await _tap(tester, find.text('系统文件夹选择器'));
      expect(find.textContaining(root.path), findsOneWidget);
      expect(await selectedBackupFolder(), isNull);
      await tester.tap(find.text(action));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (action == '取消') expect(await selectedBackupFolder(), isNull);
    }
    for (var i = 0; i < 50 && await selectedBackupFolder() == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(await selectedBackupFolder(), root.uri);
    await tester.pumpAndSettle();
    final clear = find.byTooltip('恢复应用专属目录');
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await _tap(tester, clear);
    expect(await selectedBackupFolder(), isNull);
    expect(find.text('请选择备份路径'), findsOneWidget);
  });

  test('Android 与 Flutter 只迁移服务器编号和备份开关，不写出账号', () {
    final xml = androidConfig({
      'remoteServerId': _largeId, 'autoCheckNewBackup': false, 'onlyLatestBackup': true,
      'servers': {'secret': 1}, _accountKey: 'secret',
    });
    expect(xml, contains('<long name="remoteServerId" value="$_largeId"'));
    expect(xml, isNot(contains('secret')));
    final result = androidPreferences(xml);
    expect(result['remoteServerId'], _largeId);
    expect(result['autoCheckNewBackup'], isFalse);
    expect(result['onlyLatestBackup'], isTrue);
    expect(portableSettings({'remoteServerId': -2, 'autoCheckNewBackup': 1}), isEmpty);
    expect(portableSettings({'remoteServerId': -1})['remoteServerId'], -1);
  });

  test('原版备份默认不含账号，勾选后只加密已保存的同步密码和书库，错误密码不覆盖设置', () async {
    const passwordKey = 'funread.localPassword';
    const storage = FlutterSecureStorage();
    final root = await Directory.systemTemp.createTemp('fr-android-account-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    const original = ['https://sync.example.org/dav/', '甲&乙', 'sync-only', false, '书架'];
    final saved = jsonEncode({'云端': ['https://s.example.org/', 'reader', 'remote-only', _largeId]});
    FlutterSecureStorage.setMockInitialValues({_serverKey: saved, _accountKey: jsonEncode(original)});
    final settings = androidBackupSettings({'remoteServerId': _largeId}, [{}]);
    final baseline = jsonEncode(settings);
    final address = await exportAndroidBackup(db, settings);
    expect(await db.backupAccounts(address, 'unused'), isEmpty);
    await expectLater(exportAndroidBackup(db, settings, includeAccounts: true),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('本地密码'))));
    const password = '临时样例ä😀';
    await storage.write(key: passwordKey, value: password);
    final path = await exportAndroidBackup(db, settings, includeAccounts: true);
    expect(jsonEncode(settings), baseline);
    final bytes = latin1.decode(await File(path).readAsBytes());
    for (final secret in [password, 'remote-only', 'sync-only', 'https://s.example.org/']) {
      expect(bytes.contains(latin1.decode(utf8.encode(secret))), false);
    }
    await expectLater(db.backupAccounts(path, '错误密码'), throwsFormatException);
    final rows = await db.backupAccounts(path, password);
    expect(rows, [
      ['云端', 'https://s.example.org/', 'reader', 'remote-only', _largeId],
      ['原版 WebDAV', 'https://sync.example.org/dav/书架', '甲&乙', 'sync-only',
        {'url':'https://sync.example.org/dav/', 'folder':'书架'}],
    ]);
    final paths = <String, (String, String)>{};
    restoredServers(rows, [], syncPaths: paths);
    expect(paths, {'原版 WebDAV': ('https://sync.example.org/dav/', '书架')});
    rows.last.last['url'] = 'https://other.example.org/';
    paths.clear();
    restoredServers(rows, [], syncPaths: paths);
    expect(paths, isEmpty);
    expect(await storage.read(key: _accountKey), jsonEncode(original));
    expect(await storage.read(key: _serverKey), saved);
    await storage.delete(key: _accountKey);
    final remote = await exportAndroidBackup(db, settings, includeAccounts: true);
    expect((await db.backupAccounts(remote, password)).single.last, _largeId);
    await storage.delete(key: _serverKey);
    await expectLater(exportAndroidBackup(db, settings, includeAccounts: true), throwsFormatException);
    await storage.write(key: _accountKey, value: 'invalid-with-private-fields');
    await expectLater(exportAndroidBackup(db, settings, includeAccounts: true),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', isNot(contains('private-fields')))));
  });

  testWidgets('选定一个已核对的账号并再次确认才替换同步账号，关闭所有自动联网设置', (tester) async {
    final guard = _NoNetwork();
    const storage = FlutterSecureStorage();
    final previous = jsonEncode(['https://old.invalid/', 'old', 'old-secret', true, 'funread', '本机', true, true]);
    FlutterSecureStorage.setMockInitialValues({_accountKey: previous});
    final writes = <Map>[];
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(MaterialApp(home: BackupScreen(
        colors: _colors, library: _Shelf(), directory: Directory('unused'), settings: const {},
        onSettings: (values) async => writes.add(values),
      )));
      await tester.pumpAndSettle();
      final action = find.text('本地读取升级前书库');
      await tester.scrollUntilVisible(action, 300, scrollable: find.byType(Scrollable).first);
      Future<void> tapDuringImport(Finder item) async {
        await tester.tap(item);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
      for (final accept in [false, true]) {
        await tapDuringImport(action);
        final sync = find.widgetWithText(TextButton, '用作同步账号');
        expect(tester.widget<TextButton>(sync).onPressed, isNull);
        await tapDuringImport(find.text('甲'));
        await tapDuringImport(find.text('乙'));
        expect(tester.widget<TextButton>(sync).onPressed, isNull);
        await tapDuringImport(find.text('乙'));
        await tapDuringImport(sync);
        expect(find.text('替换本机同步账号？'), findsOneWidget);
        expect(find.textContaining('https://a.example.org/'), findsOneWidget);
        expect(find.textContaining('secret'), findsNothing);
        expect(await storage.read(key: _accountKey), previous);
        expect(writes, isEmpty);
        await _tap(tester, find.text(accept ? '确认使用' : '取消').last);
      }
      expect(jsonDecode((await storage.read(key: _accountKey))!), [
        'https://a.example.org/', 'reader', 'new-secret', false, '', '本机', false, false,
      ]);
      expect(await storage.read(key: _serverKey), isNull);
      expect(writes, [{'autoCheckNewBackup': false}]);
      expect(await pendingBackup(0), isNull);
      await syncSavedBook(_Shelf(), 'url', opening: true);
      expect(guard.requests, isEmpty);
    }, guard);
  });

  testWidgets('原版 ZIP 导出只在本次确认中选择账号，取消后不会留下勾选', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      library: _Shelf(), directory: Directory.systemTemp, settings: const {},
      onSettings: (_) async {}, colors: _colors,
    )));
    await tester.pumpAndSettle();
    final action = find.text('本地导出原版 ZIP');
    await tester.scrollUntilVisible(action, 300, scrollable: find.byType(Scrollable).first);
    final checkbox = find.widgetWithText(CheckboxListTile, '包含已保存的 WebDAV 账号和远程书库');
    for (var i = 0; i < 2; i++) {
      await tester.tap(action);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<CheckboxListTile>(checkbox).value, false);
      await tester.ensureVisible(checkbox);
      await tester.pump();
      await tester.tap(checkbox);
      await tester.pump();
      expect(tester.widget<CheckboxListTile>(checkbox).value, true);
      await _tap(tester, find.text('取消').last);
    }
    expect(find.text('远程导入原版账号'), findsOneWidget);
  });

  test('Room、原版 ZIP 和旧 Flutter 账号的标识稳定且不重复', () {
    final ids = <String, int>{};
    final choices = restoredServers([
      {'id': _largeId, 'type': 'WEBDAV', 'name': '书库甲',
        'config': jsonEncode({'url': 'https://a.invalid', 'username': 'reader', 'password': 'sample'})},
      ['书库乙', 'https://b.invalid', 'reader', 'pass', 24],
      ['书库甲', 'https://ignored.invalid', 'ignore', 'pass', 23],
      ['重复', 'https://c.invalid', 'reader', 'pass', 24],
      ['旧版', 'https://d.invalid', 'reader', 'pass'],
      ['无效', 'http://d.invalid', 'reader', 'pass', 25],
    ], [], ids: ids);
    expect(ids, {'书库甲': _largeId, '书库乙': 24, '重复': 24});
    final servers = {for (final entry in choices.entries) entry.key: <dynamic>[...entry.value, ?ids[entry.key]]};
    expect(remoteServerIds(servers), isTrue);
    expect(servers['书库甲']!.last, _largeId);
    expect(servers['书库乙']!.last, 24);
    expect(servers.values.map((row) => row.last).toSet(), hasLength(4));
    final snapshot = jsonEncode(servers);
    expect(remoteServerIds(servers), isFalse);
    expect(jsonEncode(servers), snapshot);
    expect(() => remoteServerIds({'损坏': ['one']}), throwsFormatException);
  });

  test('远程同名书重新下载按原目录和版本匹配，失败保留旧书，成功迁移书签', () async {
    final root = await Directory.systemTemp.createTemp('funread-reimport-');
    addTearDown(() => root.delete(recursive: true));
    final db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    Future<void> save(String path) async {
      await File(path).writeAsString('第一章 山\n旧版本\n第二章 水\n旧文');
    }
    final original = await importPrivateBook(db, root, '山水.txt', save);
    final before = (await db.book(original))!;
    final chapters = await db.directory(original);
    expect(chapters, hasLength(2));
    await db.bookmark(chapters.last, 1, '旧', '书签');
    await expectLater(importPrivateBook(db, root, '山水.txt', save, previous: before), throwsFormatException);
    await expectLater(importPrivateBook(db, root, '山水.txt', save,
        previous: {...before, 'lastCheckTime': 0}, redownload: true), throwsFormatException);
    await expectLater(importPrivateBook(db, root, '山水.txt', (path) async {
      await File(path).writeAsString('第一章 山\n只有一章');
    }, previous: before, redownload: true), throwsFormatException);
    expect((await db.books()).single['bookUrl'], original);
    expect((await db.marks(before)).single['chapterIndex'], 1);
    expect(await Directory('${root.path}/books').list().length, 1);
    final next = await importPrivateBook(db, root, '山水.txt', (path) async {
      await File(path).writeAsString('第一章 山\n新版\n第二章 河\n新增\n第二章 水\n旧文');
    }, previous: before, redownload: true);
    expect(next, isNot(original));
    expect((await db.books()).single['bookUrl'], next);
    expect((await db.marks((await db.book(next))!)).single['chapterIndex'], 2);
    expect(await File(original).readAsString(), contains('旧版本'));
    expect(await File(next).readAsString(), contains('新版'));
  });

  testWidgets('进入选择页不访问网络，旧账号只迁移一次，切换前可取消且编辑不回填密码', (tester) async {
    final settings = {'remoteServerId': _largeId};
    final writes = <Map>[];
    final saved = jsonEncode(['https://default.invalid/dav', 'test', 'secret', false, '书架', '', false, false]);
    FlutterSecureStorage.setMockInitialValues({
      _accountKey: saved,
      _serverKey: jsonEncode({
        '书库甲': ['https://a.invalid', 'reader', 'password', _largeId],
        '书库乙': ['https://b.invalid', 'old', 'password'],
      }),
    });
    final app = MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => BackupScreen(
          remote: true, colors: _colors, library: _Shelf(), directory: Directory('unused'), settings: settings,
          onSettings: (values) async => writes.add(values),
        ),
      )), child: const Text('打开书库')),
    )));
    await tester.pumpWidget(app);
    await _tap(tester, find.text('打开书库'));
    const vault = FlutterSecureStorage();
    final upgraded = (await vault.read(key: _serverKey))!;
    expect(jsonDecode(upgraded)['书库乙'][3], isA<int>());
    expect(tester.widget<ServersPanel>(find.byType(ServersPanel)).selected, '书库甲');
    expect(find.textContaining('/books/'), findsOneWidget);
    await _tap(tester, find.byTooltip('编辑').first);
    expect(find.text('https://a.invalid'), findsWidgets);
    expect(find.text('reader'), findsOneWidget);
    final password = tester.widget<TextField>(find.byType(TextField).last);
    expect(password.obscureText, isTrue);
    expect(password.controller?.text ?? '', isEmpty);
    await _tap(tester, find.text('取消').last);
    await _tap(tester, find.text('书库乙'));
    expect(tester.widget<ServersPanel>(find.byType(ServersPanel)).selected, '书库乙');
    await _tap(tester, find.text('取消'));
    expect(writes, isEmpty);
    await _tap(tester, find.text('打开书库'));
    expect(tester.widget<ServersPanel>(find.byType(ServersPanel)).selected, '书库甲');
    expect(await vault.read(key: _serverKey), upgraded);
    await _tap(tester, find.byTooltip('删除').first);
    await _tap(tester, find.text('移除'));
    expect(writes, [{'remoteServerId': -1}]);
    expect(tester.widget<ServersPanel>(find.byType(ServersPanel)).selected, '');
    expect(await vault.read(key: _accountKey), saved);
  });

  testWidgets('只有确认切换后才访问选中目录，切回默认仍使用原备份账号', (tester) async {
    final guard = _NoNetwork();
    final settings = <String, dynamic>{'remoteServerId': 10};
    final account = jsonEncode(['https://127.0.0.1:1/default', 'test', 'secret', false, 'funread', '', false, false]);
    FlutterSecureStorage.setMockInitialValues({
      _accountKey: account,
      _serverKey: jsonEncode({
        '书库甲': ['https://127.0.0.1:1/a', 'reader', 'password', 10],
        '书库乙': ['https://127.0.0.1:1/b', 'old', 'password', _largeId],
      }),
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(MaterialApp(home: BackupScreen(
        remote: true, colors: _colors, library: _Shelf(), directory: Directory('unused'),
        settings: settings, onSettings: (values) async => settings.addAll(values),
      )));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('书库乙'));
      expect(guard.requests, isEmpty);
      expect(settings['remoteServerId'], 10);
      await _tap(tester, find.text('确认'));
      expect(settings['remoteServerId'], _largeId);
      expect(guard.requests.single, ('PROPFIND', Uri.parse('https://127.0.0.1:1/b/')));
      await _tap(tester, find.byTooltip('更多选项'));
      await _tap(tester, find.widgetWithText(PopupMenuItem<int>, '服务器配置'));
      expect(guard.requests, hasLength(1));
      await _tap(tester, find.text('默认'));
      expect(settings['remoteServerId'], -1);
      expect(guard.requests.last, ('PROPFIND', Uri.parse('https://127.0.0.1:1/default/funread/books/')));
      expect(guard.requests, hasLength(2));
      expect(await const FlutterSecureStorage().read(key: _accountKey), account);
    }, guard);
  });

  testWidgets('改名保留所选服务器的 64 位编号，改地址必须手动填写密码', (tester) async {
    final saved = jsonEncode({'甲': ['https://a.invalid', 'reader', 'pass', _largeId]});
    FlutterSecureStorage.setMockInitialValues({_serverKey: saved});
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      remote: true, colors: _colors, library: _Shelf(), directory: Directory('unused'),
      settings: const {'remoteServerId': _largeId}, onSettings: (_) async => fail('编号不应更改'),
    )));
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('编辑'));
    await tester.enterText(find.byType(TextField).at(1), 'https://b.invalid');
    await _tap(tester, find.text('验证并保存'));
    const vault = FlutterSecureStorage();
    expect(find.text('请填写账号和密码'), findsOneWidget);
    expect(await vault.read(key: _serverKey), saved);
    await _tap(tester, find.byTooltip('编辑'));
    await tester.enterText(find.byType(TextField).first, '山谷');
    await _tap(tester, find.text('验证并保存'));
    expect(tester.widget<ServersPanel>(find.byType(ServersPanel)).selected, '山谷');
    expect(jsonDecode((await vault.read(key: _serverKey))!), {
      '山谷': ['https://a.invalid', 'reader', 'pass', _largeId],
    });
  });

  testWidgets('损坏账号不展示私有地址，不覆盖安全存储，也不触发检查', (tester) async {
    final saved = jsonEncode({'甲': ['https://reader:secret@127.0.0.1:1/', 'reader', 'password']});
    FlutterSecureStorage.setMockInitialValues({_serverKey: saved});
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      remote: true, colors: _colors, library: _Shelf(), directory: Directory('unused'),
      settings: const {}, onSettings: (_) async => fail('损坏配置不应被写入偏好'),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('原有配置已保留'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(await const FlutterSecureStorage().read(key: _serverKey), saved);
  });

  testWidgets('未保存主账号时选择默认只复位编号，保留其他书库', (tester) async {
    final writes = <Map>[];
    final saved = jsonEncode({'书库甲': ['https://a.invalid', 'reader', 'pass', _largeId]});
    FlutterSecureStorage.setMockInitialValues({_serverKey: saved});
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      remote: true, colors: _colors, library: _Shelf(), directory: Directory('unused'),
      settings: const {'remoteServerId': _largeId}, onSettings: (values) async => writes.add(values),
    )));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('默认'));
    expect(writes, [{'remoteServerId': -1}]);
    expect(await const FlutterSecureStorage().read(key: _serverKey), saved);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '确认')).onPressed, isNull);
  });

  testWidgets('启动检查和自动上传分别在本机授权，取消或关闭不影响其他选项', (tester) async {
    final original = ['https://demo.invalid', 'reader', 'pass', true, 'funread', '平板', true];
    final writes = <Map>[];
    FlutterSecureStorage.setMockInitialValues({_accountKey: jsonEncode(original)});
    await tester.pumpWidget(MaterialApp(home: BackupScreen(
      colors: _colors, library: _Shelf(), directory: Directory('unused'),
      settings: const {'autoCheckNewBackup': true}, onSettings: (values) async => writes.add(values),
    )));
    await tester.pumpAndSettle();
    final title = find.text('自动检查新备份');
    await tester.scrollUntilVisible(title, 250, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    const vault = FlutterSecureStorage();
    expect(await checkSavedBackups(0), isNull);
    for (final action in ['取消', '确定']) {
      await tester.tap(title);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('https://demo.invalid/funread/'), findsOneWidget);
      await _tap(tester, find.text(action));
      if (action == '取消') {
        expect(writes, isEmpty);
        expect(jsonDecode((await vault.read(key: _accountKey))!), original);
      }
    }
    expect(jsonDecode((await vault.read(key: _accountKey))!), [...original, true]);
    expect(await checkSavedBackups(0, enabled: false), isNull);
    await _tap(tester, title);
    expect(jsonDecode((await vault.read(key: _accountKey))!), [...original, false]);
    expect(writes, [{'autoCheckNewBackup': true}, {'autoCheckNewBackup': false}]);
    final upload = find.text('自动备份到 WebDAV');
    await tester.ensureVisible(upload);
    await tester.pumpAndSettle();
    for (final action in ['取消', '确定']) {
      await tester.tap(upload);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('https://demo.invalid/funread/'), findsOneWidget);
      expect(find.textContaining('搜索历史'), findsOneWidget);
      await _tap(tester, find.text(action));
      expect(jsonDecode((await vault.read(key: _accountKey))!), [...original, false, if (action == '确定') true]);
    }
    await _tap(tester, upload);
    expect(jsonDecode((await vault.read(key: _accountKey))!), [...original, false, false]);
    expect(writes, hasLength(2));
    expect(portableSettings({'autoBackup': true, 'cloudBackup': true}), isEmpty);
  });

  test('同一时间的远程书保留服务器顺序，切换方向不颠倒同值项，名称排序按数字分段', () {
    final undated = [for (var i = 60; i > 0; i--) RemoteFile('第$i卷.txt')];
    const folder = RemoteFile('目录', folder: true), latest = RemoteFile('最新.txt', modified: 200);
    final mixed = [...undated.take(10), latest, folder, ...undated.skip(10)];
    expect(orderedRemoteBooks(mixed, byName: false, ascending: true), [folder, ...undated, latest]);
    expect(orderedRemoteBooks(mixed, byName: false, ascending: false), [folder, latest, ...undated]);
    expect(orderedRemoteBooks(undated, byName: true, ascending: true), undated.reversed);
    expect(mixed.first, undated.first);
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    expect(bookFileDate(0), epoch.toString().substring(0, 16).replaceAll('-', '/'));
  });

  testWidgets('远程目录优先，按更新时间和自然名称排序，筛选、反选、已入架阅读和压缩包导入', (tester) async {
    final dav = _Books();
    final opened = <String>[];
    final shelf = _Shelf();
    await tester.pumpWidget(MaterialApp(home: RemoteBooks(
      dav: dav, useDefault: true, colors: _colors, library: shelf, directory: Directory('unused'),
      openBook: (url) async => opened.add(url),
      importArchive: (save, {archiveName, onImported}) async { await save('unused'); shelf.archive = archiveName; return true; },
    )));
    await tester.pumpAndSettle();
    expect(dav.requests, ['books']);
    expect(find.text('books/'), findsOneWidget);
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('子目录'), lessThan(top('第10卷.txt')));
    expect(top('第10卷.txt'), lessThan(top('第2卷.txt')));
    await _tap(tester, find.byTooltip('排序'));
    await _tap(tester, find.widgetWithText(CheckedPopupMenuItem<int>, '名称排序'));
    expect(top('第2卷.txt'), lessThan(top('第10卷.txt')));
    await _tap(tester, find.byTooltip('排序'));
    await _tap(tester, find.widgetWithText(CheckedPopupMenuItem<int>, '名称排序'));
    expect(top('第10卷.txt'), lessThan(top('第2卷.txt')));
    expect(top('子目录'), lessThan(top('第10卷.txt')));
    await _tap(tester, find.text('已入架.txt'));
    expect(opened, ['private']);
    await _tap(tester, find.text('第2卷.txt'));
    await _tap(tester, find.text('反选'));
    expect(find.text('全选（1/2）'), findsOneWidget);
    await _tap(tester, find.text('放入书架'));
    expect(find.textContaining('下载并加入书架（1）？\n第10卷.txt'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(dav.downloads, isEmpty);
    await tester.enterText(find.byType(TextField), '第2');
    await tester.pumpAndSettle();
    expect(find.text('第10卷.txt'), findsNothing);
    expect(find.text('全选（0/1）'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('子目录'));
    expect(dav.requests.last, 'books/子目录');
    expect(find.text('books/子目录/'), findsOneWidget);
    expect(find.text(bookFileDate(0)), findsOneWidget);
    await _tap(tester, find.text('全选（0/1）'));
    await _tap(tester, find.text('放入书架'));
    await _tap(tester, find.text('确认'));
    expect(dav.downloads, ['books/子目录/诗集.7z']);
    expect(find.text('全选（0/0）'), findsOneWidget);
    await _tap(tester, find.text('诗集.7z'));
    expect(opened.last, 'archive-book');
    expect(dav.downloads, hasLength(1));
    await _tap(tester, find.text('上级'));
    expect(dav.requests.last, 'books');
    await _tap(tester, find.byTooltip('刷新'));
    expect(dav.requests, ['books', 'books/子目录', 'books', 'books']);
  });

  testWidgets('远程压缩包从目录中选书，缺失时确认后才补下载，保留并发创建的原件', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('funread-remote-archive-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    const archive = '选集.zip';
    final folder = Directory('${root.path}/shared');
    final file = File('${folder.path}/$archive');
    final original = (await tester.runAsync(() async {
      await folder.create();
      await file.writeAsString('本地压缩包');
      return importPrivateBook(db, root, '山海.txt', (path) async {
        await File(path).writeAsString('已有的书');
      }, archiveName: archive);
    }))!;
    final dav = _RemoteArchive();
    final opened = <String>[];
    final shelf = ArchiveLibrary(db);
    await tester.pumpWidget(MaterialApp(home: RemoteBooks(
      dav: dav, useDefault: true, colors: _colors, library: shelf, directory: root, bookFolder: folder.uri,
      openBook: (url) async => opened.add(url),
    )));
    Future<void> tap(String label) async {
      await waitForPicker(tester, label);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }
    await tap(archive);
    await tap('山海.txt');
    await waitForPicker(tester, archive);
    expect(opened, [original]);
    expect(dav.downloads, isEmpty);
    await tester.runAsync(file.delete);
    await tap(archive);
    await waitForPicker(tester, '未能在书籍保存目录找到压缩文件，是否重新导入？');
    await tap('否');
    expect(dav.downloads, isEmpty);
    await tap(archive);
    await tap('确定');
    await tap('子夜.txt');
    await waitForPicker(tester, '未在书架上找到所选书籍, 是否重新导入？');
    await tap('确定');
    await waitForPicker(tester, archive);
    expect(opened, hasLength(2));
    expect(dav.downloads, ['books/$archive']);
    final imported = opened.last;
    await tester.runAsync(() async {
      expect(await file.readAsString(), '本地压缩包');
      expect(await File(imported).readAsString(), '第一章\n子夜.txt 的正文');
      expect(await File(original).readAsString(), '已有的书');
      expect(await db.books(), hasLength(2));
      await file.delete();
    });
    dav.concurrent = file;
    shelf.files = ['子夜.txt'];
    await tap(archive);
    await tap('确定');
    await waitForPicker(tester, archive);
    expect(find.textContaining('压缩包无法另存'), findsOneWidget);
    expect(opened, [original, imported, imported]);
    expect(dav.downloads, hasLength(2));
    await tester.runAsync(() async {
      expect(await file.readAsString(), '其他程序新建的原件');
      expect(await Directory('${root.path}/books').list().length, 2);
      await folder.rename('${root.path}/moved');
    });
    await tap(archive);
    await tap('山海');
    await waitForPicker(tester, archive);
    expect(opened, [original, imported, imported, original]);
    expect(dav.downloads, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('多选先确认，另存原文件失败保留书架副本和目录内旧文件', (tester) async {
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('funread-remote-books-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final folder = Directory('${root.path}/shared');
    final conflict = File('${folder.path}/雨.txt');
    await tester.runAsync(() async {
      await folder.create();
      await conflict.writeAsString('已有原件');
    });
    final dav = _Downloads();
    await tester.pumpWidget(MaterialApp(home: RemoteBooks(
      dav: dav, useDefault: true, colors: _colors, library: db, directory: root, bookFolder: folder.uri,
    )));
    Future<void> waitFor(String text) async {
      for (var i = 0; i < 180; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text(text).evaluate().isNotEmpty && find.byType(LinearProgressIndicator).evaluate().isEmpty) return;
      }
      fail('未等到 $text');
    }
    await waitFor('全选（0/2）');
    await _tap(tester, find.text('全选（0/2）'));
    await _tap(tester, find.text('放入书架'));
    expect(find.textContaining('不覆盖同名文件'), findsOneWidget);
    expect(dav.downloads, isEmpty);
    await tester.tap(find.text('确认'));
    await waitFor('全选（0/0）');
    expect(dav.downloads, unorderedEquals(['晴.txt', '雨.txt']));
    expect(find.textContaining('书架副本已保留'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await conflict.readAsString(), '已有原件');
      expect(await File('${folder.path}/晴.txt').readAsString(), contains('晴.txt 正文'));
      final books = await db.books();
      expect(books, hasLength(2));
      for (final book in books) {
        final local = (await privateBookFile(root, book['bookUrl']))!;
        expect(await local.readAsString(), contains("${book['originName']} 正文"));
      }
    });
  });

  testWidgets('自定义服务器目录按配置原样打开，不附加 books', (tester) async {
    final dav = _Books();
    await tester.pumpWidget(MaterialApp(home: RemoteBooks(
      dav: dav, useDefault: false, colors: _colors, library: _Shelf(), directory: Directory('unused'),
    )));
    await tester.pumpAndSettle();
    expect(dav.requests, ['']);
    expect(find.text('/'), findsOneWidget);
    await _tap(tester, find.text('子目录'));
    expect(dav.requests.last, '子目录');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(dav.requests.last, '');
  });
}
