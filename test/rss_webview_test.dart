import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:funread_app/api.dart';
import 'package:funread_app/library_sources.dart';
import 'package:funread_app/rss_video.dart';
import 'package:funread_app/source_login.dart';
import 'package:funread_app/source_session.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _Articles extends Fake implements Library {
  final visited = <String>[];

  @override
  Future<void> readArticle(String link, String title) async => visited.add(link);

  @override
  Future<Map?> favorite(String origin, String link) async => null;
}

class _Browser extends WebViewPlatform {
  _Browser({this.login = false});
  final bool login;
  late _Controller controller;
  final cookieReads = <Uri>[];

  @override
  _Cookies createPlatformCookieManager(PlatformWebViewCookieManagerCreationParams params) =>
      _Cookies(params, cookieReads);

  @override
  _Controller createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      controller = _Controller(params, login);

  @override
  _Delegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) => _Delegate(params);

  @override
  _Frame createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Frame(params);
}

class _Cookies extends PlatformWebViewCookieManager {
  _Cookies(super.params, this.reads) : super.implementation();
  final List<Uri> reads;
  @override
  Future<List<WebViewCookie>> getCookies(Uri url) async {
    reads.add(url);
    return [WebViewCookie(name: 'sid', value: 'mock', domain: url.host)];
  }
}

class _Frame extends PlatformWebViewWidget {
  _Frame(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const Text('网页视图');
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  late NavigationRequestCallback navigate;
  late PageEventCallback started, finished;
  late ProgressCallback progress;
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback callback) async => navigate = callback;
  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async => started = callback;
  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async => finished = callback;
  @override
  Future<void> setOnProgress(ProgressCallback callback) async => progress = callback;
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params, this.login) : super.implementation();
  final bool login;
  late _Delegate delegate;
  JavaScriptMode? mode;
  String? userAgent, player;
  final links = <String>[];
  int reloads = 0;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode value) async => mode = value;

  @override
  Future<void> setUserAgent(String? value) async => userAgent = value;

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async =>
      delegate = handler as _Delegate;

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    expect(params.headers, isEmpty);
    if (login) expect(mode, JavaScriptMode.unrestricted);
    links.add(params.uri.toString());
    if (login) {
      delegate.progress(100);
    } else {
      _render();
    }
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    expect(mode, JavaScriptMode.disabled);
    player = html;
    links.add(baseUrl ?? 'about:blank');
    _render();
  }

  void _render() {
    delegate.started(links.last);
    delegate.progress(100);
    delegate.finished(links.last);
  }

  @override
  Future<bool> canGoBack() async => links.length > 1;
  @override
  Future<void> goBack() async {
    links.removeLast();
    _render();
  }

  @override
  Future<void> reload() async {
    reloads++;
    _render();
  }

  @override
  Future<String?> currentUrl() async => links.last;

  @override
  Future<String?> getTitle() async {
    if (player != null) return 'about:blank';
    return links.last.endsWith('/next') ? '网页的标题' : links.last;
  }
}

void main() {
  testWidgets('订阅网页登录沿用来源路径、名称和 UA，只确认当前 HTTPS 站点且不传入原始请求头', (tester) async {
    final browser = _Browser(login: true);
    WebViewPlatform.instance = browser;
    FlutterSecureStorage.setMockInitialValues({});
    const source = {
      'sourceName': '合成订阅', 'sourceUrl': 'https://feed.invalid/books/index',
      'loginUrl': 'account/login', 'enabledCookieJar': 1, 'lastUpdateTime': 2,
      'header': '{"User-Agent":"Fixture/3","Cookie":"forged=1","Authorization":"forged"}',
    };
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(
      onPressed: () => showSourceLogin(context, source), child: const Text('打开'),
    )))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网页登录'));
    await tester.pumpAndSettle();
    final web = browser.controller;
    expect(find.text('登录 合成订阅'), findsOneWidget);
    expect(web.userAgent, 'Fixture/3');
    expect(web.links, ['https://feed.invalid/books/account/login']);
    Future<NavigationDecision> navigate(String url) async =>
        web.delegate.navigate(NavigationRequest(url: url, isMainFrame: true));
    for (final bad in ['https:/broken', 'http://feed.invalid/', 'https://sub.feed.invalid',
                       'https://feed.invalid:4433', 'https://user@feed.invalid']) {
      expect(await navigate(bad), NavigationDecision.prevent);
    }
    expect(await navigate('https://feed.invalid/ok'), NavigationDecision.navigate);
    web.delegate.progress(20);
    await tester.pump();
    await tester.tap(find.byTooltip('确认登录'));
    await tester.pumpAndSettle();
    web.delegate.progress(100);
    web.links.add('https://other.invalid/');
    await tester.tap(find.byTooltip('确认登录'));
    await tester.pumpAndSettle();
    expect(browser.cookieReads, isEmpty);
    web.links.removeLast();
    await tester.tap(find.byTooltip('确认登录'));
    await tester.pumpAndSettle();
    expect(browser.cookieReads, [Uri.parse('https://feed.invalid/')]);
    final active = {...source, #session: true};
    expect(await sourceCookie(active, loginOrigin(source)), 'sid=mock');
    expect(await sourceCookie(active, Uri.parse('https://other.invalid/')), isNull);
    expect(find.text('打开'), findsOneWidget);
  });

  for (final enabled in [true, 1, false, 0, null]) {
    testWidgets('订阅详情按 enableJs=$enabled 加载播放器网页，不传入登录头', (tester) async {
      final browser = _Browser();
      WebViewPlatform.instance = browser;
      const feed = 'https://feed.invalid/rss';
      const link = 'https://player.invalid/watch';
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
        onPressed: () => openWeb(context, _Articles(), '详情', link,
          article: const {'origin': feed, 'link': link}, source: {
            'sourceUrl': feed, 'enableJs': enabled,
            'header': '{"User-Agent":"Player/1","Cookie":"secret","Authorization":"private"}',
          }),
        child: const Text('打开'),
      ))));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(browser.controller.mode, [true, 1].contains(enabled)
          ? JavaScriptMode.unrestricted : JavaScriptMode.disabled);
      expect(browser.controller.links, [link]);
      expect(browser.controller.userAgent, 'Player/1');
      expect(browser.cookieReads, isEmpty);
    });
  }

  testWidgets('离线详情点按播放多路视频和嵌入页，返回保留文章，不运行正文脚本', (tester) async {
    final browser = _Browser();
    WebViewPlatform.instance = browser;
    const feed = 'https://feed.invalid/rss';
    const link = 'https://media.invalid/article/1';
    const body = '<p>播放示例</p><script>leak()</script><video onclick="leak()">'
        '<source src="file:///private"><source src="../a.mp4?a=1&amp;b=2">'
        '<source src="//cdn.invalid/b.webm"></video>'
        '<video src="javascript:leak()"></video><iframe src="content://private"></iframe>'
        '<iframe data-src="/watch"></iframe>';
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => openWeb(context, _Articles(), '详情', link,
        article: const {'origin': feed, 'link': link, 'content': body},
        source: const {'sourceUrl': feed, 'enableJs': true}),
      child: const Text('打开'),
    ))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tap('打开');
    expect(find.text('播放视频'), findsOneWidget);
    expect(find.text('打开嵌入页面'), findsOneWidget);
    await tester.tap(find.text('播放视频'));
    await tester.pump();
    final video = tester.widget<RssVideoDetail>(find.byType(RssVideoDetail));
    expect(video.urls.map((u) => u.toString()), ['https://media.invalid/a.mp4?a=1&b=2', 'https://cdn.invalid/b.webm']);
    expect(find.byType(HtmlWidget), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HtmlWidget), findsOneWidget);
    await tap('打开嵌入页面');
    expect(browser.controller.links, ['https://media.invalid/watch']);
    expect(browser.controller.mode, JavaScriptMode.unrestricted);
  });

  testWidgets('订阅直链使用无脚本播放器，刷新保持视频而非打开原站', (tester) async {
    final browser = _Browser();
    WebViewPlatform.instance = browser;
    const feed = 'https://feed.invalid/rss';
    const link = 'https://media.invalid/show.MP4?part=1';
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => openWeb(context, _Articles(), '视频', link,
        article: const {'origin': feed, 'link': link},
        source: const {'sourceUrl': feed, 'enableJs': 1}),
      child: const Text('打开'),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final player = find.byType(RssVideoDetail);
    expect(tester.widget<RssVideoDetail>(player).urls.single.toString(), link);
    final before = tester.state(player);
    await tester.tap(find.byTooltip('刷新'));
    await tester.pump();
    await tester.pump();
    expect(tester.state(player), isNot(same(before)));
    expect(tester.widget<RssVideoDetail>(player).urls.single.toString(), link);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('无匹配来源的原文网页禁用脚本，只处理主框架已识别的导入，回退先回网页历史再回离线正文', (tester) async {
    final browser = _Browser();
    WebViewPlatform.instance = browser;
    final db = _Articles();
    final imports = <String>[];
    const link = 'https://feed.invalid/news';
    const article = {'origin': 'https://feed.invalid/', 'link': link, 'title': '新闻', 'description': '<p>离线正文</p>'};
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openWeb(
                context,
                db,
                '新闻',
                link,
                article: article,
                source: const {
                  'enableJs': 1,
                  'loginUrl': 'https://feed.invalid/login',
                  'header': '{"user-agent":"TestReader/1","Cookie":"secret"}',
                },
                onImport: (url) async => imports.add(url),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await tap(find.text('打开'));
    expect(find.byType(HtmlWidget), findsOneWidget);
    await tap(find.byTooltip('阅读原文'));
    expect(find.text('网页视图'), findsOneWidget);
    final web = browser.controller;
    expect(web.links, [link]);
    expect(web.mode, JavaScriptMode.disabled);
    expect(web.userAgent, 'TestReader/1');
    Future<NavigationDecision> request(String value, {bool main = true}) async =>
        web.delegate.navigate(NavigationRequest(url: value, isMainFrame: main));
    const source = 'funread://source/rssSource?src=https%3A%2F%2Ffeed.invalid%2Flist';
    for (final invalid in [
      'file:///private',
      'https://user@feed.invalid',
      'javascript:alert(1)',
      'funread://import/theme',
      'legado://source/rssSource?src=file:///private',
      'yuedu://booksource/importonline?src=content:///private',
      'legado://import/addToBookshelf?src=https://feed.invalid/book',
      'funread://source/rssSource?src=https://feed.invalid/x&src=file:///private',
      'funread://user@source/rssSource?src=https://feed.invalid/x',
      'intent://example',
      'content://local',
    ]) {
      expect(await request(invalid), NavigationDecision.prevent);
    }
    expect(await request(source, main: false), NavigationDecision.prevent);
    expect(imports, isEmpty);
    expect(await request(source), NavigationDecision.prevent);
    expect(imports, [source]);
    const batch = 'booksource/importonline?src=https%3A%2F%2Ffeed.invalid%2Fpart%3Fid%3D3%26p%3D4';
    expect(await request('legado://$batch'), NavigationDecision.prevent);
    expect(await request('yuedu://$batch'), NavigationDecision.prevent);
    expect(imports, [source, 'funread://$batch', 'funread://$batch']);
    const next = 'https://feed.invalid/next';
    expect(await request(next), NavigationDecision.navigate);
    await web.loadRequest(LoadRequestParams(uri: Uri.parse(next)));
    await tester.pumpAndSettle();
    expect(find.text('网页的标题'), findsOneWidget);
    expect(find.byTooltip('分享'), findsOneWidget);
    await tap(find.byTooltip('更多选项'));
    for (final label in ['复制链接', '浏览器打开', '登录']) {
      expect(find.text(label), findsOneWidget);
    }
    await back();
    await tap(find.byTooltip('刷新'));
    expect(web.reloads, 1);
    await back();
    expect(web.links, [link]);
    expect(find.text('新闻'), findsOneWidget);
    expect(find.text('网页视图'), findsOneWidget);
    await back();
    expect(find.byType(HtmlWidget), findsOneWidget);
    expect(find.text('网页视图'), findsNothing);
    expect(await request(source), NavigationDecision.prevent);
    expect(imports, [source, 'funread://$batch', 'funread://$batch']);
    expect(db.visited, [link]);
    await back();
    expect(find.text('打开'), findsOneWidget);
  });
}
