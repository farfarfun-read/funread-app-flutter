import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_sources.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _Articles extends Fake implements Library {
  final visited = <String>[];

  @override
  Future<void> readArticle(String link, String title) async => visited.add(link);

  @override
  Future<Map?> favorite(String origin, String link) async => null;
}

class _Browser extends WebViewPlatform {
  late _Controller controller;

  @override
  _Controller createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      controller = _Controller(params);

  @override
  _Delegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) => _Delegate(params);

  @override
  _Frame createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Frame(params);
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
  _Controller(super.params) : super.implementation();
  late _Delegate delegate;
  JavaScriptMode? mode;
  String? userAgent;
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
    expect(mode, JavaScriptMode.disabled);
    links.add(params.uri.toString());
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
  Future<String?> getTitle() async => links.last.endsWith('/next') ? '网页的标题' : links.last;
}

void main() {
  testWidgets('原文网页禁用脚本，只处理主框架已识别的导入，回退先回网页历史再回离线正文', (tester) async {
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
