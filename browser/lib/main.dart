import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'chapter.dart';
import 'empty.dart';
import 'navigation.dart';
import 'notice.dart';
import 'service.dart';
import 'sources.dart';
import 'system_text.dart';
import 'upload.dart';
import 'web_icon.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized().ensureSemantics();
  bindBrowserLinks();
  runApp(MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['Emoji'], useMaterial3: false),
    routeInformationParser: _HashParser(),
    routerDelegate: _BrowserRouter(),
  ));
}

class _HashParser extends RouteInformationParser<String> {
  @override
  Future<String> parseRouteInformation(RouteInformation info) => SynchronousFuture(info.uri.path);

  @override
  RouteInformation restoreRouteInformation(String route) => RouteInformation(uri: Uri.parse(route));
}

// A named route must have a real browser history entry. Dialogs stay on the
// current URL and the reader retains its normal exit and save handling.
class _BrowserRouter extends RouterDelegate<String> with ChangeNotifier, PopNavigatorRouterDelegateMixin<String> {
  late final pages = <String, WidgetBuilder>{
    '/': (_) => Shelf(routes: history),
    '/chapter': (_) => Chapter(onLeaving: (exit) => pendingExit = exit),
    '/bookSource': (_) => const Sources(book: true),
    '/rssSource': (_) => const Sources(book: false),
    '/navigation': (_) => const ServiceNavigation(),
    '/uploadBook': (_) => const UploadBooks(),
  };
  Future<void>? pendingExit;
  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  @override
  String currentConfiguration = '/';
  late final history = _History((name) {
    if (name == currentConfiguration) return;
    currentConfiguration = name;
    notifyListeners();
  });

  @override
  Future<void> setNewRoutePath(String path) async {
    final target = pages.containsKey(path) ? path : '/';
    final nav = navigatorKey.currentState;
    if (nav == null) {
      currentConfiguration = target;
      return;
    }
    if (target == currentConfiguration) return;
    final top = history.routes.last;
    if (top.settings.name == null) {
      await nav.maybePop();
      return;
    }
    if (currentConfiguration == '/chapter') {
      // A preview asks whether to keep the book. Finish its confirmation and
      // save/delete request before reporting a route to browser history.
      pendingExit = null;
      await nav.maybePop();
      if (pendingExit case final exit?) await exit;
      pendingExit = null;
      if (!nav.mounted || currentConfiguration == '/chapter' || currentConfiguration == target) return;
    }
    const editors = {'/bookSource', '/rssSource'};
    if (editors.contains(currentConfiguration) && editors.contains(target)) {
      nav.pushReplacementNamed(target, arguments: top.settings.arguments);
    } else if (history.routes.any((route) => route.settings.name == target)) {
      nav.popUntil((route) => route.settings.name == target);
    } else {
      nav.pushNamed(target);
    }
  }

  Route<void> createPage(RouteSettings settings) => MaterialPageRoute<void>(
    settings: settings, builder: pages[settings.name]!);

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey, observers: [history], initialRoute: currentConfiguration,
    // Direct links to local tools must not load a separately configured remote shelf.
    onGenerateInitialRoutes: (_, name) => [createPage(RouteSettings(name: name))],
    onGenerateRoute: createPage,
  );
}

class _History extends RouteObserver<PageRoute<dynamic>> {
  _History(this.report);
  final ValueChanged<String> report;
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.remove(route);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => routes.remove(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = routes.indexOf(oldRoute!);
    routes[index] = newRoute!;
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final name = topRoute.settings.name;
    if (name != null) report(name);
  }
}

String dateLabel(int time) {
  final age = (DateTime.now().millisecondsSinceEpoch - time) ~/ 1000;
  if (age <= 30) return '刚刚';
  if (age < 60) return '${age}秒前';
  if (age < 3600) return '${age ~/ 60}分钟前';
  if (age < 86400) return '${age ~/ 3600}小时前';
  if (age < 2592000) return '${age ~/ 86400}天前';
  return DateTime.fromMillisecondsSinceEpoch(time).toIso8601String().split('T').first;
}

class Shelf extends StatefulWidget {
  const Shelf({super.key, required this.routes});
  final RouteObserver<PageRoute<dynamic>> routes;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> with NoticeOverlay, RouteAware {
  final search = TextEditingController();
  List<Json> books = [];
  Json? recent = readRecent();
  List<Json>? results;
  web.WebSocket? socket;
  String? error;
  Json? hovered;
  bool loading = true, opening = false;

  @override
  void initState() {
    super.initState();
    load(settings: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.routes.subscribe(this, ModalRoute.of(context)! as PageRoute<dynamic>);
  }

  // Forward can reopen a chapter without going through open(). Reload on
  // every return from a page, including a source editor, but not a dialog.
  @override
  void didPopNext() {
    web.document.title = '书架';
    search.clear();
    results = null;
    socket?.close();
    socket = null;
    load();
  }

  @override
  void dispose() {
    widget.routes.unsubscribe(this);
    socket?.close();
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool settings = false}) async {
    try {
      if (settings) await service.loadSettings();
      final list = (await service.request('getBookshelf') as List).cast<Json>();
      // A stable sort keeps the server order when the timestamps match.
      final ordered = list.indexed.toList()..sort((a, b) {
        final left = a.$2['durChapterTime'] as int? ?? 0;
        final right = b.$2['durChapterTime'] as int? ?? 0;
        return left == right ? a.$1.compareTo(b.$1) : right.compareTo(left);
      });
      if (mounted) {
        if (books.isNotEmpty && books.length != ordered.length) {
          notify(ordered.isEmpty ? '当前书架上的书籍已经被删除' : '书架数据已更新', info: true);
        }
        setState(() {
          books = [for (final entry in ordered) entry.$2];
          recent = readRecent();
          error = null;
          loading = false;
        });
      }
    } catch (e) {
      fail(e);
    }
  }

  void fail(Object e) {
    if (mounted) setState(() {
      error = e.toString();
      loading = false;
    });
  }

  void online(String key) {
    if (key.isEmpty) return;
    socket?.close();
    setState(() {
      results = [];
      loading = true;
      error = null;
    });
    final ws = socket = web.WebSocket(service.socket('searchBook').toString());
    ws.onopen = ((web.Event _) {
      if (mounted && socket == ws) ws.send(jsonEncode({'key': key}).toJS);
    }).toJS;
    ws.onmessage = ((web.MessageEvent event) {
      if (!mounted || ws != socket) return;
      try {
        final batch = (jsonDecode((event.data as JSString).toDart) as List).cast<Json>();
        // Validate the whole frame before mutating the visible list or building any cards.
        if (batch.any((b) => b['bookUrl'] is! String || b['name'] is! String ||
            const ['author', 'coverUrl', 'intro', 'kind', 'latestChapterTitle']
                .any((field) => b[field] != null && b[field] is! String))) {
          throw const FormatException();
        }
        // SearchModel can send cumulative snapshots. Older servers also send single-source batches.
        final shelf = books.map((b) => b['bookUrl']).toSet();
        final merged = {for (final item in results!) item['bookUrl']: item};
        for (final item in batch) {
          if (!shelf.contains(item['bookUrl'])) merged[item['bookUrl']] = item;
        }
        setState(() {
          results = merged.values.toList();
          loading = false;
        });
      } catch (_) {
        socket = null;
        ws.close();
        fail('后端数据错误');
      }
    }).toJS;
    ws.onerror = ((web.Event _) {
      if (socket == ws) fail('连接异常');
    }).toJS;
    ws.onclose = ((web.Event _) {
      if (!mounted || socket != ws) return;
      setState(() => loading = false);
      if (results?.isEmpty == true && error == null) notify('搜索结果为空', info: true);
    }).toJS;
  }

  Future<void> open(Json book, {bool history = false}) async {
    if (opening) return;
    if (history) {
      final saved = books.where((b) => b['bookUrl'] == book['bookUrl']).firstOrNull;
      if (saved == null) {
        search.text = book['name'];
        online(search.text);
        return;
      }
      // A reused URL must not inherit an old preview's delete prompt or progress.
      if (saved['name'] != book['name'] || saved['author'] != book['author']) book = saved;
    }
    opening = true;
    try {
      if (!history && book.containsKey('respondTime')) await service.request('saveBook', book);
      if (!mounted) return;
      selectBook(book);
      await Navigator.pushNamed(context, '/chapter');
    } catch (e) {
      if (mounted) notify(e.toString());
    } finally {
      opening = false;
    }
  }

  bool get night => service.config['theme'] == 6;
  Color get surface => Color(night ? 0xff1a1f2b : 0xffffffff);
  Color get border => Color(night ? 0xff2a3142 : 0xffe5e7eb);
  Color get primary => Color(night ? 0xffe5e7eb : 0xff1f2329);
  Color get secondary => Color(night ? 0xffa3aab8 : 0xff5a606c);
  Color get accent => Color(night ? 0xff5e8bff : 0xff105ffa);

  Future<void> toggle() async {
    final wasNight = night;
    try {
      await service.loadSettings();
      if (!mounted) return;
      setState(() => service.setTheme(wasNight ? service.day : 6));
      await service.request('saveReadConfig', service.config);
    } catch (e) {
      if (mounted) notify('$e');
    }
  }

  Future<void> connect() async {
    var address = service.base.toString();
    String? problem;
    var checking = false;
    final next = await showDialog<Uri>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (_, update) {
        Future<void> validate() async {
          if (checking) return;
          final uri = readEndpoint(address);
          if (uri == null) {
            update(() => problem = '输入的格式不对');
            return;
          }
          final candidate = Service(uri);
          update(() {
            checking = true;
            problem = null;
          });
          try {
            await candidate.request('getReadConfig');
            if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) Navigator.pop(ctx, candidate.base);
          } catch (_) {
            if (ctx.mounted) update(() {
              problem = '后端连接失败，请检查趣读 Web 服务或者设置其它可用链接';
              checking = false;
            });
          }
        }
        return AlertDialog(
          title: const Text('提示'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('请输入 后端地址 ( 如：http://127.0.0.1:9527 或者通过内网穿透的地址)'),
            TextFormField(initialValue: address, enabled: !checking, autofocus: true,
              decoration: InputDecoration(errorText: problem, errorMaxLines: 3),
              onChanged: (v) => address = v.trim(), onFieldSubmitted: (_) => validate()),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            TextButton(onPressed: checking ? null : validate, child: Text(checking ? '校验中……' : '确定')),
          ],
        );
      },
    ));
    if (next == null || !mounted) return;
    if (next.toString() == '${web.window.location.origin}/') {
      web.window.localStorage.removeItem('remoteUrl');
    } else {
      web.window.localStorage.setItem('remoteUrl', next.toString());
    }
    web.window.location.reload();
  }

  Widget tag(String title, String label, VoidCallback? tap, {double fontSize = 13}) {
    final empty = tap == null;
    final fill = empty ? (night ? 0xff292218 : 0xfffdf6ec) : (night ? 0xff1e2845 : 0xffe8f0ff);
    final edge = empty ? (night ? 0xff3e301c : 0xfffaecd8) : (night ? 0xffd1deff : 0xffc0d6ff);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, height: 19/13, color: secondary)),
      const SizedBox(height: 12),
      Material(color: Color(fill),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4), side: BorderSide(color: Color(edge))),
        child: Semantics(container: true, button: !empty, child: InkWell(onTap: tap,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fontSize, height: 18/fontSize,
                color: Color(empty ? 0xffe6a23c : night ? 0xff5e8bff : 0xff105ffa))))))),
    ]);
  }

  Widget navigation(bool mobile) {
    final history = tag('最近阅读', recent?['name'] ?? '尚无阅读记录',
      recent == null ? null : () => open(recent!, history: true));
    final status = tag('基本设定', error == null ? '已连接 ${service.base}' : '连接异常', connect, fontSize: 12);
    final gutter = EdgeInsets.only(right: mobile ? 20 : 0);
    final hoverFill = Color(night ? 0x1f5e8bff : 0x0f105ffa);
    final chip = OutlinedButton.styleFrom(
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      visualDensity: VisualDensity.standard, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(0, 29), padding: const EdgeInsets.symmetric(horizontal: 11),
    ).copyWith(
      foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.hovered) ? accent : secondary),
      side: WidgetStateProperty.resolveWith((states) => BorderSide(color: states.contains(WidgetState.hovered) ? accent : border)),
      overlayColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.hovered) ? hoverFill : null),
    );
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: gutter, child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('趣读', style: TextStyle(color: primary, fontFamily: 'Noto Serif CJK SC',
          fontWeight: FontWeight.bold, fontSize: 26, height: 37/26, letterSpacing: 26 * .04)),
        Material(color: surface, shape: CircleBorder(side: BorderSide(color: border)),
          child: BrowserTitle(night ? '切换浅色模式' : '切换深色模式', label: true,
            child: IconButton(onPressed: toggle, padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 24, height: 24),
              icon: Icon(night ? WebIcons.sunny : WebIcons.moon, size: 12, color: secondary)))),
      ])),
      const SizedBox(height: 8),
      Text('书香随行 · FunRead', style: TextStyle(fontSize: 13, height: 19/13, fontWeight: FontWeight.w500, color: secondary)),
      const SizedBox(height: 22),
      Padding(padding: gutter, child: SizedBox(height: 32, child: TextField(controller: search, onSubmitted: online,
        style: TextStyle(color: primary, fontSize: 14),
        onChanged: (value) => setState(() {
          if (value.isEmpty && results != null) {
            socket?.close();
            socket = null;
            results = null;
            error = null;
            loading = false;
          }
        }),
        decoration: InputDecoration(isDense: true, filled: true, fillColor: surface,
          contentPadding: const EdgeInsets.symmetric(vertical: 10), hintText: '搜索书籍，在线书籍自动加入书架',
          hintStyle: TextStyle(color: Color(night ? 0xff8d9095 : 0xffa8abb2), overflow: TextOverflow.clip),
          prefixIcon: const Icon(WebIcons.search, size: 14, color: Color(0xffa8abb2)),
          prefixIconConstraints: const BoxConstraints.tightFor(width: 33),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: border)))))),
      if (mobile) ...[
        const SizedBox(height: 16),
        // The connection tag can use the trailing gutter before clipping a long server address.
        LayoutBuilder(builder: (_, size) => Row(children: [
          SizedBox(width: math.max(0, (size.maxWidth - 36) / 2), child: history),
          const SizedBox(width: 16),
          Expanded(child: status),
        ])),
      ] else ...[
        const SizedBox(height: 28), history, const SizedBox(height: 24), status,
        const Spacer(),
        Row(children: [
          BrowserTitle('GitHub', child: BrowserLink(projectUrl, label: 'FunRead GitHub',
            child: TextButton(style: chip.copyWith(side: const WidgetStatePropertyAll(BorderSide.none),
              minimumSize: const WidgetStatePropertyAll(Size.square(34)), padding: const WidgetStatePropertyAll(EdgeInsets.zero)),
              onPressed: () => openBrowserTab(projectUrl),
              child: const Icon(WebIcons.github, size: 22)))),
          const SizedBox(width: 10),
          for (final link in {'bookSource': '书源管理', 'rssSource': '订阅源'}.entries)
            Padding(padding: const EdgeInsets.only(right: 10),
              child: BrowserLink('#/${link.key}', child: OutlinedButton(
                style: chip,
                onPressed: () {
                  if (!modifiedLink) Navigator.pushNamed(context, '/${link.key}');
                },
                child: Text(link.value)))),
        ]),
      ],
    ]);
    return Container(width: mobile ? null : 280, decoration: BoxDecoration(
      color: Color(night ? 0xff171b25 : 0xfff1f3f9),
      border: mobile ? Border(bottom: BorderSide(color: border)) : Border(right: BorderSide(color: border))),
      padding: mobile ? const EdgeInsets.fromLTRB(20, 18, 0, 18)
          : const EdgeInsets.fromLTRB(28, 36, 28, 24),
      child: mobile ? body : LayoutBuilder(builder: (_, size) => SingleChildScrollView(
        child: SizedBox(height: math.max(410, size.maxHeight), child: body))));
  }

  Widget card(Json book, bool mobile) {
    final cover = book['coverUrl'] as String?;
    final direct = cover != null && RegExp(r'^(https?:|data:|blob:)').hasMatch(cover) && !RegExp(r',\s*\{').hasMatch(cover);
    final proxy = service.cover(cover ?? book['bookUrl']);
    Widget image(String src) => Image.network(src, width: 82, height: 110, fit: BoxFit.cover,
      webHtmlElementStrategy: WebHtmlElementStrategy.prefer, excludeFromSemantics: true,
      errorBuilder: (_, _, _) => src != proxy ? image(proxy) : const SizedBox(width: 82));
    final muted = Color(night ? 0xff8b93a3 : 0xff646a73);
    Widget line(String label, {bool title = false, double size = 13}) =>
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: title ? primary : size == 12 ? secondary : muted,
        fontSize: title ? 16 : size, height: title ? 1.5 : null,
        fontWeight: title ? FontWeight.bold : size == 12 ? FontWeight.w500 : FontWeight.normal));
    final author = book['author'] ?? '';
    final active = hovered == book;
    final radius = BorderRadius.circular(12);
    final tags = (book['kind'] as String?)?.split(',').take(2) ?? const <String>[];
    return AnimatedContainer(duration: const Duration(milliseconds: 200), curve: Curves.ease,
      transform: Matrix4.translationValues(0, active ? -2 : 0, 0),
      decoration: BoxDecoration(borderRadius: radius,
        boxShadow: active ? [BoxShadow(color: Color(night ? 0x73000000 : 0x1a0f172a),
          offset: const Offset(0, 8), blurRadius: 20)] : const []),
      child: Material(color: surface, shape: RoundedRectangleBorder(borderRadius: radius,
      side: BorderSide(color: active ? accent : border)), child: InkWell(onTap: () => open(book),
      onHover: (inside) => setState(() => hovered = inside ? book : null), hoverColor: Colors.transparent,
      child: Padding(padding: mobile ? const EdgeInsets.symmetric(horizontal: 15, vertical: 13) : const EdgeInsets.all(17),
        child: Row(children: [
        Container(clipBehavior: Clip.antiAlias, decoration: BoxDecoration(borderRadius: BorderRadius.circular(6),
          boxShadow: [BoxShadow(color: const Color(0x24000000), blurRadius: night ? 12 : 9.53,
            offset: const Offset(0, 4))]),
          child: image(direct ? cover : proxy)),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            line(book['name'], title: true),
            if (results == null) ...[
              Row(children: [
                Flexible(child: line(author, size: 12)),
                for (final value in ['共${book['totalChapterNum']}章', dateLabel(book['lastCheckTime'] ?? 0)]) ...[
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: line('·', size: 12)),
                  line(value, size: 12),
                ],
              ]),
              line('已读：${book['durChapterTitle'] ?? ''}'),
            ] else ...[
              LayoutBuilder(builder: (_, size) => Row(children: [
                Expanded(child: line(author, size: 12)),
                for (final tag in tags) Container(
                  constraints: BoxConstraints(maxWidth: size.maxWidth / 3),
                  margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(color: Color(night ? 0xff1e2845 : 0xffe8f0ff),
                    border: Border.all(color: Color(night ? 0xffd1deff : 0xffc0d6ff)), borderRadius: BorderRadius.circular(4)),
                  child: Text(tag, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 18/12, color: accent))),
              ])),
              line(book['intro'] ?? ''),
            ],
            line('最新：${book['latestChapterTitle'] ?? ''}'),
          ])),
      ])))));
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width <= 750;
    final list = results ?? books.where((b) => ['name', 'author'].any(
        (k) => (b[k] as String? ?? '').contains(search.text))).toList();
    final inset = mobile ? 0.0 : 4.0;
    final grid = LayoutBuilder(builder: (_, size) => GridView.builder(
      padding: EdgeInsets.all(inset),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: mobile ? 1 : math.max(1, (size.maxWidth - 2 * inset + 16) ~/ 336),
        mainAxisExtent: mobile ? 136 : 144, crossAxisSpacing: 16, mainAxisSpacing: mobile ? 10 : 16),
      itemCount: list.length, itemBuilder: (_, i) => card(list[i], mobile)));
    final items = list.isEmpty ? EmptyState(results == null ? '书架空空如也，试试搜索添加书籍' : '未搜索到相关书籍', night: night) : grid;
    final body = Flex(direction: mobile ? Axis.vertical : Axis.horizontal, crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [navigation(mobile), Expanded(child: Padding(
        padding: EdgeInsets.symmetric(vertical: mobile ? 12 : 32, horizontal: mobile ? 14 : 36),
        child: loading ? Stack(fit: StackFit.expand, children: [
          IgnorePointer(child: items),
          const LoadingIndicator('正在获取书籍信息'),
        ])
          : error != null ? Center(child: results == null
            ? TextButton(onPressed: () => load(settings: true), child: Text(error!))
            : TextButton(onPressed: () => online(search.text), child: Text('$error · 重新搜索')))
          : items))],
    );
    // Keep one shelf card reachable when a small viewport or the keyboard
    // leaves less room than the navigation, card and vertical padding need.
    const minHeight = 234.0 + 136 + 2 * 12;
    return Title(title: '书架', color: primary, child: Scaffold(
      backgroundColor: Color(night ? 0xff12151d : 0xfff6f7fb),
      body: mobile ? LayoutBuilder(builder: (_, size) => SingleChildScrollView(
        primary: false, child: SizedBox(height: math.max(minHeight, size.maxHeight), child: body))) : body,
    ));
  }
}
