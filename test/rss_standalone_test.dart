import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:funread_app_flutter/reader_form.dart';
import 'package:funread_app_flutter/rss_document.dart';
import 'package:funread_app_flutter/rule_subscriptions.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:html/dom.dart' as dom;

const _colors = {
  'primary': 0xff2066aa,
  'accent': 0xff106abb,
  'background': 0xfff6f7fb,
  'secondary': 0xff777777,
  'text': 0xff222222,
  'button': 0xff777777,
  'press': 0xff888888,
};

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('订阅源样式应用正文 CSS，忽略外部样式、远程背景图和不支持的选择器', () {
    final factory = RssDocumentFactory(
      const {},
      style: '''
      @import url("https://feed.invalid/style.css");
      body { color: #112233; margin: 8px 12px; }
      body .caption { color: blue; font-weight: bold; }
      p, h2 { color: green; background: url("https://feed.invalid/bg"); }
      p:hover { font-size: 72px; }
      #text { color: red; }
      .caption { color: orange !important; }
    ''',
    );
    final page = dom.DocumentFragment.html('<main><p class="caption" id="text">正文</p><h2>标题</h2></main>');
    expect(factory.customStylesBuilder(page.children.single), {'color': '#112233', 'margin': '8px 12px'});
    expect(factory.customStylesBuilder(page.querySelector('p')!), {'color': 'orange', 'font-weight': 'bold'});
    expect(factory.customStylesBuilder(page.querySelector('h2')!), {'color': 'green'});
    expect(factory.imageProviderFromNetwork('https://feed.invalid/bg'), isNull);
    final fresh = dom.DocumentFragment.html('<main><p>下一篇</p></main>');
    factory.customStylesBuilder(fresh.children.single);
    expect(factory.customStylesBuilder(fresh.querySelector('p')!), {'color': 'green'});
  });

  test('订阅配图使用安全的 SVG 渲染器，拒绝非图片的内联资源', () async {
    const image =
        '<svg xmlns="http://www.w3.org/2000/svg" width="2" height="2"><rect width="2" height="2"/></svg>';
    final data = await rssImage('data:image/svg+xml;base64,${base64Encode(utf8.encode(image))}', const {});
    expect(data.take(4), [137, 80, 78, 71]);
    await expectLater(rssImage('data:text/plain,private', const {}), throwsFormatException);
  });

  test('单页地址支持脚本、相对路径、空分类和 IPv6，拒绝脚本协议及带身份的网址', () async {
    const source = {'sourceUrl': 'https://feed.invalid/a/index', 'singleUrl': true};
    String link(String path) => rssCategories({...source, 'sortUrl': path}).values.single;
    expect(link(''), source['sourceUrl']);
    expect(link('专栏::../article'), 'https://feed.invalid/article');
    expect(link('more'), 'https://feed.invalid/a/more');
    expect(link('https://[::1]/read'), 'https://[::1]/read');
    expect(link(' [{"title":"专栏","url":"/test"}]'), 'https://feed.invalid/test');
    expect(link('<js>"专栏::/article"</js>'), 'https://feed.invalid/article');
    final tabs = await evaluateSource({
      ...source,
      'singleUrl': 0,
      #variable: '频道',
      'sortUrl': '@js:source.getVariable() + "::/one&&更多::/two?p={{page}}"',
    }, rssCategories);
    expect(tabs, {'频道': '/one', '更多': '/two?p={{page}}'});
    for (final path in [
      'javascript:alert(1)',
      'file:///local',
      'https://user@feed.invalid/login',
      '分类::intent://i',
    ]) {
      expect(() => link(path), throwsFormatException);
    }
  });

  test('规则订阅复验稳定编号和类型，拒绝已替换、已删除及未知类型的请求', () async {
    const row = {'id': 10, 'name': '新闻', 'url': 'https://feed.invalid/sub', 'type': 1};
    var current = <Map>[row];
    final calls = <String>[];
    Future<List<Map>> load() async => current;
    Future<String> fetch(String url) async {
      calls.add(url);
      return '[]';
    }

    for (final (type, kind) in ['bookSource', 'rssSource', 'replaceRule'].indexed) {
      current = [
        {...row, 'type': type},
      ];
      final result = await readRuleSubscription(current.single, load, fetch);
      expect(result, (data: '[]', expected: kind));
    }
    current = [row];
    await expectLater(readRuleSubscription({...row, 'type': 3}, load, fetch), throwsFormatException);
    await expectLater(
      readRuleSubscription({...row, 'url': 'https://other.invalid'}, load, fetch),
      throwsFormatException,
    );
    expect(calls, hasLength(3));
    await expectLater(
      readRuleSubscription(row, load, (url) async {
        current = [];
        return fetch(url);
      }),
      throwsFormatException,
    );
    expect(calls, hasLength(4));
  });

  testWidgets('同一批规则下载未结束时，多次点击只发起一次导入', (tester) async {
    var calls = 0;
    final pending = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: RuleSubscriptionsScreen(
          colors: _colors,
          changes: const Stream.empty(),
          load: () async => [
            {'id': 10, 'name': '新闻', 'url': 'https://feed.invalid/sub', 'type': 1},
          ],
          open: (row) {
            calls++;
            return pending.future;
          },
          delete: (_) async {},
          save: (_, _, _, _) async {},
          move: (_, _, _) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('新闻'));
    await tester.tap(find.text('新闻'));
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('新闻'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('独立版订阅从频道进入文章，切换布局、编辑收藏和清空后按阅读记录重开', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final overrides = HttpOverrides.current;
    HttpOverrides.global = _Loopback();
    addTearDown(() => HttpOverrides.global = overrides);
    final requests = <String>[];
    final singleRequests = <String>[];
    var content = '春天正文';
    var single = '单页正文';
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add(request.uri.path);
        if (request.uri.path == '/single') {
          singleRequests.add('${request.method} ${await utf8.decoder.bind(request).join()}');
        }
        final response = request.response;
        if (request.uri.path == '/image.png') {
          response.headers.contentType = ContentType('image', 'png');
          response.add(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
            ),
          );
          await response.close();
          return;
        }
        response.headers.contentType = ContentType.html;
        final page = switch (request.uri.path) {
          '/news' => '<li><a href="/spring">春天标题</a></li><b href="/more"></b>',
          '/more' => '<li><a href="/summer">夏天标题</a></li>',
          '/other' => [
            '<li><a href="/winter">冬天标题</a></li>',
            for (var i = 0; i < 10; i++) '<li><a href="/other/$i">其他文章$i</a></li>',
            '<b href="/more-other"></b>',
          ].join(),
          '/more-other' => '<li><a href="/other/last">自动加载完成</a></li>',
          '/spring' => '<main><p>$content</p></main>',
          '/single' => '<main><p>$single</p></main>',
          '/filtered' =>
            '<title>受限网页</title><p>网页正文</p>'
                '<img src="/blocked" alt="拦截"><img src="/image.png" alt="新闻配图" width="72" height="72">'
                '<img src="file:///private" alt="本地"><img src="https://user@feed.invalid/x" alt="凭据">',
          _ => '',
        };
        if (page.isEmpty ||
            request.headers.value('Authorization') != null ||
            request.headers.value('Cookie') != null) {
          response.statusCode = 400;
        }
        response.write(page);
        await response.close();
      });
      return server;
    }))!;
    addTearDown(() => server.close(force: true));
    final root = (await tester.runAsync(() => Directory.systemTemp.createTemp('fr-rss-page-')))!;
    addTearDown(() => root.delete(recursive: true));
    final db = (await tester.runAsync(() => Library.open(root.path, 'zh_CN')))!;
    addTearDown(db.close);
    final base = 'http://127.0.0.1:${server.port}';
    final origin = '$base/start';
    await tester.runAsync(() async {
      await db.importSources(true, false, [
        {
          'sourceName': '测试频道',
          'sourceUrl': origin,
          'sourceGroup': '书源分组',
          'sortUrl': '@js:(source.getVariable() || "新闻") + "::/news&&其他::/other"',
          'ruleArticles': 'li',
          'ruleTitle': 'a@text',
          'ruleLink': 'a@href',
          'ruleNextPage': 'b@href',
          'ruleContent': 'main@html',
        },
        {
          'sourceName': '测试单页',
          'sourceUrl': '$base/entry',
          'sortUrl': '网址::/single,{"method":"POST","body":"page=private"}',
          'singleUrl': true,
        },
        {
          'sourceName': '过滤单页',
          'sourceUrl': '$base/filtered',
          'singleUrl': true,
          'contentBlacklist': '$base/blocked',
        },
      ]);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: LibrarySources(
          colors: _colors,
          library: db,
          importJson: (_, {expected}) async {},
          read: (_) async {},
          rssHome: (rules: () {}, importLink: (url) async {}),
        ),
      ),
    );
    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 240; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 40));
        if (target.evaluate().isNotEmpty && find.byType(LinearProgressIndicator).evaluate().isEmpty) {
          await tester.pump(const Duration(milliseconds: 350));
          return;
        }
      }
      fail(
        '未出现 $target，已请求 $requests，当前显示 ${tester.widgetList<Text>(find.byType(Text)).map((e) => e.data).toList()}',
      );
    }

    Future<void> tap(Finder target) async {
      final button = target.hitTestable();
      await waitFor(button);
      await tester.tap(button.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> more(String label) async {
      await tap(find.byType(PopupMenuButton<String>));
      await tap(find.text(label));
    }

    Finder body(String expected) => find.byWidgetPredicate((w) => w is HtmlWidget && w.html.contains(expected));
    await tap(find.text('测试频道'));
    await waitFor(find.text('春天标题'));
    await more('设置源变量');
    await waitFor(find.byType(ReaderForm));
    await tester.enterText(find.byType(TextFormField), '头条');
    await tap(find.byTooltip('保存'));
    await waitFor(find.text('头条'));
    await more('刷新分类');
    await waitFor(find.text('春天标题'));
    await tap(find.text('下一页'));
    await waitFor(find.text('夏天标题'));
    await more('切换布局');
    await tap(find.text('其他'));
    await waitFor(find.text('冬天标题'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -1150));
    await waitFor(find.text('自动加载完成'));
    expect(requests.where((path) => path == '/more-other'), hasLength(1));
    await more('切换布局');
    await waitFor(find.byType(GridView));
    await tap(find.text('头条'));
    await tap(find.text('春天标题'));
    await waitFor(body('春天正文'));
    await tap(find.byTooltip('收藏'));
    await waitFor(find.byType(ReaderForm));
    expect(tester.widget<TextFormField>(find.byType(TextFormField).last).controller!.text, '默认分组');
    await tester.enterText(find.byType(TextFormField).first, '自定义标题');
    await tester.enterText(find.byType(TextFormField).last, '私藏');
    await tap(find.text('确定'));
    await waitFor(find.text('自定义标题'));
    expect(find.byTooltip('编辑收藏'), findsOneWidget);
    content = '刷新后的正文';
    await tap(find.byTooltip('刷新'));
    await waitFor(body(content));
    await back();
    await more('清空文章缓存');
    await tap(find.text('清空'));
    await waitFor(find.text('暂无文章'));
    await more('浏览记录');
    await tap(find.text('春天标题'));
    await waitFor(body(content));
    expect(find.text('自定义标题'), findsOneWidget);
    await back();
    await tap(find.text('清空'));
    await waitFor(find.textContaining('1 浏览记录'));
    await tap(find.text('是'));
    await waitFor(find.text('暂无记录'));
    await back();
    await back();
    await tap(find.byTooltip('收藏夹'));
    await tap(find.text('自定义标题'));
    await waitFor(body(content));
    expect(requests.where((path) => path == '/spring'), hasLength(2));
    await back();
    await back();
    await tap(find.text('测试单页'));
    await waitFor(body('单页正文'));
    expect(requests, isNot(contains('/entry')));
    await tap(find.byTooltip('收藏'));
    await waitFor(find.byType(ReaderForm));
    await tester.enterText(find.byType(TextFormField).last, '私藏');
    await tap(find.text('确定'));
    // The star changes before the edit dialog opens. Wait for its save to finish before Back.
    await waitFor(find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == '编辑收藏' && w.onPressed != null).hitTestable());
    expect(find.byType(ReaderForm), findsNothing);
    await back();
    await tap(find.byTooltip('收藏夹'));
    await tap(find.text('测试单页'));
    await waitFor(body('单页正文'));
    expect(singleRequests, ['POST page=private']);
    single = '单页刷新正文';
    await tap(find.byTooltip('刷新'));
    await waitFor(body(single));
    expect(singleRequests, ['POST page=private', 'POST page=private']);
    await tap(find.byTooltip('编辑收藏'));
    await tap(find.text('删除'));
    await waitFor(find.byTooltip('收藏'));
    await tester.runAsync(() async {
      expect((await db.source(true, origin))['articleStyle'], 2);
      expect((await db.favorite(origin, '$base/spring'))!['group'], '私藏');
      expect(await db.articles(origin, '新闻'), isEmpty);
      expect(await db.articles(origin, '头条'), isEmpty);
      expect(await db.sourceVariable(origin), '头条');
      expect(await db.articles(origin, '其他'), isEmpty);
      expect(await db.favorite('$base/entry', '$base/single'), isNull);
      expect((await db.rssHistory()).first['record'], '$base/single');
    });
    await back();
    await back();
    await tap(find.text('过滤单页'));
    await waitFor(body('网页正文'));
    expect(find.text('受限网页'), findsOneWidget);
    final image = find.byWidgetPredicate((w) => w is Image && w.semanticLabel == '新闻配图');
    await waitFor(image);
    await tester.longPress(image);
    await waitFor(find.text('选择文件夹'));
    await tap(find.text('保存'));
    await waitFor(find.text('系统文件夹选择器'));
    await tap(find.text('手动输入'));
    final images = (await tester.runAsync(() => Directory.systemTemp.createTemp('fr-rss-images-')))!;
    addTearDown(() => images.delete(recursive: true));
    await tester.enterText(find.byType(TextField), images.path);
    await tap(find.text('确定'));
    await waitFor(find.text('保存成功'));
    await tester.runAsync(() async {
      final saved = (await images.list().single) as File;
      expect(saved.path, endsWith('.png'));
      expect((await saved.readAsBytes()).take(4), [137, 80, 78, 71]);
    });
    expect(requests.where((r) => r == '/image.png'), hasLength(1));
    expect(requests, isNot(contains('/blocked')));
    await back();
    Future<void> feedMenu(String name, String action) async {
      await waitFor(find.text(name));
      await tester.longPress(find.text(name));
      await waitFor(find.text('置顶'));
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(4));
      for (final label in ['编辑', '置顶', '禁用源', '删除']) {
        expect(find.text(label), findsOneWidget);
      }
      await tap(find.text(action));
    }

    for (final choice in ['否', '是']) {
      await feedMenu('过滤单页', '删除');
      await waitFor(find.textContaining('是否确认删除？\n过滤单页'));
      await tap(find.text(choice));
    }
    await feedMenu('测试单页', '禁用源');
    await waitFor(find.text('测试频道'));
    await tester.runAsync(() async {
      await expectLater(db.source(true, '$base/filtered'), throwsFormatException);
      expect((await db.source(true, '$base/entry'))['enabled'], 0);
      expect((await db.source(true, origin))['enabled'], 1);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
