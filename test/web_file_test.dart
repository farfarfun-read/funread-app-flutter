import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_book_info.dart';
import 'package:funread_app_flutter/library_offline.dart' show privateBookFile;
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/reader_choice.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:funread_app_flutter/web_file.dart';

class _Loopback extends HttpOverrides {}

const _text = '第一章 山\n夜色如水\n第二章 河\n晨光初照';

// The native archive reader is Android-only. Keep the real database and import transaction.
class _ArchiveLibrary extends Fake implements Library {
  _ArchiveLibrary(this.db);
  final Library db;
  int count = 2;

  @override
  String get directoryPath => db.directoryPath;
  @override
  String get bookExportFileName => db.bookExportFileName;
  @override
  Future<Map> source(bool rss, String key) => db.source(rss, key);
  @override
  Future<String> sourceVariable(String key) => db.sourceVariable(key);
  @override
  Future<Map?> book(String url) => db.book(url);
  @override
  Future<List> unpack(String url) async {
    final file = File(url);
    expect(await file.readAsString(), 'archive');
    final folder = await Directory('${file.parent.path}/entries').create();
    for (var i = 0; i < count; i++) {
      await File('${folder.path}/$i.txt').writeAsString('第$i本\n$_text');
    }
    return [for (var i = 0; i < count; i++) ['$i.txt', '选项$i.txt']];
  }

  @override
  Future<String> importLocal(String url, String filename, {
    int? pages, Map? previous, String? charset, String? archiveName, int? remoteRevision, Map<int, String> groups = const {},
    Map? webFile,
  }) => db.importLocal(url, filename, archiveName: archiveName, webFile: webFile, groups: groups);
}

class _Fixture {
  late Directory root, shared;
  late Library db;
  late String origin;
  late Map source;
  late Map book = {'origin': origin, 'bookUrl': '$origin/start', 'originName': '书站', 'name': '', 'author': ''};
  final requests = <String>[];
  final headers = <String?>[];
  bool disconnected = false;
  bool exploreOnly = false;
  bool appPathAlias = false;
  String artwork = '<img src="/art.jpg">';
  String links = '''
    <a href="other.unknown">未知文件</a>
    <a href="other.bin">其他</a>
    <a href="book.php?token=temporary">书籍</a>
    <a href="./book.php?token=temporary">重复</a>
    <a href="file:///private">无效</a>
    <a href="https://forged@invalid.test/a.txt">无效</a>
    <a href='../hint,{"type":"TXT","method":"POST","headers":{"Cookie":"fake"}}'>类型</a>
  ''';

  Future<void> setup() async {
    FlutterSecureStorage.setMockInitialValues({});
    final previous = HttpOverrides.current;
    HttpOverrides.global = _Loopback();
    addTearDown(() => HttpOverrides.global = previous);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    origin = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final response = request.response;
      requests.add('${request.method} ${request.uri}');
      headers.addAll([request.headers.value('Authorization'), request.headers.value('Cookie')]);
      switch (request.uri.path) {
        case '/discover':
          response.headers.contentType = ContentType.html;
          response.write('<a href="/start">山河</a>');
        case '/start':
          return response.redirect(Uri.parse('/folder/detail'));
        case '/folder/detail':
          response.headers.contentType = ContentType.html;
          response.write('<main><h1>山河</h1><b>作者：林</b><p>简介正文</p>$artwork$links</main>');
        case '/folder/book.php':
          response.headers.set('content-disposition', "attachment; filename*=UTF-8''%E5%B1%B1.txt");
          response.headers.contentType = ContentType.text;
          if (request.method != 'HEAD') response.write(_text);
        case '/redirect':
          return response.redirect(Uri.parse('novel.epub'));
        case '/localized':
          response.headers.set('content-disposition', "attachment; filename=book.txt; filename*=GBK'zh'%D6%D0%CE%C4.txt");
        case '/mirrors.json':
          response.headers.contentType = ContentType.json;
          response.write('{"name":"书","urls":["a.txt","b.txt","a.txt"]}');
        case '/changed.txt':
          await db.saveVariable(origin, 'private', 'updated');
          response.headers.contentType = ContentType.text;
          response.write(_text);
        case '/wait':
        case '/wait.txt':
          final socket = await response.detachSocket(writeHeaders: false);
          socket.listen((_) {}, onDone: () {
            disconnected = true;
            socket.destroy();
          });
          return;
        case '/failure.txt':
          response.headers.contentType = ContentType.json;
          response.write('{"error":"failed"}');
        case '/hint':
          if (request.method == 'HEAD') {
            response.statusCode = HttpStatus.methodNotAllowed;
          } else {
            response.headers.contentType = ContentType.text;
            response.write(_text);
          }
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
    final temp = await Directory.systemTemp.createTemp('fr-web-file-');
    addTearDown(() => temp.delete(recursive: true));
    root = temp;
    if (appPathAlias) {
      final data = await Directory('${temp.path}/data').create();
      final alias = await Link('${temp.path}/user0').create(data.path);
      root = await Directory('${alias.path}/databases').create();
    }
    shared = await Directory('${temp.path}/shared').create();
    db = await Library.open(root.path, 'zh_CN');
    addTearDown(db.close);
    await db.importSources(false, false, [{
      'bookSourceType': 3, 'bookSourceUrl': origin, 'bookSourceName': '书站',
      if (exploreOnly) ...{
        'enabled': false, 'enabledExplore': true, 'exploreUrl': '/discover',
        'ruleExplore': {'bookList': 'a', 'name': 'text', 'bookUrl': 'href'},
      },
      'header': {'Cookie': 'fake', 'Authorization': 'fake'},
      'ruleBookInfo': {
        'init': 'main', 'name': 'h1@text', 'author': 'b@text', 'intro': 'p@text', 'coverUrl': 'img@src',
        'downloadUrls': 'a@href', 'tocUrl': 'a@href',
      },
    }]);
    await db.saveVariable(origin, '', 'private');
    source = await db.runtimeSource(await db.source(false, origin));
  }

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 300 && !ready(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(ready(), isTrue, reason: '$requests ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}');
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> open(WidgetTester tester, {
    void Function(String)? read, Map? group, Map? saved, Future<Uri?> Function()? folder,
    Future<String> Function(String)? findCover, Future<void> Function(String)? editOrigin, bool landscape = false,
  }) async {
    if (!landscape && tester.view.physicalSize.aspectRatio > 1) {
      tester.view.physicalSize = tester.view.physicalSize.flipped;
      addTearDown(tester.view.resetPhysicalSize);
    }
    final before = requests.length;
    await tester.pumpWidget(MaterialApp(home: LibraryBookInfo(
      library: db, saved: saved, matches: saved == null ? [(source, book)] : const [],
      colors: const {
        'primary': 0xff000000, 'background': 0xffffffff, 'bottom': 0xffffffff,
        'text': 0xff333333, 'secondary': 0xff666666, 'summary': 0xff666666, 'accent': 0xff006622,
      },
      cover: (_, {background = false}) => const SizedBox.expand(), findCover: findCover,
      loadCover: (_) => null, editOrigin: editOrigin ?? (_) async {}, search: (_) async {},
      pickGroups: (_) async => group == null ? null : ([group], group['groupId'] as int, false),
      pickSource: (_) async => null, savedAction: (_, _) async => null,
      read: (path, {chapter, position, keepPreview, changed}) async {
        expect(keepPreview, isNull);
        read?.call(path);
      },
      bookFolder: folder ?? () async => shared.uri,
    )));
    await waitFor(tester, () => find.text('山河').evaluate().isNotEmpty &&
        requests.skip(before).contains('GET /folder/detail'));
    expect(find.text('查看目录'), landscape ? findsOneWidget : findsNothing);
    expect(find.textContaining('目录：'), landscape ? findsOneWidget : findsNothing);
    expect(requests.skip(before).where((request) => request.startsWith('GET ')), ['GET /start', 'GET /folder/detail']);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await waitFor(tester, () => target.evaluate().isNotEmpty);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('下载地址按最终详情地址展开、去重，镜像不能注入请求选项，调试跳过目录', () async {
    final f = _Fixture();
    await f.setup();
    final book = await onlineDetails(f.source, {...f.book, 'tocUrl': 'old'});
    expect(book, isNot(contains('tocUrl')));
    expect(book['downloadUrls'], [
      '${f.origin}/folder/other.unknown', '${f.origin}/folder/other.bin',
      '${f.origin}/folder/book.php?token=temporary', '${f.origin}/hint,{"type":"txt"}',
    ]);
    await expectLater(onlineDirectory(f.source, book), throwsFormatException);
    final messages = await debugSource(f.source, false, f.book['bookUrl']).toList();
    expect(messages.last, contains('跳过解析目录'));
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'GET /start', 'GET /folder/detail']);
    final direct = await webFileChoice(f.source, book, book['downloadUrls'][1]);
    expect(direct.name, 'other.bin');
    final encoded = await webFileChoice(f.source, book, book['downloadUrls'][2]);
    expect(encoded.name, '山.txt');
    final redirect = await webFileChoice(f.source, book, '${f.origin}/redirect');
    expect(redirect.name, 'novel.epub');
    final hint = await webFileChoice(f.source, book, book['downloadUrls'][3]);
    expect(hint.name, '山河 作者：林.txt');
    final file = File('${f.root.path}/copy.txt');
    await downloadWebFile(hint.url, f.source, file);
    expect(await file.readAsString(), _text);
    expect(f.requests.skip(4), ['HEAD /folder/book.php?token=temporary', 'HEAD /redirect', 'HEAD /hint', 'GET /hint']);
    expect(f.headers, everyElement(isNull));
    for (final path in ['failure.txt', 'folder/detail']) {
      await expectLater(downloadWebFile(Uri.parse('${f.origin}/$path'), f.source, file), throwsFormatException);
      expect(await file.readAsString(), _text);
    }
    f.links = '<a href="file:///bad">坏链接</a>';
    await expectLater(onlineDetails(f.source, f.book), throwsA(isA<FormatException>()
        .having((e) => e.message, 'message', '下载链接为空')));
    final script = {...f.source, 'ruleBookInfo': {
      'name': 'h1@text', 'downloadUrls': '@js:["/one.txt", "two.txt", "/one.txt"]',
    }};
    expect((await onlineDetails(script, f.book))['downloadUrls'], ['${f.origin}/one.txt', '${f.origin}/folder/two.txt']);
  });

  test('下载地址支持逐条替换、列表脚本和 JSON 数组，文件名支持非 UTF-8 编码', () async {
    final f = _Fixture()..links = '<a href="1">甲</a><a href="2">乙</a>';
    await f.setup();
    final names = await webFileChoice(f.source, f.book, '${f.origin}/localized');
    expect(names.name, '中文.txt');
    final script = {...f.source, 'ruleBookInfo': {
      'name': 'h1@text',
      'downloadUrls': 'a@href##^##/book/@js:result.map(x => x + ".txt")',
    }};
    expect((await onlineDetails(script, f.book))['downloadUrls'], ['${f.origin}/book/1.txt', '${f.origin}/book/2.txt']);
    final json = {...f.source, 'ruleBookInfo': {'name': r'$.name', 'downloadUrls': r'$.urls'}};
    final data = await onlineDetails(json, {...f.book, 'bookUrl': '${f.origin}/mirrors.json'});
    expect(data['downloadUrls'], ['${f.origin}/a.txt', '${f.origin}/b.txt']);
  });

  test('内嵌文件要求 Base64 且不能为空，文件名不会接受路径或控制符', () async {
    final f = _Fixture();
    await f.setup();
    final data = Uri.dataFromBytes(utf8.encode(_text), mimeType: 'text/plain');
    final choice = await webFileChoice(f.source, {'name': '../甲\n乙'}, '$data');
    expect(choice.name, '.._甲_乙.txt');
    final file = File('${f.root.path}/copy.txt');
    await downloadWebFile(choice.url, f.source, file);
    expect(await file.readAsString(), _text);
    expect(() => webFileTarget('data:text/plain,a'), throwsFormatException);
    await expectLater(downloadWebFile(Uri.parse('data:text/plain;base64,'), f.source, file), throwsFormatException);
    expect(f.requests, isEmpty);
  });

  test('应用根目录可以有别名，书库、书籍目录、单本目录和文件都不能重定向', () async {
    final f = _Fixture()..appPathAlias = true;
    await f.setup();
    final path = '${f.root.path}/books/one/book.txt';
    final file = await File(path).create(recursive: true);
    await file.writeAsString('山泉');
    expect((await privateBookFile(f.root, path))?.path, path);
    final otherRoot = await Link('${f.root.parent.path}/other').create(f.root.path);
    expect(await privateBookFile(Directory(otherRoot.path), '${otherRoot.path}/books/one/book.txt'), isNull);
    final link = await Link('${file.parent.path}/book.md').create(path);
    expect(await privateBookFile(f.root, link.path), isNull);
    final other = await Link('${f.root.path}/books/other').create(file.parent.path);
    expect(await privateBookFile(f.root, '${other.path}/book.txt'), isNull);
    final books = await file.parent.parent.rename('${f.root.path}/other-books');
    await Link('${f.root.path}/books').create(books.path);
    expect(await privateBookFile(f.root, path), isNull);
  });

  testWidgets('横屏文件书源保留目录入口，尚未下载时提示空目录，旋转后阅读仍使用原链接', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 320);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final f = _Fixture()..links = '<a href="book.php">下载</a>';
    await tester.runAsync(f.setup);
    await f.open(tester, landscape: true);
    await f.waitFor(tester, () => f.requests.contains('HEAD /folder/book.php'));
    await f.tap(tester, '查看目录');
    await f.waitFor(tester, () => find.text('目录列表为空').evaluate().isNotEmpty);
    expect(find.text('山.txt'), findsNothing);
    expect(await tester.runAsync(f.db.books), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    expect(find.text('查看目录'), findsNothing);
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('山.txt').evaluate().isNotEmpty);
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'HEAD /folder/book.php']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('详情取消未知格式，确认阅读后下载入架，离线章节、元数据与备份可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final f = _Fixture()..appPathAlias = true;
    await tester.runAsync(f.setup);
    String? opened;
    await f.open(tester, read: (path) => opened = path);
    await f.waitFor(tester, () => f.requests.contains('HEAD /hint'));
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'HEAD /folder/other.unknown',
      'HEAD /folder/book.php?token=temporary', 'HEAD /hint']);
    final group = tester.getCenter(find.ancestor(of: find.text('设置分组'), matching: find.byType(InkWell)).first);
    expect(tester.getCenter(find.text('设置分组')).dy, group.dy - .5);
    expect(tester.getCenter(find.text('分组：未分组')).dy, group.dy - .5);
    expect(tester.getTopLeft(find.byType(SelectableText)).dy - group.dy, 79);
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('other.bin').evaluate().isNotEmpty);
    expect(tester.getSize(find.byType(ReaderChoiceList)), const Size(320, 256));
    expect(tester.getTopLeft(find.text('other.bin')).dx, 24);
    expect(tester.getCenter(find.text('山.txt')).dy - tester.getCenter(find.text('other.bin')).dy, 48);
    await f.tap(tester, 'other.bin');
    await f.waitFor(tester, () => find.text('打开方式').evaluate().isNotEmpty);
    expect(tester.getTopLeft(find.text('提醒')).dx, 24);
    expect(tester.getRect(find.widgetWithText(TextButton, '打开方式')).left, 12);
    expect(tester.getCenter(find.text('打开方式')).dx, 52);
    expect(tester.getCenter(find.text('否')).dx, greaterThan(240));
    expect(find.textContaining('文件 other.bin 不受支持'), findsOneWidget);
    await f.tap(tester, '否');
    expect(f.requests, isNot(contains('GET /folder/other.bin')));
    expect(await tester.runAsync(f.db.books), isEmpty);
    await f.tap(tester, '阅读');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => opened != null && find.text('查看目录').evaluate().isNotEmpty);
    await f.waitFor(tester, () => find.text('${utf8.encode(_text).length} b').evaluate().isNotEmpty);
    expect(f.requests.where((row) => row.startsWith('HEAD /folder/book.php')), hasLength(1));
    await tester.runAsync(() async {
      final book = (await f.db.books()).single;
      final path = book['bookUrl'];
      expect(opened, path);
      expect(path, endsWith('/book.txt'));
      expect(book['origin'], 'loc_book');
      expect(book['type'], 264);
      expect(book['name'], '山河');
      expect(book['author'], '林');
      expect(book['intro'], '简介正文');
      expect(book['coverUrl'], '${f.origin}/art.jpg');
      expect(jsonEncode(book), isNot(contains('temporary')));
      expect(book['variable'], isNot(contains('private')));
      expect(await f.db.localChapter((await f.db.directory(path)).last), contains('晨光初照'));
      expect(await File('${f.shared.path}/山河 作者：林.txt').readAsString(), _text);
      expect(await Directory('${f.root.path}/books').list().length, 1);
      final backup = await f.db.backup({});
      final target = await Library.open('${f.root.path}/restored', 'zh_CN');
      addTearDown(target.close);
      final copy = await File('${target.directoryPath}/backups/one/save.zip').create(recursive: true);
      await File(backup).copy(copy.path);
      expect((await target.restore(copy.path))['books'], 1);
      final restored = (await target.books()).single;
      expect(restored['name'], '山河');
      expect(restored['coverUrl'], book['coverUrl']);
      expect(await target.localChapter((await target.directory(restored['bookUrl'])).last), contains('晨光初照'));
    });
  });

  testWidgets('文件书源详情异步补全封面，入架前不写书库，下载后保留结果', (tester) async {
    final f = _Fixture()..artwork = ''..links = '<a href="book.php">山河</a>';
    await tester.runAsync(f.setup);
    final queries = <String>[];
    final cover = '${f.origin}/found.jpg';
    await f.open(tester, findCover: (name) async { queries.add(name); return cover; });
    expect(queries, ['山河']);
    expect(await tester.runAsync(f.db.books), isEmpty);
    await f.tap(tester, '放入书架');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('删除书籍').evaluate().isNotEmpty);
    await tester.runAsync(() async {
      final row = (await f.db.books()).single;
      expect((await f.db.book(row['bookUrl']))!['customCoverUrl'], cover);
    });
    expect(queries, ['山河']);
  });

  testWidgets('下载失败只隐藏当前链接，重新打开沿用其余名称，刷新详情后可重试', (tester) async {
    final f = _Fixture()..links = '<a href="/failure.txt">错误</a><a href="book.php">正常</a>';
    await tester.runAsync(f.setup);
    await f.open(tester);
    await f.tap(tester, '放入书架');
    await f.waitFor(tester, () => find.text('山.txt').evaluate().isNotEmpty);
    await f.tap(tester, 'failure.txt');
    await f.waitFor(tester, () => find.textContaining('未收到书籍文件').evaluate().isNotEmpty);
    expect(await tester.runAsync(f.db.books), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('山.txt').evaluate().isNotEmpty);
    expect(find.text('failure.txt'), findsNothing);
    expect(f.requests.where((request) => request == 'HEAD /folder/book.php'), hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新'));
    await f.waitFor(tester, () => f.requests.where((request) => request == 'HEAD /folder/book.php').length == 2);
    await f.tap(tester, '放入书架');
    await f.waitFor(tester, () => find.text('failure.txt').evaluate().isNotEmpty);
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('查看目录').evaluate().isNotEmpty);
    expect(f.requests.where((request) => request == 'GET /failure.txt'), hasLength(1));
    expect(f.requests.last, 'GET /folder/book.php');
    expect(await tester.runAsync(f.db.books), hasLength(1));
  });

  testWidgets('停止下载及时断开，继续放入书架不会打开阅读，也不会覆盖目录已有文件', (tester) async {
    final f = _Fixture()..links = '<a href="/wait.txt">等待</a><a href="book.php">下载</a>';
    await tester.runAsync(f.setup);
    final existing = File('${f.shared.path}/山河 作者：林.txt');
    await tester.runAsync(() => existing.writeAsString('保留'));
    await f.open(tester, read: (_) => fail('放入书架不应直接阅读'));
    await f.tap(tester, '放入书架');
    await f.tap(tester, 'wait.txt');
    await f.waitFor(tester, () => f.requests.contains('GET /wait.txt'));
    await f.tap(tester, '取消');
    await f.waitFor(tester, () => f.disconnected && find.text('取消').evaluate().isEmpty);
    expect(await tester.runAsync(f.db.books), isEmpty);
    await f.tap(tester, '放入书架');
    await f.waitFor(tester, () => find.text('wait.txt').evaluate().isNotEmpty);
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('删除书籍').evaluate().isNotEmpty);
    expect(find.textContaining('另存原文件失败'), findsOneWidget);
    expect(await tester.runAsync(existing.readAsString), '保留');
    expect(await tester.runAsync(() => Directory('${f.root.path}/books').list().length), 1);
  });

  testWidgets('网址添加仅保存资料，已入架详情首次阅读时重新获取地址，确认后原位转成本地书', (tester) async {
    final f = _Fixture()..links = '<a href="book.php?token=old">文件</a>';
    await tester.runAsync(f.setup);
    final saved = (await tester.runAsync(() async {
      final web = LibraryWeb(f.db, f.root);
      await web.handle('/saveBook', {}, jsonEncode({
        ...f.book, 'fromExplore': true, 'downloadUrls': ['${f.origin}/untrusted.txt'], 'variable': '{"secret":"private"}',
      }), null, () => true);
      final rows = await web.handle('/getBookshelf', {}, '', null, () => true) as List;
      expect(rows.single['type'], 136);
      expect(rows.single['totalChapterNum'], 0);
      expect(rows.single['canUpdate'], 0);
      expect(jsonEncode(rows), isNot(contains('token=')));
      expect(jsonEncode(rows), isNot(contains('untrusted')));
      expect(jsonEncode(rows), isNot(contains('fromExplore')));
      expect(await f.db.directory(f.book['bookUrl']), isEmpty);
      await expectLater(web.handle('/getChapterList', {'url': [f.book['bookUrl']]}, '', null, () => true),
          throwsFormatException);
      return (await f.db.books()).single;
    }))!;
    expect(saved['variable'], isNull);
    f.links = '<a href="book.php?token=new">文件</a>';
    String? opened;
    await f.open(tester, saved: saved, read: (path) => opened = path);
    expect(find.text('删除书籍'), findsOneWidget);
    await f.tap(tester, '阅读');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => opened != null && find.text('查看目录').evaluate().isNotEmpty);
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'GET /start', 'GET /folder/detail',
      'HEAD /folder/book.php?token=new', 'GET /folder/book.php?token=new']);
    expect(await tester.runAsync(() => f.db.book(f.book['bookUrl'])), isNull);
    final row = (await tester.runAsync(f.db.books))!.single;
    expect(row['bookUrl'], opened);
    expect(row['origin'], 'loc_book');
    expect(row['type'], 264);
  });

  testWidgets('分组只保存资料，阅读时复查书源变量，恢复后转成本地书仍保留分组', (tester) async {
    final f = _Fixture()..links = '<a href="book.php">下载</a>';
    await tester.runAsync(f.setup);
    final group = (await tester.runAsync(() async {
      await f.db.saveGroup(null, '选读', 0, true, null);
      return (await f.db.groups(all: true)).singleWhere((row) => row['groupName'] == '选读');
    }))!;
    await f.open(tester, group: group);
    await f.tap(tester, '设置分组');
    await f.waitFor(tester, () => find.text('删除书籍').evaluate().isNotEmpty);
    expect(find.text('山.txt'), findsNothing);
    expect(f.requests, isNot(contains('GET /folder/book.php')));
    final metadata = (await tester.runAsync(f.db.books))!.single;
    expect(metadata['group'], group['groupId']);
    expect(metadata['type'], 136);
    expect(metadata['totalChapterNum'], 0);
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('山.txt').evaluate().isNotEmpty);
    await tester.runAsync(() => f.db.saveVariable(f.origin, 'private', 'changed'));
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.textContaining('书源已变更').evaluate().isNotEmpty);
    expect(f.requests, isNot(contains('GET /folder/book.php')));
    expect((await tester.runAsync(f.db.books))!.single, metadata);
    await tester.runAsync(() => f.db.saveVariable(f.origin, 'changed', 'private'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await f.tap(tester, '阅读');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('查看目录').evaluate().isNotEmpty);
    final local = (await tester.runAsync(f.db.books))!.single;
    expect(local['group'], group['groupId']);
    expect(local['origin'], 'loc_book');
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'HEAD /folder/book.php', 'GET /folder/book.php']);
    expect(await tester.runAsync(() => Directory('${f.root.path}/books').list().length), 1);
  });

  testWidgets('首次只保留文件夹授权，重新确认文件才下载，复用已探测的文件名', (tester) async {
    final f = _Fixture()..links = '<a href="book.php">下载</a>';
    await tester.runAsync(f.setup);
    var asked = 0;
    await f.open(tester, folder: () async => ++asked == 1 ? null : f.shared.uri);
    await f.waitFor(tester, () => f.requests.contains('HEAD /folder/book.php'));
    await f.tap(tester, '放入书架');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => asked == 1 && find.text('山.txt').evaluate().isEmpty);
    expect(await tester.runAsync(f.db.books), isEmpty);
    expect(f.requests, isNot(contains('GET /folder/book.php')));
    await f.tap(tester, '放入书架');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('查看目录').evaluate().isNotEmpty);
    expect(asked, 2);
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'HEAD /folder/book.php', 'GET /folder/book.php']);
  });

  testWidgets('只启用发现的书源可由发现结果导入，不能从普通入口绕过停用检查', (tester) async {
    final f = _Fixture()..exploreOnly = true..links = '<a href="book.php">下载</a>';
    await tester.runAsync(f.setup);
    await tester.runAsync(() async {
      expect(f.source['enabled'], 0);
      await expectLater(savedWebFileDetails(f.db, f.book), throwsFormatException);
      final web = LibraryWeb(f.db, f.root);
      await expectLater(web.handle('/saveBook', {}, jsonEncode({
        ...f.book, 'fromExplore': true,
      }), null, () => true), throwsFormatException);
      expect(await f.db.books(), isEmpty);
      expect(f.requests, isEmpty);
      f.book = (await onlineResults(f.source, '/discover', explore: true)).single;
      expect(f.book['fromExplore'], isTrue);
    });
    await f.open(tester);
    await f.waitFor(tester, () => f.requests.contains('HEAD /folder/book.php'));
    await f.tap(tester, '放入书架');
    await f.tap(tester, '山.txt');
    await f.waitFor(tester, () => find.text('查看目录').evaluate().isNotEmpty);
    final book = (await tester.runAsync(f.db.books))!.single;
    expect(book['origin'], 'loc_book');
    expect(book, isNot(contains('fromExplore')));
    expect(f.requests, ['GET /discover', 'GET /start', 'GET /folder/detail', 'HEAD /folder/book.php', 'GET /folder/book.php']);
    expect(f.headers, everyElement(isNull));
  });

  testWidgets('未入架详情改书源地址后停止原镜像，隐藏旧登录和变量，原来源恢复后才能重试', (tester) async {
    final f = _Fixture()..links = '<a href="/wait">等待</a>';
    await tester.runAsync(f.setup);
    f.source['loginUrl'] = '${f.origin}/login';
    final original = (await tester.runAsync(() => f.db.source(false, f.origin)))!;
    await f.open(tester, editOrigin: (origin) async {
      expect(origin, f.origin);
      await f.db.saveSourceDraft(false, original, {...original, 'bookSourceUrl': '$origin/renamed'});
    });
    await f.waitFor(tester, () => f.requests.contains('HEAD /wait'));
    Future<void> checkMenu(Matcher count) async {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      for (final label in ['登录', '设置源变量', '设置书籍变量']) {
        expect(find.text(label), count);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await checkMenu(findsOneWidget);
    await f.tap(tester, '来源：书站');
    await f.waitFor(tester, () => f.disconnected && find.textContaining('书源不存在').evaluate().isNotEmpty);
    expect(find.text('山河'), findsOneWidget);
    expect(find.text('换源'), findsOneWidget);
    await checkMenu(findsNothing);
    await f.tap(tester, '阅读');
    await tester.pumpAndSettle();
    expect(find.text('导入在线书籍文件'), findsNothing);
    expect(find.textContaining('书源不存在'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(f.requests, ['GET /start', 'GET /folder/detail', 'HEAD /wait']);
    expect(await tester.runAsync(f.db.books), isEmpty);
    await tester.runAsync(() => f.db.saveSourceDraft(false, null, original));
    f.links = '<a href="/folder/book.php">下载</a>';
    await tester.tap(find.textContaining('重试'));
    await f.waitFor(tester, () => f.requests.contains('HEAD /folder/book.php'));
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('山.txt').evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('关闭文件列表中止 HEAD，下载途中来源变更时回滚原书与临时文件', (tester) async {
    final f = _Fixture()..links = '<a href="/wait">等待</a><a href="/changed.txt">变化</a>';
    await tester.runAsync(f.setup);
    await f.open(tester);
    await f.waitFor(tester, () => f.requests.contains('HEAD /wait'));
    await f.tap(tester, '阅读');
    await f.waitFor(tester, () => find.text('changed.txt').evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await f.waitFor(tester, () => f.disconnected);
    expect(f.requests, isNot(contains('GET /wait')));
    await f.tap(tester, '放入书架');
    await f.tap(tester, 'changed.txt');
    await f.waitFor(tester, () => find.textContaining('书源已变更').evaluate().isNotEmpty);
    expect(f.requests, contains('GET /changed.txt'));
    expect(await tester.runAsync(f.db.books), isEmpty);
    expect(await tester.runAsync(() => Directory('${f.root.path}/books').list().length), 0);
    expect(await tester.runAsync(() => f.shared.list().length), 0);
  });

  testWidgets('压缩包多选一、取消和单本自动导入，只留选中的正文和授权目录的副本', (tester) async {
    final f = _Fixture();
    await tester.runAsync(f.setup);
    final archive = _ArchiveLibrary(f.db);
    final link = Uri.dataFromBytes(utf8.encode('archive'), mimeType: 'application/zip');
    final results = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () async {
        results.add(await importWebFile(context, archive, f.source, {
          ...f.book, 'name': '书${archive.count}', 'author': '李', 'downloadUrls': ['$link'],
        }, bookFolder: () async => f.shared.uri));
      }, child: const Text('下载')),
    ))));
    await f.tap(tester, '下载');
    await f.tap(tester, '书2 作者：李.zip');
    await f.waitFor(tester, () => find.text('选项1.txt').evaluate().isNotEmpty);
    expect(tester.getSize(find.byType(ReaderChoiceList)), const Size(560, 160));
    expect(tester.getCenter(find.text('选项1.txt')).dy - tester.getCenter(find.text('选项0.txt')).dy, 48);
    await tester.binding.handlePopRoute();
    await f.waitFor(tester, () => results.isNotEmpty);
    expect(results, [null]);
    expect(await tester.runAsync(f.db.books), isEmpty);
    expect(await tester.runAsync(() => Directory('${f.root.path}/books').list().length), 0);
    for (final count in [2, 1]) {
      archive.count = count;
      final stem = '书$count 作者：李';
      await f.tap(tester, '下载');
      await f.tap(tester, '$stem.zip');
      if (count == 2) await f.tap(tester, '选项1.txt');
      await f.waitFor(tester, () => results.length == 4 - count);
      await tester.runAsync(() async {
        final path = results.last!;
        final row = (await f.db.book(path))!;
        expect(row['originName'], '$stem.txt');
        expect(row['type'], 264 | 512);
        expect(jsonDecode(row['readConfig'])['archiveName'], '$stem.zip');
        expect(await File(path).readAsString(), '第${count - 1}本\n$_text');
        expect(await File('${f.shared.path}/$stem.txt').readAsString(), await File(path).readAsString());
        expect(await File('${f.shared.path}/$stem.zip').readAsString(), 'archive');
        expect(await Directory('${f.root.path}/books').list().length, 3 - count);
      });
    }
  });
}
