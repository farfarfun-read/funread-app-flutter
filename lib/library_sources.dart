import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'library_audio.dart' show Narration, speakSystemText;
import 'open_android_file.dart' show openAndroidPage;

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart' show bookKinds, bookSecondary;
import 'file_manager.dart' show pickJsonFile, pickFileReference;
import 'reader_theme.dart';
import 'share_json.dart';
import 'rss_grid.dart';
import 'selection_bar.dart';
import 'slide_selection.dart';
import 'explore.dart' show ExploreFooter, ExploreList, ExploreListState, homeSourceMenu;
import 'diagnostics.dart';
import 'rss_document.dart';
import 'rss_video.dart';
import 'qr_actions.dart';
import 'reader_form.dart';
import 'favorites.dart';
import 'check_source.dart';
import 'screen_awake.dart';
import 'source_login.dart';
import 'source_session.dart';
import 'source_fields.dart';
import 'source_groups.dart';
import 'source_share.dart';
import 'library_web.dart' show webSource;
import 'search_scope.dart';
import 'search.dart' show SearchSuggestions, SearchResultTile;
import 'logs.dart' show DiagnosticLog;
import 'source_debug.dart';
import 'source_reader.dart';

Future<void> _push(BuildContext context, Widget page) {
  final themed = InheritedTheme.captureAll(context, page);
  return Navigator.push<void>(context, MaterialPageRoute(builder: (_) => themed));
}

void _message(BuildContext context, Object error) {
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
}

Future<String?> networkImportDialog(BuildContext context, String kind, Map colors) async {
  // Import URLs can include private query parameters. Keep them out of settings and exports.
  const storage = FlutterSecureStorage();
  final key = 'import.urls.$kind';
  final history = <String>[];
  try {
    final data = await storage.read(key: key);
    if (data != null) history.addAll((jsonDecode(data) as List).whereType<String>());
  } catch (_) {
    if (context.mounted) _message(context, '无法读取导入记录，仍可输入地址');
  }
  if (!context.mounted) return null;
  var changed = false;
  final input = TextEditingController();
  final menu = MenuController();
  final route = DialogRoute<String>(
    context: context, barrierColor: const Color(0x99000000),
    builder: (dialog) => StatefulBuilder(builder: (_, update) {
      Iterable<String> urls() => sourceSuggestions(history, input.text);
      void submit() => Navigator.pop(dialog, input.text.trim());
      return ReaderTheme(config: colors, child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: Color(colors['background']),
        titlePadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
        actionsPadding: const EdgeInsets.only(right: 12, bottom: 4),
        buttonPadding: EdgeInsets.zero,
        title: Text(dialog.label('import_on_line', '网络导入')),
        content: SizedBox(width: 480, child: LayoutBuilder(builder: (_, bounds) {
          void suggest() {
            if (urls().isEmpty) {
              if (menu.isOpen) menu.close();
            } else if (!menu.isOpen) {
              menu.open();
            }
          }
          return MenuAnchor(
            controller: menu,
            crossAxisUnconstrained: false,
            menuChildren: [
              for (final url in urls()) SizedBox(width: bounds.maxWidth, child: Row(children: [
                Expanded(child: MenuItemButton(onPressed: () {
                  input.value = TextEditingValue(text: url, selection: TextSelection.collapsed(offset: url.length));
                }, child: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis))),
                IconButton(tooltip: '删除记录', onPressed: () {
                  update(() { history.remove(url); changed = true; });
                  suggest();
                }, icon: const Icon(Icons.close, size: 18)),
              ])),
            ],
            child: TextField(
              controller: input, keyboardType: TextInputType.url, enableSuggestions: false, autocorrect: false,
              style: TextStyle(fontSize: 18, color: Color(colors['text'])),
              decoration: InputDecoration(
                hintText: 'url', isDense: true, contentPadding: const EdgeInsets.only(top: 9, bottom: 3),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(colors['accent']))),
              ),
              onTap: suggest, onChanged: (_) { update(() {}); suggest(); }, onSubmitted: (_) => submit(),
            ),
          );
        })),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('cancel', '取消'))),
          TextButton(onPressed: submit, child: Text(dialog.label('dialog_confirm', '确定'))),
        ],
      ));
    }),
  );
  final value = await Navigator.push(context, route);
  await route.completed;
  input.dispose();
  final uri = value == null ? null : Uri.tryParse(value);
  if (value != null && uri != null && ['http', 'https'].contains(uri.scheme) && uri.host.isNotEmpty &&
      uri.userInfo.isEmpty && value.length <= 4096 && !history.contains(value)) {
    history.insert(0, value);
    changed = true;
  }
  if (changed) {
    try {
      await storage.write(key: key, value: jsonEncode(history.take(30).toList()));
    } catch (_) {
      if (context.mounted) _message(context, '无法更新导入记录');
    }
  }
  return value;
}

Future<String?> inputTextDialog(BuildContext context, String title, String value,
    {bool multiline = false}) =>
    showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: TextFormField(
            initialValue: value,
            autofocus: true,
            onChanged: (text) => value = text,
            maxLines: multiline ? 12 : 1,
            onFieldSubmitted: multiline ? null : (text) => Navigator.pop(context, text.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, value.trim()), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      ),
    );

String sourceHost(Map row) {
  final uri = Uri.tryParse(row['bookSourceUrl'] ?? '');
  if (uri == null || !['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) return '#';
  return uri.host;
}

Uint8List sourceExportJson(List<Map> published) => utf8.encode(sourceListText(published));

List<Map> managedSources(List<Map> entries, {required bool rss, required String sort,
    required bool reverse, required String query, String? filter, bool byHost = false, Map<String, String>? domains,
    Map<String, int> published = const {}}) {
  final name = rss ? 'sourceName' : 'bookSourceName';
  final url = rss ? 'sourceUrl' : 'bookSourceUrl';
  final group = rss ? 'sourceGroup' : 'bookSourceGroup';
  final comment = rss ? 'sourceComment' : 'bookSourceComment';
  final needle = query.toLowerCase();
  final rows = entries.where((row) => switch (filter) {
    'enabled' => row['enabled'] == 1,
    'disabled' => row['enabled'] == 0,
    'need_login' => rss ? (row['loginUrl'] ?? '').isNotEmpty : (row['loginUrl'] ?? '').trim().isNotEmpty,
    'no_group' => (row[group] ?? '').isEmpty || row[group].contains('未分组'),
    'enabled_explore' => row['enabledExplore'] == 1,
    'disabled_explore' => row['enabledExplore'] == 0,
    _ => query.startsWith('group:')
        ? sourceGroups({'bookSourceGroup': row[group]}).contains(query.substring(6))
        : query.isEmpty || [row[name], row[url], row[group], row[comment]]
            .whereType<String>().any((value) => value.toLowerCase().contains(needle)),
  }).toList();
  if (!byHost && sort == 'manual') return reverse ? rows.reversed.toList() : rows;
  const modes = ['manual', 'name', 'url', 'weight', 'updated', 'enabled', 'response'];
  final mode = byHost ? 7 : modes.indexOf(sort);
  int value(Map row) => switch (mode) {
    4 || 7 => published[row[url]] ?? row['lastUpdateTime'] ?? 0,
    5 => row['enabled'] ?? 0,
    6 => row['respondTime'] ?? 0,
    _ => row['weight'] ?? 0,
  };
  final result = sourceManagementOrder(mode, !reverse, rows.map(value).toList(), [
    if (byHost) for (final row in rows) sourceHost(row)
    else if (mode == 1 || mode == 2 || mode == 5)
      for (final row in rows) row[mode == 2 ? url : name] ?? '',
  ]);
  if (byHost && domains != null) {
    for (final (i, row) in rows.indexed) {
      domains[row[url]] = result[1][i];
    }
  }
  return [for (final i in result[0]) rows[i]];
}

void selectSourceInterval(List items, Map<String, Map> selected) {
  bool picked(dynamic row) => selected.containsKey(row['key']);
  final first = items.indexWhere(picked);
  if (first < 0) return;
  final last = items.lastIndexWhere(picked);
  for (final row in items.getRange(first, last + 1)) {
    selected.putIfAbsent(row['key'], () => row['original']);
  }
}

Future<String?> editLibrarySource(BuildContext context, Library db, bool rss, {
  Map? row, bool debugOnly = false, bool video = false, Future<void> Function(Map)? search,
}) async {
  final theme = Theme.of(context);
  final colors = {
    'primary': theme.primaryColor.toARGB32(),
    'background': theme.colorScheme.surface.toARGB32(),
    'text': theme.colorScheme.onSurface.toARGB32(),
    'secondary': theme.colorScheme.onSurfaceVariant.toARGB32(),
    'accent': theme.colorScheme.primary.toARGB32(),
    ...?context.findAncestorWidgetOfExactType<ReaderTheme>()?.config,
  };
  Future<String?> scan() => scanText(context, colors);
  Future<String?> download(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.userInfo.isNotEmpty || uri.host.isEmpty || !['http', 'https'].contains(uri.scheme)) {
      throw const FormatException('无效的书源链接');
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('import_on_line', '网络导入')),
        content: Text('从 ${uri.origin} 下载书源配置？请确认来源可信。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('ok', '确认'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return null;
    try {
      return await sourceJson(url);
    } catch (_) {
      throw const FormatException('下载书源配置失败');
    }
  }

  Future<void> debug(Map row) async {
    row = await db.runtimeSource(row, session: false);
    final isFeed = rss;
    if (!context.mounted) return;
    await _push(
      context,
      SourceDebugScreen(
        book: !rss,
        keyword: debugKeyword(row),
        refresh: isFeed ? null : () => evaluateSource(row, (input) => sourceCategories(input, false)),
        run: (term, raw, capture) => debugSource(row, isFeed, term, raw: raw, run: capture),
        scan: scan,
        link: (url) => openWeb(context, db, row[rss ? 'sourceName' : 'bookSourceName'] ?? '', url),
      ),
    );
  }

  if (debugOnly) {
    if (row != null) await debug(row);
    return null;
  }
  final key = rss ? 'sourceUrl' : 'bookSourceUrl';
  final name = rss ? 'sourceName' : 'bookSourceName';
  final required = context.label('non_null_name_url', '名称和 URL 不能为空');
  final original = row == null ? (video ? const {
    'ruleContent': videoPrefix, 'enabledCookieJar': false, 'enableJs': false,
  } : const {}) :
      webSource((await db.publishedSources(rss ? 'rssSource' : 'bookSource', [row])).single);
  if (!context.mounted) return null;
  var current = row;
  String? savedUrl;

  Future<Map> persist(Map draft, bool changed) async {
    if ((draft[key] ?? '').trim().isEmpty || (draft[name] ?? '').trim().isEmpty) {
      throw FormatException(required);
    }
    final before = current;
    if (!changed && before != null) {
      // Opening login or debug without edits must not invalidate the source session.
      if (!mapEquals(before, await db.source(rss, before[key]))) throw const FormatException('来源已变更，请重新打开');
      return before;
    }
    final saved = await db.saveSourceDraft(rss, before, draft);
    current = saved;
    savedUrl = saved[key];
    return saved;
  }

  await _push(
    context,
    SourceFieldsPanel(
      maxLines: db.sourceEditMaxLine,
      colors: colors,
      original: original,
      rss: rss,
      debug: debug,
      persist: persist,
      search: rss ? null : search,
      login: (source) => showSourceLogin(context, source),
      variable: (source) => editSourceVariable(context, colors, db, source),
      clearCookies: (draft) async {
        final saved = current;
        if (saved == null || saved[key] != draft[key]) throw const FormatException('请先保存来源地址');
        await saveSession(saved, null);
      },
      scan: scan,
      download: rss ? null : download,
      groups: rss ? null : () => db.sourceGroups('book_sources'),
      pickFile: () => pickFileReference(context, colors),
      showInitialHelp: db.onRuleHelpRead != null,
      help: (guide) async {
        final text = await guide.load();
        if (!context.mounted) return;
        final title = context.label('help', '帮助');
        await showSourceText(context, colors, (url) => openWeb(context, db, title, url), title, text, markdown: true);
        if (context.mounted) await db.onRuleHelpRead?.call();
      },
      keys: db.rules('keyboardAssists').then((rows) => rows.where((r) => r['type'] == 0).toList()),
    ),
  );
  return savedUrl;
}

Future<bool> editVariable(BuildContext context, Map colors, String title, String value,
    String? sourceComment, String usage, Future<void> Function(String) save) async {
  final comment = sourceComment == null || sourceComment.trim().isEmpty ? usage : '$sourceComment\n$usage';
  final dark = readerBrightness(Color(colors['background'])) == Brightness.dark;
  final result = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialog) => ReaderForm.variable(
      config: {
        ...colors, 'card': dark ? 0xff1c2233 : 0xffffffff, 'title': title, 'variable': value, 'comment': comment,
        'labels': {'save': context.label('save', '保存'), 'comment': context.label('variable_comment', '变量说明')},
      },
      submit: (action, data) async {
        if (action == 'save') await save(data);
        if (dialog.mounted) Navigator.pop(dialog, action == 'save');
      },
    ),
  );
  return result == true;
}

Future<bool> editSourceVariable(BuildContext context, Map colors, Library db, Map source) async {
  final String key = source['bookSourceUrl'] ?? source['sourceUrl'];
  final previous = await db.sourceVariable(key);
  if (!context.mounted) return false;
  return editVariable(context, colors, context.label('set_source_variable', '设置源变量'), previous,
      source['variableComment'], '源变量可在js中通过source.getVariable()获取',
      (value) => db.saveVariable(key, previous, value));
}

typedef OpenOnlineBook = Future<void> Function(List<(Map, Map)> matches);

class LibrarySources extends StatefulWidget {
  const LibrarySources({super.key, required this.importJson, required this.library, this.rssHome, this.help, this.importLink,
    required this.colors, required this.read, this.manage = false, this.openBook, this.cover, this.configureChecks,
    this.exploreKey, this.searchSource, this.showChecks});
  final GlobalKey<ExploreListState>? exploreKey;
  final Future<void> Function(String url)? searchSource;
  final Future<void> Function()? configureChecks;
  final VoidCallback? showChecks;
  final Widget Function(Map)? cover;
  final OpenOnlineBook? openBook;
  final Map colors;
  final bool manage;
  final Future<void> Function(bool)? help;
  final Future<void> Function(String)? importLink;
  final Future<void> Function(String, {String? expected}) importJson;
  final Library library;
  final ({VoidCallback rules, Future<void> Function(String) importLink})? rssHome;
  final Future<void> Function(String) read;
  @override
  State<LibrarySources> createState() => _LibrarySourcesState();
}

class _LibrarySourcesState extends State<LibrarySources> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  Library get db => widget.library;
  bool get rss => widget.rssHome != null;
  final _query = TextEditingController();
  String get _kind => rss ? '订阅源' : '书源';
  String _filter = '';
  String _sort = 'manual';
  List? _dragRows;
  String? _statusFilter;
  bool _reverse = false, _byHost = false;

  final _selected = <String, Map>{};
  late final _checks = rss ? SourceCheckBatch(db, rss: true) : SourceCheckBatch.forLibrary(db);
  bool get _checking => widget.manage && _checks.running;
  bool _onTop = false, _awake = false;
  Timer? _exploreRefresh;
  String get _progressFormat => context.label('progress_show', r'%1$s      进度 %2$d/%3$d');
  int _generation = 0;
  String get _id => rss ? 'sourceUrl' : 'bookSourceUrl';
  String get _name => rss ? 'sourceName' : 'bookSourceName';
  String get _group => rss ? 'sourceGroup' : 'bookSourceGroup';
  late final StreamSubscription<Set<String>> _subscription;
  late Future<Map> _results = _fetch();

  @override
  void initState() {
    super.initState();
    if (widget.manage) _checks.addListener(_checkChanged);
    _subscription = db.changes.listen((tables) {
      // Completed checks write one row at a time. Refresh once when the batch ends.
      if (!mounted || _checking || !tables.contains(rss ? 'rssSources' : 'book_sources')) return;
      if (!widget.manage && !rss && _checks.running) {
        // Keep Discovery up to date without spawning an isolate per completed check.
        _exploreRefresh ??= Timer(const Duration(milliseconds: 300), () {
          _exploreRefresh = null;
          _reload();
        });
      } else {
        _exploreRefresh?.cancel();
        _exploreRefresh = null;
        _reload();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.manage || rss) return;
    _onTop = ModalRoute.isCurrentOf(context) == true;
    _keepScreenOn();
  }

  void _keepScreenOn() {
    if (rss) return;
    final awake = _onTop && _checking;
    if (_awake == awake) return;
    _awake = awake;
    unawaited(ScreenAwake.device.set(this, awake).catchError((Object error, StackTrace stack) =>
        diagnostics.record('书源校验保持亮屏', error, stack)));
  }

  @override
  void dispose() {
    _generation++;
    if (widget.manage) {
      _checks.removeListener(_checkChanged);
      if (rss) _checks.cancel();
      _onTop = false;
      _keepScreenOn();
    }
    _cancelFeed?.call();
    _exploreRefresh?.cancel();
    _subscription.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<Map> _fetch({bool checkGroups = false}) async {
    if (!widget.manage) return db.sources(rss ? 'rss' : 'explore', _filter);
    final generation = ++_generation;
    final rows = await db.allSources(rss);
    final domains = <String, String>{};
    final sort = _sort, byHost = _byHost;
    final published = <String, int>{};
    if (sort == 'updated' || byHost) {
      // Only the sort key uses publication time. Actions must keep each row's local revision.
      final times = await db.importVersions(rss ? 'rssSource' : 'bookSource', rows);
      for (final (i, row) in rows.indexed) {
        published[row[_id]] = times[i];
      }
    }
    final groups = orderedSourceGroups(rss ? rows.map((row) => {'bookSourceGroup': row[_group]}) : rows);
    if (mounted && generation == _generation) {
      // Keep hidden selections by URL and use the latest displayed revision for the next action.
      if (_selected.isNotEmpty) {
        final current = <String, Map>{
          for (final row in rows) if (_selected.containsKey(row[_id])) row[_id]: row,
        };
        _selected..clear()..addAll(current);
      }
      if (checkGroups && _filter.isEmpty && groups.any((name) => name.contains('失效'))) {
        _query.text = _filter = '失效';
        _statusFilter = null;
        _message(context, '发现有失效书源，已为您自动筛选！');
      }
    }
    final visible = managedSources(rows, rss: rss, sort: sort, reverse: _reverse, query: _filter,
        filter: _statusFilter, byHost: byHost, domains: domains, published: published);
    return {
      'groups': groups,
      if (byHost) ...{
        'dbOrder': [for (final row in rows) row[_id]],
        'published': published,
      },
      'items': <Map>[
        for (final row in visible)
          {...row, 'original': row, 'key': row[_id], 'name': row[_name], 'domain': domains[row[_id]]},
      ],
    };
  }

  void _reload({bool checkGroups = false}) => setState(() {
    _results = _fetch(checkGroups: checkGroups);
  });

  Future<void> _import(String text) =>
      widget.importJson(text, expected: rss ? 'sources' : 'bookSource');

  Future<void> _importInput(String text) async {
    final uri = Uri.tryParse(text);
    if (uri != null && const {'funread', 'legado', 'yuedu'}.contains(uri.scheme)) {
      final address = sourceImportAddress(text);
      if (address == null) throw const FormatException('无效的来源导入链接');
      if (!rss && importRoute(uri) != 'bookSource') throw const FormatException('请选择书源链接');
      final handler = widget.rssHome?.importLink ?? widget.importLink;
      if (handler == null) throw const FormatException('无法处理此导入链接');
      await handler(address);
    } else if (uri?.scheme == 'https' || uri?.scheme == 'http') {
      final data = await sourceJson(text);
      await _import(data);
    } else {
      await _import(text);
    }
  }

  Future<void> _menu(String action) async {
    try {
      switch (action) {
        case '新建视频源':
          await editLibrarySource(context, db, true, video: true);
        case '新建':
          await editLibrarySource(context, db, rss, search: _searchInSource);
        case '管理':
          await _push(context, LibrarySources(importJson: widget.importJson, library: db,
              rssHome: widget.rssHome, help: widget.help, colors: widget.colors, read: widget.read, manage: true,
              configureChecks: widget.configureChecks, showChecks: widget.showChecks));
        case '分组管理':
          await showSourceGroups(context, db, rss ? 'rssSources' : 'book_sources', widget.colors);
        case '帮助':
          await widget.help!(rss);
        case '默认规则':
          await _import(await rootBundle.loadString('android/app/src/main/assets/defaultData/rssSources.json'));
        case '二维码导入':
          final text = await scanText(context, widget.colors);
          if (text == null || !mounted) return;
          final input = await inputTextDialog(context, '确认导入$_kind', text, multiline: true);
          if (input != null && input.isNotEmpty) await _importInput(input);
        case '按域名分组':
          _byHost = !_byHost;
          _reload();
        case '文件导入':
          final file = await pickJsonFile(context, widget.colors);
          if (file == null || !mounted) return;
          if (await file.length() > 32 << 20) throw const FormatException('来源文件过大');
          final document = await sharedJsonDocument(await file.readAsBytes());
          if (!mounted) return;
          await _import(document);
        case '粘贴导入':
          final data = await Clipboard.getData(Clipboard.kTextPlain);
          if (!mounted) return;
          final json = await inputTextDialog(context, '导入$_kind', data?.text ?? '', multiline: true);
          if (json != null && json.isNotEmpty) await _importInput(json);
        case '网络导入':
          final url = await networkImportDialog(context, rss ? 'rssSource' : 'bookSource', widget.colors);
          if (url == null || url.isEmpty) return;
          await _importInput(url);
        case '添加订阅':
          final url = await inputTextDialog(context, 'RSS 或 Atom 地址', '');
          if (!mounted || url == null || url.isEmpty) return;
          final feed = sourceUri(url);
          final name = await inputTextDialog(context, '订阅名称', feed.host);
          if (name != null) await _import(jsonEncode({'sourceName': name, 'sourceUrl': feed.toString()}));
        case '收藏夹':
          await _push(
            context,
            FavoritesScreen(
              groups: db.favorites,
              open: (row) async {
                final article = await db.favorite(row['origin'], row['link']);
                if (article == null) throw const FormatException('收藏已删除');
                if (mounted) await openWeb(context, db, row['title'], row['link'], article: article, onImport: widget.rssHome?.importLink);
              },
              edit: (row) => _editRssFavorite(context, db, row, widget.colors),
              remove: db.removeFavorite,
              deleteGroup: db.deleteFavoriteGroup,
              clear: db.clearFavorites,
            ),
          );
        case '浏览记录':
          await _showFeedArchive(context, db, widget.rssHome!.importLink);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  void _toggle(Map row) {
    if (_selected.remove(row['key']) == null) _selected[row['key']] = row['original'];
  }

  Widget _tools(Map page) {
    final List items = page['items'];
    if (_checking) {
      final summary = '${_checks.foregroundOnly ? "仅前台校验  " : ""}${_checks.progress(_progressFormat)}';
      return Material(color: Theme.of(context).colorScheme.inverseSurface, child: SafeArea(top: false,
        child: Padding(padding: const EdgeInsetsDirectional.only(start: 16, end: 8), child: Row(children: [
          Expanded(child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface))),
          TextButton(onPressed: _checks.cancel, child: Text(context.label('cancel', '取消'),
              style: TextStyle(color: Theme.of(context).colorScheme.inversePrimary))),
        ])),
      ));
    }
    final all = items.isNotEmpty && items.every((r) => _selected.containsKey(r['key']));
    final menu = {
      '启用': context.label('enable_selection', '启用所选'),
      '禁用': context.label('disable_selection', '禁用所选'),
      '添加分组': context.label('add_group', '添加分组'),
      '移除分组': context.label('remove_group', '移除分组'),
      if (!rss) ...{
        '开启发现': context.label('enable_explore', '启用发现'),
        '关闭发现': context.label('disable_explore', '禁用发现'),
      },
      '置顶': context.label('selection_to_top', '置顶所选'),
      '置底': context.label('selection_to_bottom', '置底所选'),
      '导出': context.label('export_selection', '导出所选'),
      '分享': context.label('share_selected_source', '分享选中源'),
      if (!rss) '校验': context.label('check_select_source', '校验所选'),
      '区间': context.label('check_selected_interval', '选中所选区间'),
    };
    final actions = {
      ...menu,
      if (rss) '校验': context.label('check_select_source', '校验所选'),
      '复制': '复制',
      '分组': '替换全部分组',
    };
    final selected = <Map>[
      for (final item in items)
        if (_selected[item['key']] case final Map row) row,
    ];
    return SelectionBar(
      config: {
        ...widget.colors, 'bottom': widget.colors['bottom'] ?? widget.colors['background'], 'bottomText': widget.colors['text'],
        'disabled': Theme.of(context).disabledColor.toARGB32(), 'elevation': 0,
        'labels': {'inverse': context.label('revert_selection', '反选'), 'more': '批量操作'},
      },
      selection: {
        'enabled': selected.isNotEmpty, 'all': all, 'revision': _generation,
        "count": selectionCount(context, selected.length, items.length),
      },
      mainLabel: context.label('delete', '删除'),
      menu: actions.values.toList().asMap(), moreFrom: menu.length,
      send: (action) {
        if (action == 'main') {
          if (selected.isNotEmpty) _batch('删除', selected);
          return;
        }
        setState(() {
          for (final row in items) {
            if (action == 'all' ? !all : !_selected.containsKey(row['key'])) {
              _selected[row['key']] = row['original'];
            } else {
              _selected.remove(row['key']);
            }
          }
        });
      },
      onMenu: (index, revision) {
        if (revision != _generation || selected.isEmpty) return;
        final action = actions.keys.elementAt(index);
        if (action == '区间') {
          setState(() => selectSourceInterval(items, _selected));
        } else if (page['dbOrder'] != null && (action == '导出' || action == '分享') &&
            selected.length * 10 >= items.length * 3) {
          // Android exports sparse selections in display order. At 30% it uses
          // the active sort without domain headings, preserving database ties.
          final chosen = {for (final row in selected) row[_id]: row};
          final rows = <Map>[for (final id in page['dbOrder']) ?chosen[id]];
          _batch(action, managedSources(rows, rss: false, sort: _sort, reverse: _reverse,
              query: '', published: page['published']));
        } else {
          _batch(action, selected);
        }
      },
    );
  }

  Future<void> _batch(String action, List<Map> rows) async {
    try {
      if (action == '校验') return await _check(rows);
      if (action == '导出' || action == '分享' || action == '复制') {
        final items = await db.publishedSources(rss ? 'rssSource' : 'bookSource', rows);
        if (!mounted) return;
        final name = rss ? 'exportRssSource.json' : 'bookSource.json';
        if (action == '导出') {
          await exportJson(context, widget.colors, name, sourceExportJson(items));
        } else if (action == '分享') {
          await shareJson(context, name, sourceExportJson(items), context.label('share_selected_source', '分享选中源'));
        } else {
          await Clipboard.setData(ClipboardData(text: sourceListText(items)));
          if (mounted) _message(context, '已复制 ${rows.length} 个$_kind');
        }
        return;
      }
      String? group;
      if (action == '添加分组' || action == '移除分组') {
        final names = await db.sourceGroups(rss ? 'rssSources' : 'book_sources');
        if (!mounted) return;
        group = await sourceGroupInput(context, widget.colors,
            context.label(action == '添加分组' ? 'add_group' : 'remove_group', action), suggestions: names);
        if (!mounted || group == null || group.isEmpty) return;
      }
      if (action == '分组') {
        group = await inputTextDialog(context, '分组（逗号分隔，留空清除）', rows.length == 1 ? rows.single[_group] ?? '' : '');
        if (group == null || !mounted) return;
      }
      if (action == '删除' && (!await confirmSelectionDelete(context, widget.colors) || !mounted)) return;
      await db.changeSources(rss, rows, action, group: group);
      if (mounted && action == '删除') {
        setState(() {
          for (final row in rows) {
            _selected.remove(row[_id]);
          }
        });
      }
    } catch (e) {
      if (mounted) _message(context, e);
    }
  }

  void _checkChanged() {
    if (!mounted) return;
    _keepScreenOn();
    if (_checking) {
      setState(() {});
    } else {
      _reload(checkGroups: !rss && _checks.completed);
    }
  }

  Future<void> _check(List<Map> rows) async {
    if (_checking) return;
    if (!rss) {
      final keyword = await sourceCheckKeyword(context, widget.colors, db.checkKeyword, widget.configureChecks);
      if (!mounted || keyword == null || _checking) return;
      if (keyword.isNotEmpty) db.checkKeyword = keyword;
    }
    _generation++;
    unawaited(_checks.start(rows, title: context.label('check_book_source', '校验书源'),
        cancelLabel: context.label('cancel', '取消'), format: _progressFormat, open: widget.showChecks)
        .catchError((Object error, StackTrace stack) => diagnostics.record('启动书源校验', error, stack)));
  }

  Future<void> _searchInSource(Map row) async {
    if (!const SearchScope().accepts(row)) throw const FormatException('请先启用此书源并设置搜索规则');
    final String url = row['bookSourceUrl'];
    if (widget.searchSource != null) return widget.searchSource!(url);
    await _push(context, OnlineSearch(
      library: db, read: widget.read, scope: SearchScope(url: url),
      colors: widget.colors, openBook: widget.openBook, cover: widget.cover,
    ));
  }

  Future<void> _rowMenu(BuildContext anchor, Map row) async {
    final box = anchor.findRenderObject() as RenderBox;
    final color = Color(widget.colors['text']);
    final explore = row['enabledExplore'] == 1;
    final choice = await readerToolbarMenu<String>(
      context: anchor, rowHeight: box.size.height,
      anchor: box.localToGlobal(Offset(0, box.size.height)),
      items: [
        if (_sort == 'manual') ...[
          readerMenuOption(color, '置顶', context.label('to_top', '置顶')),
          readerMenuOption(color, '置底', context.label('to_bottom', '置底')),
        ],
        if (!rss) ...[
          if ((row['loginUrl'] ?? '').trim().isNotEmpty)
            readerMenuOption(color, '登录', context.label('login', '登录')),
          readerMenuOption(color, '搜索', context.label('search', '搜索')),
          readerMenuOption(color, '调试', context.label('debug', '调试')),
        ],
        readerMenuOption(color, '删除', context.label('delete', '删除')),
        if (!rss && (row['exploreUrl'] ?? '').trim().isNotEmpty)
          readerMenuOption(color, explore ? '关闭发现' : '开启发现',
              explore ? context.label('disable_explore', '禁用发现') : context.label('enable_explore', '启用发现')),
      ],
    );
    if (choice != null && mounted && anchor.mounted) await _edit(row, action: choice);
  }

  Future<void> _edit(Map item, {String? action}) async {
    try {
      final row = await db.source(rss, item['key']);
      if (!mounted) return;
      if (row[_name] != item['name'] || row['lastUpdateTime'] != item['lastUpdateTime']) {
        throw FormatException('$_kind已变更');
      }
      // Long-press retains the extra editing, clipboard, and session actions.
      action ??= await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: Text(item['name']), subtitle: Text(item['key'])),
              for (final text in [
                '编辑',
                '编辑 JSON',
                '登录',
                '清除登录',
                '设置变量',
                '分组',
                if (_sort == 'manual') ...['置顶', '置底'],
                '调试',
                '复制',
                row['enabled'] == 1 ? '禁用' : '启用',
                if (!rss && (row['exploreUrl'] ?? '').trim().isNotEmpty)
                  row['enabledExplore'] == 1 ? '关闭发现' : '开启发现',
                '删除',
              ])
                ListTile(title: Text(text), onTap: () => Navigator.pop(context, text)),
            ],
          ),
        ),
      );
      if (!mounted || action == null) return;
      switch (action) {
        case '编辑':
          await editLibrarySource(context, db, rss, row: row, search: _searchInSource);
        case '登录':
          await showSourceLogin(context, row);
        case '搜索':
          await _searchInSource(row);
        case '清除登录':
          await saveSession(row, null);
          if (mounted) _message(context, '已清除当前来源的登录凭据');
        case '设置变量':
          await editSourceVariable(context, widget.colors, db, row);
        case '编辑 JSON':
          await _push(
            context,
            CodeEditorPanel(
              code: const JsonEncoder.withIndent('  ').convert(webSource(row)),
              save: (text) => db.editSource(rss, row, jsonDecode(text) as Map),
            ),
          );
        case '调试':
          await editLibrarySource(context, db, rss, row: row, debugOnly: true);
        case '复制':
          final items = await db.publishedSources(rss ? 'rssSource' : 'bookSource', [row]);
          if (mounted) await transferSource(context, items.single, rss, SourceTransfer.copy);
        case '置顶':
          await _batch(_reverse ? '置底' : '置顶', [row]);
        case '置底':
          await _batch(_reverse ? '置顶' : '置底', [row]);
        case '启用' || '禁用' || '开启发现' || '关闭发现' || '分组':
          await _batch(action, [row]);
        case '删除':
          if (await confirmSelectionDelete(context, widget.colors, name: item['name']) && mounted) {
            await db.removeSource(rss, row);
            if (mounted) setState(() => _selected.remove(item['key']));
          }
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<void> _homeMenu(BuildContext tile, Map item) async {
    try {
      final explore = tile.findAncestorStateOfType<ExploreListState>();
      final row = await db.source(rss, item['key']);
      if (!mounted || !tile.mounted) return;
      if (row[_name] != item['name'] || (rss ? row['enabled'] != 1
          : row['enabledExplore'] != 1 || row['lastUpdateTime'] != item['updated'])) {
        throw FormatException('$_kind已变更');
      }
      final action = await homeSourceMenu(context, tile, item, !rss, (key) => switch (key) {
        'edit' => context.label('edit', '编辑'),
        'top' => context.label('to_top', '置顶'),
        'login' => context.label('login', '登录'),
        'search' => context.label('search', '搜索'),
        'refresh' => context.label('refresh', '刷新'),
        'disable' => context.label('disable_source', '禁用源'),
        'delete' => context.label('delete', '删除'),
        'prompt' => context.label('draw', '提醒'),
        'confirm' => context.label('sure_del', '是否确认删除？'),
        'yes' => context.label('yes', '是'),
        'no' => context.label('no', '否'),
        _ => throw ArgumentError.value(key),
      }, colors: widget.colors);
      if (!mounted || action == null) return;
      switch (action) {
        case 'edit':
          await editLibrarySource(context, db, rss, row: row, search: _searchInSource);
        case 'login':
          await showSourceLogin(context, row);
          _categories.remove(item['key']);
        case 'search':
          await _searchInSource(row);
        case 'refresh':
          _categories.remove(item['key']);
          if (explore != null && explore.mounted) await explore.refresh(item['key']);
        case 'top' || 'delete' || 'disable':
          await db.changeSources(rss, [row], const {'top': '置顶', 'delete': '删除', 'disable': '禁用'}[action]!);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  bool _openingFeed = false;
  final _feedCategories = RssCategoriesCache();
  final _categories = ExploreCategoriesCache();
  VoidCallback? _cancelFeed;

  Future<void> _open(Map item) async {
    if (_openingFeed) return;
    _openingFeed = true;
    try {
      final source = await db.runtimeSource(await db.source(true, item['key']));
      if (source['enabled'] != 1) throw const FormatException('订阅源已停用');
      final tabs = await cancellableSourceRequest(() => _feedCategories.load(source), (cancel) {
        if (!mounted) return cancel();
        _cancelFeed = cancel;
      });
      _cancelFeed = null;
      if (!mounted) return;
      await _checkRssSource(db, source);
      if (!mounted) return;
      if (singleRss(source)) {
        final (input, link) = rssSinglePage(source, tabs.values.single);
        final saved = await db.article(source['sourceUrl'], link);
        final row = saved ?? {
          'origin': source['sourceUrl'], 'sort': '', 'title': source['sourceName'], 'link': link,
          'group': '默认分组', 'read': false,
        };
        if (!mounted) return;
        if (saved == null) await db.saveArticles(source, '', [row]);
        if (!mounted) return;
        await openWeb(context, db, row['title'], link, article: row, source: input,
            onImport: widget.rssHome!.importLink);
      } else {
        await _push(context, _FeedChannels(db: db, source: source, tabs: tabs, colors: widget.colors, cache: _feedCategories,
            onImport: widget.rssHome!.importLink));
      }
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      _openingFeed = false;
      _cancelFeed = null;
    }
  }

  Future<Map> _exploreSource(Map item) async {
    final source = await db.source(false, item['key']);
    if (source['lastUpdateTime'] != item['updated'] || source['enabledExplore'] != 1) {
      throw const FormatException('书源已更新，请重新展开');
    }
    return db.runtimeSource(source);
  }

  List<(String, String)> get _filters => [
    ('enabled', '已启用'), ('disabled', '已禁用'), ('need_login', '需要登录'), ('no_group', '未分组'),
    if (!rss) ...[('enabled_explore', '已启用发现'), ('disabled_explore', '已禁用发现')],
  ];

  void _search(String value, [String? status]) {
    _statusFilter = status ?? (widget.manage
        ? _filters.where((item) => context.label(item.$1, item.$2) == value).firstOrNull?.$1
        : null);
    _filter = value;
    _reload();
  }

  Widget _groups(List groups) => readerMenuButton<(String, String?)>(
    tooltip: context.label('group', '分组'), icon: const ImageIcon(AssetImage('assets/navigation/groups.png')),
    onSelected: (choice) {
      if (choice.$1 == 'manage') {
        _menu('分组管理');
        return;
      }
      _query.text = choice.$1;
      _search(_query.text, choice.$2);
    },
    itemBuilder: (_) => [
      if (widget.manage) ...[
        PopupMenuItem(value: ('manage', null), child: Text(context.label('group_manage', '分组管理'))),
        for (final (key, fallback) in _filters)
          PopupMenuItem(value: (context.label(key, fallback), key), child: Text(context.label(key, fallback))),
      ],
      for (final group in groups) PopupMenuItem(value: ('group:$group', null), child: Text(group)),
    ],
  );

  Widget _sourcesPage(Map colors) {
    return FutureBuilder<Map>(
      future: _results,
      builder: (context, snapshot) {
        final groups = snapshot.data?['groups'] ?? const [];
        return Scaffold(
          backgroundColor: colors['transparentPage'] == 1 ? Colors.transparent : Color(colors['background']),
          appBar: AppBar(
            automaticallyImplyLeading: false,
            titleSpacing: 0,
            title: Padding(
              padding: const EdgeInsets.only(left: 16),
              child: ReaderSearchField(
                config: {...colors, 'labels': {'clear': context.label('clear', '清空')}},
                hint: rss ? context.label('rss', '订阅') : context.label('screen_find', '筛选发现书源'),
                controller: _query, onChanged: _search,
              ),
            ),
            actions: [
              if (rss)
                IconButton(tooltip: context.label('favorite', '收藏夹'), icon: const ImageIcon(AssetImage('assets/navigation/star.png')),
                    onPressed: () => _menu('收藏夹')),
              _groups(groups),
              if (rss) IconButton(tooltip: '$_kind管理', icon: const ImageIcon(AssetImage('assets/navigation/settings.png')), onPressed: () => _menu('管理')),
            ],
          ),
          body: snapshot.hasError ? Center(child: Text('${snapshot.error}'))
              : !snapshot.hasData ? const Center(child: CircularProgressIndicator())
              : !rss ? ExploreList(
                  items: (snapshot.requireData['items'] as List).cast<Map>(),
                  empty: _filter.isEmpty ? context.label('explore_empty', '暂无发现书源') : '',
                  eInk: colors['background'] == 0xffffffff, text: Color(colors['text']),
                  secondary: bookSecondary(colors), accent: Color(colors['accent']),
                  key: widget.exploreKey, onMenu: _homeMenu,
                  load: (row) async {
                    final source = await _exploreSource(row);
                    return _categories.load(source);
                  },
                  open: (row, title, url) async {
                    final source = await _exploreSource(row);
                    if (!mounted) return;
                    await _push(this.context, OnlineSearch(
                      library: db, read: widget.read, source: source, path: url, title: title, openBook: widget.openBook,
                      colors: colors, cover: widget.cover,
                    ));
                  },
                )
              : RssGrid(
                  items: snapshot.requireData['items'], rulesLabel: context.label('rule_subscription', '规则订阅'),
                  secondary: Color(colors['secondary']), rules: widget.rssHome!.rules, open: _open, menu: _homeMenu,
                  icon: (row) => _FeedIcon(key: ValueKey((row['key'], row['icon'])), db: db, row: row),
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.manage) return _sourcesPage(widget.colors);
    final menuColor = Color(widget.colors['text']);
    final toolbarIcon = Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7);
    return FutureBuilder<Map>(
      future: _results,
      builder: (context, snapshot) {
        final List<Map> items = snapshot.data?['items'] ?? const [];
        final manual = _sort == 'manual' && !_byHost && snapshot.connectionState == ConnectionState.done;
        final page = Scaffold(
          backgroundColor: Color(widget.colors['background']),
          appBar: AppBar(
            leading: Navigator.canPop(context) ? BackButton(color: toolbarIcon) : null,
            titleSpacing: 0,
            title: ReaderSearchField(
              config: {...widget.colors, 'labels': {'clear': context.label('clear', '清空')}},
              hint: context.label(rss ? 'search_rss_source' : 'search_book_source', '筛选$_kind'),
              controller: _query, onChanged: _search,
            ),
            actions: [
              if (!rss) readerMenuButton<String>(
                icon: const ImageIcon(AssetImage('assets/navigation/sort.png')), tooltip: context.label('sort', '排序'),
                onSelected: (key) {
                  if (key == 'reverse') {
                    _reverse = !_reverse;
                  } else {
                    _sort = key;
                  }
                  _reload();
                },
                itemBuilder: (_) => [
                  readerMenuOption(menuColor, 'reverse', context.label('sort_desc', '反序'), checked: _reverse),
                  for (final (key, label, name) in [
                    ('manual', 'sort_manual', '手动排序'), ('weight', 'sort_auto', '智能排序'),
                    ('name', 'sort_by_name', '名称排序'), ('url', 'sort_by_url', '地址排序'),
                    ('updated', 'sort_by_lastUpdateTime', '更新时间排序'),
                    ('response', 'sort_by_respondTime', '响应时间排序'), ('enabled', 'is_enabled', '是否启用'),
                  ])
                    readerMenuOption(menuColor, key, context.label(label, name), checked: key == _sort, radio: true),
                ],
              ),
              _groups(snapshot.data?['groups'] ?? const []),
              SizedBox(width: 40, child: readerMenuButton<String>(
                tooltip: context.label('more_options', '更多选项'),
                icon: Transform.translate(offset: const Offset(-2, 0), child: Icon(Icons.more_vert, color: toolbarIcon)),
                onSelected: _menu,
                itemBuilder: (_) => [
                  for (final entry in {
                    '新建': rss ? context.label('add_rss_source', '新建订阅源') : context.label('add_book_source', '新建书源'),
                    if (rss) '新建视频源': '新建视频源',
                    '文件导入': context.label('import_local', '本地导入'),
                    '网络导入': context.label('import_on_line', '网络导入'),
                    '二维码导入': context.label('import_by_qr_code', '二维码导入'),
                    if (rss) '默认规则': context.label('import_default_rule', '导入默认规则'),
                  }.entries)
                    readerMenuOption(menuColor, entry.key, entry.value, asset: entry.key == '新建' ? 'add' : 'import'),
                  if (!rss) readerMenuOption(menuColor, '按域名分组', context.label('group_sources_by_domain', '按域名分组显示'), checked: _byHost),
                  if (widget.help != null) readerMenuOption(menuColor, '帮助', context.label('help', '帮助'), asset: 'help'),
                  if (rss) for (final label in ['粘贴导入', '添加订阅', '收藏夹', '浏览记录'])
                    PopupMenuItem(value: label, child: Text(label)),
                ],
              )),
            ],
          ),
          bottomNavigationBar: snapshot.hasData ? IgnorePointer(
            ignoring: !_checking && snapshot.connectionState != ConnectionState.done,
            child: _tools(snapshot.requireData),
          ) : null,
          body: snapshot.hasError ? Center(child: Text('${snapshot.error}'))
              : !snapshot.hasData ? const Center(child: CircularProgressIndicator())
              : items.isEmpty && _filter.isNotEmpty ? Center(child: Text('暂无$_kind'))
              : SlideSelectionList(
                  rows: items, enabled: !_checking && snapshot.connectionState == ConnectionState.done,
                  isSelected: (row) => _selected.containsKey(row['key']),
                  onToggle: (changes) => setState(() => changes.forEach(_toggle)),
                  onReorderStart: (_) => _dragRows = items,
                  onReorderItem: (from, to) async {
                    if (!manual || _dragRows != items || from == to) return;
                    _dragRows = null;
                    try {
                      await db.reorderSources(rss, [for (final row in items) row['original']], from, to, reverse: _reverse);
                    } catch (error) {
                      if (context.mounted) _message(context, error);
                    }
                  },
                  itemBuilder: (context, i) {
                    final row = items[i];
                    final enabled = row['enabled'] == 1;
                    final explore = row['enabledExplore'] == 1;
                    final String? host = row['domain'];
                    final String group = row[_group] ?? '';
                    final name = group.trim().isEmpty ? row['name'] : "${row['name']} ($group)";
                    void toggle() => setState(() => _toggle(row));
                    final header = host != null && (i == 0 || items[i - 1]['domain'] != host);
                    final tile = InkWell(
                      onTap: toggle, onLongPress: manual ? null : () => _edit(row),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, header ? 4 : 16, 16, 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (header) Padding(padding: const EdgeInsets.only(bottom: 16),
                            child: Text(host, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Color(widget.colors['accent']), fontSize: 16, height: 1.375))),
                          SizedBox(height: 36, child: Row(children: [
                            Expanded(child: MergeSemantics(child: Row(children: [
                              SizedBox(width: 32, child: Checkbox(value: _selected.containsKey(row['key']),
                                  activeColor: Color(widget.colors['accent']), onChanged: (_) => toggle())),
                              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                            ]))),
                            Padding(padding: EdgeInsetsDirectional.only(start: rss ? 6 : 0, end: 6),
                              child: SizedBox(width: 48, child: Semantics(label: enabled ? '已启用' : '已停用', child: Switch(
                                value: enabled, activeThumbColor: Color(widget.colors['accent']),
                                onChanged: (value) => _batch(value ? '启用' : '禁用', [row['original']]),
                              )))),
                            SizedBox.square(dimension: 36, child: IconButton(
                              tooltip: context.label('edit', '编辑'), padding: const EdgeInsets.all(6),
                              icon: const ImageIcon(AssetImage('assets/navigation/edit.png')),
                              onPressed: () => _edit(row, action: '编辑'),
                              onLongPress: () => _edit(row),
                            )),
                            SizedBox.square(dimension: 36, child: Stack(children: [
                              Builder(builder: (anchor) => IconButton(
                                tooltip: context.label('more_menu', '更多菜单'), padding: const EdgeInsets.all(6),
                                icon: const Icon(Icons.more_vert), onPressed: () => _rowMenu(anchor, row),
                                onLongPress: () => _edit(row),
                              )),
                              if (!rss && (row['exploreUrl'] ?? '').trim().isNotEmpty)
                                Positioned(right: 0, top: 0, child: Icon(Icons.circle, size: 8,
                                  color: explore ? const Color(0xff00ff00) : const Color(0xffff0000),
                                  semanticLabel: explore ? context.label('tag_explore_enabled', '发现已启用')
                                      : context.label('tag_explore_disabled', '发现已禁用'))),
                            ])),
                          ])),
                          if (_checks.message(row) case final message?) Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(children: [
                              Expanded(child: Text(message, maxLines: 1, overflow: TextOverflow.ellipsis)),
                              if (_checks.pending(row['key']) && message != '待校验')
                                const SizedBox.square(dimension: 25, child: CircularProgressIndicator(strokeWidth: 2)),
                            ]),
                          ),
                        ]),
                      ),
                    );
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey<String>(row['key']), index: i, enabled: manual,
                      child: Column(children: [tile, const ReaderDivider()]),
                    );
                  },
                ),
        );
        return PopScope(
          canPop: rss || _filter.isEmpty,
          onPopInvokedWithResult: (popped, _) {
            if (popped || rss || _filter.isEmpty) return;
            _query.clear();
            _search('');
          },
          child: page,
        );
      },
    );
  }
}

class OnlineSearch extends StatefulWidget {
  const OnlineSearch({
    super.key,
    required this.library,
    required this.read,
    this.colors,
    this.manageSources,
    this.openBook,
    this.setPrecision,
    this.scope = const SearchScope(),
    this.saveScope,
    this.cover,
    this.source,
    this.path,
    this.title,
    this.term = '',
  });
  final Library library;
  final Future<void> Function(String) read;
  final Map? colors;
  final VoidCallback? manageSources;
  final OpenOnlineBook? openBook;
  final Future<void> Function(bool)? setPrecision;
  final SearchScope scope;
  final Future<void> Function(SearchScope)? saveScope;
  final Widget Function(Map)? cover;
  final Map? source;
  final String? path, title;
  final String term;
  @override
  State<OnlineSearch> createState() => _OnlineSearchState();
}

class _OnlineSearchState extends State<OnlineSearch> with WidgetsBindingObserver {
  List<List<int>> _groups = [];
  Set<String> _shelf = const {};

  Future<void> _refreshKeys() async {
    if (widget.openBook == null) return;
    final keys = await widget.library.searchKeys();
    if (mounted) setState(() => _shelf = keys);
  }
  bool get _grouped => widget.source == null;
  final _items = <(Map, Map)>[];
  final _errors = <String>[];
  final _seen = <(String, String)>{};
  final _scroll = ScrollController();
  final _requests = SourceRequestGroup();
  final _sourceOrder = <String>[];
  Completer<void>? _resume;
  bool _foreground = true, _visible = true;
  bool get _paused => !_foreground || !_visible || _choosing;
  bool _loading = false, _more = false;
  int _request = 0, _page = 0;
  late SearchScope _scope = widget.scope;
  final _focus = FocusNode();
  late final _query = TextEditingController(text: widget.term);
  bool get _showSuggestions => _grouped && widget.colors != null &&
      (_page == 0 || (_focus.hasFocus && !_loading));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    _scroll.dispose();
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  int _cancel() {
    _request++;
    _requests.cancel();
    _resume?.complete();
    _resume = null;
    return _request;
  }

  void _continueSearch() {
    if (_paused) return;
    _resume?.complete();
    _resume = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _continueSearch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _continueSearch();
  }

  void _scrollToEnd() {
    if (!_scroll.hasClients || _showSuggestions || _paused || _loading || !_more || _groups.isEmpty) return;
    final position = _scroll.position;
    if (position.extentAfter == 0 && (!_grouped || position.pixels > 0)) _search(_term, more: true);
  }

  Future<List<Map>> _load(Map source) => _requests.run(
    () => onlineResults(source, widget.path ?? source['searchUrl'], key: _term, page: _page, explore: !_grouped),
    timeout: const Duration(seconds: 30),
  );

  Future<void> _setScope(SearchScope scope) async {
    setState(() => _scope = scope);
    await widget.saveScope?.call(scope);
  }

  Future<void> _chooseScope() async {
    try {
      final sources = await widget.library.allSources(false);
      if (!mounted) return;
      final size = MediaQuery.sizeOf(context);
      final scope = await showDialog<SearchScope>(
        context: context,
        barrierColor: const Color(0x99000000),
        builder: (route) => Dialog(
          insetPadding: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(),
          child: SizedBox(
            width: size.width * .9,
            height: size.height * .8,
            child: SearchScopePanel(
              scope: _scope,
              sources: sources.where(const SearchScope().accepts).toList(),
              finish: (value) => Navigator.pop(route, value),
            ),
          ),
        ),
      );
      if (!mounted || scope == null) return;
      await _setScope(scope);
      if (mounted && _page > 0 && !_showSuggestions) await _search(_query.text);
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  late String _term = widget.term;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_scrollToEnd);
    if (_grouped) {
      _focus.addListener(() {
        if (mounted) setState(() {});
      });
      if (_term.trim().isEmpty) _focus.requestFocus();
    }
    if (widget.source != null || _term.isNotEmpty) _search(_term);
  }

  Future<void> _search(String term, {bool more = false}) async {
    if (_grouped) {
      if (term.trim().isEmpty) {
        _edit(term);
        return;
      }
      _focus.unfocus();
    }
    final request = _cancel();
    if (!more && _scroll.hasClients) {
      _more = false;
      _scroll.jumpTo(0);
    }
    setState(() {
      _loading = true;
      _term = term.trim();
      _more = false;
      _errors.clear();
      if (!more) {
        _groups = [];
        _items.clear();
        _seen.clear();
        _page = 1;
      } else {
        _page++;
      }
    });
    var scopeName = '';
    try {
      if (widget.source == null && _term.isEmpty) return;
      if (!more && _term.isNotEmpty) await widget.library.saveQuery(_term);
      if (!mounted || request != _request) return;
      final rows = widget.source == null ? await widget.library.allSources(false) : [widget.source!];
      if (!mounted || request != _request) return;
      if (widget.source == null && !more) {
        final available = _scope.available(rows);
        if (available != _scope) await _setScope(available);
        if (!mounted || request != _request) return;
      }
      final available = {
        for (final row in rows)
          if (!_grouped || _scope.accepts(row)) row['bookSourceUrl'] as String: row,
      };
      if (!more) {
        _sourceOrder..clear()..addAll(available.keys);
      }
      final sources = [for (final key in _sourceOrder) ?available[key]];
      if (sources.isEmpty) throw const FormatException('请先导入并启用带搜索规则的书源');
      if (!more) await _refreshKeys();
      if (!mounted || request != _request) return;
      scopeName = _scope.url != null ? sources.first['bookSourceName'] : _scope.groups.join('、');
      final precise = _grouped && widget.library.precisionSearch;
      var cursor = 0;
      Future<void>? publishing;
      Future<void> publish() async {
        try {
          int count;
          do {
            count = _items.length;
            final groups = await searchGroups(_term, precise, [
              for (final (_, row) in _items) [row['name'], row['author'] ?? '', row['origin']],
            ]);
            if (!mounted || request != _request) return;
            setState(() => _groups = groups);
          } while (_items.length != count);
        } finally {
          publishing = null;
        }
      }

      Future<void> worker() async {
        while (mounted && request == _request && cursor < sources.length) {
          if (_paused) {
            await (_resume ??= Completer<void>()).future;
            continue;
          }
          var source = sources[cursor++];
          try {
            source = await widget.library.runtimeSource(source);
            if (!mounted || request != _request) return;
            final started = DateTime.now().millisecondsSinceEpoch;
            final rows = await _load(source);
            if (!mounted || request != _request) return;
            if (precise) {
              rows.removeWhere((row) => !row['name'].contains(_term) && !(row['author'] ?? '').contains(_term));
            }
            if (rows.isEmpty) continue;
            await widget.library.cacheSearch(source, started, rows, explore: !_grouped);
            if (!mounted || request != _request) return;
            final before = _items.length;
            for (final row in rows) {
              if (_seen.add((row['origin'], row['bookUrl']))) _items.add((source, row));
            }
            final count = _items.length;
            if (count == before) continue;
            _more = true;
            if (_grouped) {
              await (publishing ??= publish());
            } else {
              setState(() => _groups = List.generate(count, (i) => [i]));
            }
          } catch (error, stack) {
            if (!mounted || request != _request) return;
            if (diagnostics.debug) diagnostics.record('书源搜索', error, stack);
            _errors.add("${source['bookSourceName']}  $error");
          }
        }
      }

      final workers = widget.library.sourceWorkers(sources.length);
      await Future.wait(List.generate(workers, (_) => worker()));
    } catch (error) {
      if (mounted && request == _request) _errors.add('$error');
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          if (!_grouped && _errors.isNotEmpty) _page--;
        });
        if (!_grouped && _more) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
      }
    }
    if (!mounted || request != _request || more || !_grouped || _groups.isNotEmpty || _errors.isNotEmpty ||
        (_scope.url == null && _scope.groups.isEmpty)) {
      return;
    }
    final precise = widget.library.precisionSearch && widget.setPrecision != null;
    final retry = await _confirm(
      '搜索结果为空', '$scopeName分组搜索结果为空，是否${precise ? '关闭精准搜索' : '切换到全部分组'}？',
    );
    if (retry != true || !mounted || request != _request) return;
    if (precise) {
      await widget.setPrecision!(false);
    } else {
      await _setScope(const SearchScope());
    }
    if (mounted && request == _request) await _search(_term);
  }

  bool _choosing = false;

  Future<void> _openResult(List<int> group) async {
    final open = widget.openBook;
    if (open != null) {
      if (_choosing) return;
      setState(() => _choosing = true);
      try {
        await open([for (final i in group) _items[i]]);
        if (mounted) await _refreshKeys();
      } catch (error) {
        if (mounted) _message(context, error);
      } finally {
        if (mounted) {
          setState(() => _choosing = false);
          _continueSearch();
        }
      }
      return;
    }
    if (group.length == 1) {
      final (source, row) = _items[group.first];
      return _details(source, row);
    }
    final choices = [for (final i in group) _items[i]];
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListView.builder(
        shrinkWrap: true,
        itemCount: choices.length,
        itemBuilder: (_, i) {
          final row = choices[i].$2;
          return ListTile(
            title: Text(row['originName']),
            subtitle: Text(row['latestChapterTitle'] ?? ''),
            onTap: () => Navigator.pop(sheet, i),
          );
        },
      )),
    );
    if (mounted && selected != null) await _details(choices[selected].$1, choices[selected].$2);
  }

  Future<void> _details(Map source, Map row) async {
    try {
      final saved = await widget.library.book(row['bookUrl']);
      if (!mounted) return;
      if (saved != null) return await widget.read(row['bookUrl']);
      final book = await previewOnlineBook(context, source, row, '加入书架并阅读');
      if (book == null || !mounted) return;
      final entries = await shelfDirectory(source, book);
      if (!mounted) return;
      await widget.library.onlineBook(book, entries, source['lastUpdateTime']);
      if (mounted) await widget.read(book['bookUrl']);
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  void _edit(String text) {
    _cancel();
    setState(() {
      _loading = false;
      _more = false;
      _page = 0;
      _errors.clear();
      _groups = [];
      _items.clear();
      _seen.clear();
    });
  }

  Future<void> _historyTap(String word) async {
    final request = _cancel();
    try {
      final submit = _query.text == word || await widget.library.named(word) == null;
      if (!mounted || request != _request) return;
      _query.value = TextEditingValue(text: word, selection: TextSelection.collapsed(offset: word.length));
      if (submit) {
        await _search(word);
      } else {
        _edit(word);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<void> _removeHistory(Map row) async {
    try {
      await widget.library.deleteHistory(row);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<bool?> _confirm(String title, String message) => readerDialog<bool>(
    context: context,
    builder: (dialog) {
      final actions = [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.label('no', '否'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('yes', '是'))),
      ];
      return widget.colors == null
          ? AlertDialog(title: Text(title), content: Text(message), actions: actions)
          : readerAlert(widget.colors!, title, Text(message), actions);
    },
  );

  Future<void> _clearHistory() async {
    final clear = await _confirm(
      context.label('draw', '提醒'), context.label('sure_clear_search_history', '是否确认清除所有搜索历史记录'),
    );
    if (!mounted || clear != true) return;
    try {
      await widget.library.clearHistory();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Widget _suggestions(Map colors) {
    final query = _query.text.trim();
    return FutureBuilder(
      key: ValueKey(query),
      future: Future.wait([
        if (query.isNotEmpty) widget.library.search(query),
        widget.library.history(query: query, recent: true),
      ]),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
        final rows = snapshot.data;
        if (rows == null) return const SizedBox.shrink();
        return SearchSuggestions(
          config: {...colors, 'labels': {
            'shelf': context.label('bookshelf', '书架'),
            'history': context.label('searchHistory', '搜索历史'),
            'clear': context.label('clear', '清除'),
          }},
          books: query.isEmpty ? const [] : rows.first,
          history: [for (final row in rows.last) row['word']],
          open: (book) => widget.read(book['bookUrl']),
          remove: (word) => _removeHistory(rows.last.firstWhere((row) => row['word'] == word)),
          search: _historyTap, clear: _clearHistory,
        );
      },
    );
  }

  Future<void> _menu() async {
    try {
      final rows = (await widget.library.allSources(false)).where(const SearchScope().accepts);
      if (!mounted) return;
      final groups = orderedSourceGroups(rows).toSet();
      final single = _scope.url == null ? null :
          rows.where((row) => row['bookSourceUrl'] == _scope.url).firstOrNull;
      final selected = _scope.groups.where(groups.contains).toList();
      PopupMenuItem<(String, String?)> item(String key, String title, {bool? checked, bool radio = false, String? group}) =>
          readerMenuOption(Color(widget.colors!['text']), (key, group), title, checked: checked, radio: radio);
      final size = MediaQuery.sizeOf(context);
      final action = await readerToolbarMenu<(String, String?)>(
        context: context, requestFocus: false,
        anchor: Offset(size.width, MediaQuery.paddingOf(context).top + kToolbarHeight / 2),
        items: [
          item('precision', context.label('precision_search', '精准搜索'), checked: widget.library.precisionSearch),
          item('manage', context.label('book_source_manage', '书源管理')),
          item('scope', context.label('groups_or_source', '多分组/书源')),
          if (single != null) item('all', single['bookSourceName'], checked: true),
          for (final name in selected) item('remove', name, checked: true, group: name),
          item('all', context.label('all_source', '全部书源'),
              checked: selected.isEmpty && single == null, radio: true),
          for (final name in groups.difference(selected.toSet())) item('group', name, checked: false, radio: true, group: name),
          item('log', context.label('log', '日志')),
        ],
      );
      if (action == null || !mounted) return;
      switch (action.$1) {
        case 'precision':
          final request = _request;
          await widget.setPrecision!(!widget.library.precisionSearch);
          if (mounted && request == _request && _query.text.trim().isNotEmpty) await _search(_query.text);
        case 'manage':
          widget.manageSources!();
        case 'scope':
          await _chooseScope();
        case 'log':
          await _push(context, DiagnosticLog(crash: false, log: diagnostics));
        default:
          await _setScope(SearchScope(groups: switch (action.$1) {
            'remove' => (selected..remove(action.$2)),
            'group' => [action.$2!],
            _ => const [],
          }));
          if (mounted && _page > 0 && !_showSuggestions) await _search(_term);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Widget _exploreFooter() {
    final failed = _errors.isNotEmpty;
    final text = failed ? context.label('error_load_msg', '加载失败\n%s').replaceFirst('%s', context.label('details', '点击查看详情'))
        : _more ? ''
        : _groups.isEmpty ? context.label('empty', '空') : context.label('bottom_line', '我是有底线的');
    final colors = widget.colors;
    return ExploreFooter(
      loading: _loading, text: text,
      accent: colors?['accent'] == null ? Theme.of(context).colorScheme.primary : Color(colors!['accent']),
      secondary: colors == null ? Theme.of(context).colorScheme.onSurfaceVariant : bookSecondary(colors),
      onTap: () async {
        if (failed) {
          final retry = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(context.label('error', '错误')),
              content: SingleChildScrollView(child: SelectableText(_errors.join('\n'))),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('retry', '重试'))),
              ],
            ),
          );
          if (!mounted || retry != true) return;
        }
        if (!_loading) await _search(_term, more: true);
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_focus.hasFocus,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _focus.unfocus();
    },
    child: _pageView(context),
  );

  Widget _pageView(BuildContext context) => Scaffold(
    backgroundColor: widget.colors == null ? null : Color(widget.colors!['background']),
    floatingActionButton: !_grouped || _showSuggestions || (!_loading && !_more) ? null : FloatingActionButton(
      mini: true, tooltip: _loading ? context.label('stop', '停止') : context.label('next_page', '下一页'),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: widget.colors?['accent'] == null ? null : Color(widget.colors!['accent']),
      onPressed: !_loading ? () => _search(_term, more: true) : () => setState(() {
        _cancel();
        _loading = false;
        _more = false;
      }),
      child: Icon(_loading ? Icons.stop : Icons.play_arrow),
    ),
    appBar: AppBar(
      titleSpacing: _grouped ? 0 : null,
      iconTheme: _grouped && widget.colors != null ? IconThemeData(
        color: readerBrightness(Color(widget.colors!['primary'])) == Brightness.dark ? Colors.white70 : Colors.black54,
      ) : null,
      title: _grouped && widget.colors != null
          ? ReaderSearchField(
              config: {...widget.colors!, 'labels': {
                'clear': context.label('clear', '清除'),
                if (_focus.hasFocus) 'search': context.label('search', '搜索'),
              }},
              hint: context.label('search_book_key', '搜索书名、作者'),
              controller: _query, focusNode: _focus, onChanged: _edit, onSubmitted: _search,
            )
          : widget.source == null
          ? TextFormField(
              controller: _query, focusNode: _focus,
              decoration: const InputDecoration(hintText: '搜索网络书籍'),
              textInputAction: TextInputAction.search,
              onChanged: _edit,
              onFieldSubmitted: _search,
            )
          : Text(widget.title?.isNotEmpty == true ? widget.title! : widget.source!['bookSourceName']),
      actions: [
        if (_grouped && widget.colors != null)
          SizedBox(width: 40, child: IconButton(tooltip: context.label('more_options', '更多选项'),
              onPressed: _menu, icon: const Icon(Icons.more_vert)))
        else if (widget.source == null)
          IconButton(
            tooltip: '搜索范围',
            onPressed: _chooseScope,
            icon: Icon(
              _scope.url != null || _scope.groups.isNotEmpty ? Icons.filter_alt : Icons.filter_alt_outlined,
            ),
          ),
      ],
    ),
    body: Stack(fit: StackFit.expand, children: [
      // Keep the results and scroll position while the input help covers them.
      Offstage(offstage: _showSuggestions, child: _resultsView(context)),
      if (_showSuggestions) _suggestions(widget.colors!),
    ]),
  );

  Widget _resultsView(BuildContext context) => Column(
      children: [
        if ((_grouped && _loading) || _choosing) const LinearProgressIndicator(minHeight: 2),
        if (_grouped && !_loading && _errors.isNotEmpty)
          ListTile(
            title: Text('${_errors.length} 个来源读取失败'),
            subtitle: Text(_errors.first, maxLines: 2),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  AlertDialog(content: SingleChildScrollView(child: SelectableText(_errors.join('\n')))),
            ),
          ),
        if (_grouped && _groups.isEmpty && !_loading && _errors.isEmpty)
          Expanded(child: Center(child: Text(_page == 0 ? '请输入书名或作者' : '暂无结果')))
        else
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              itemCount: _groups.length + (_grouped ? 0 : 1),
              itemBuilder: (context, i) {
                if (i == _groups.length) return _exploreFooter();
                final group = _groups[i];
                final (_, row) = _items[group.first];
                if (widget.colors != null && widget.cover != null) {
                  final String author = row['author'] ?? '';
                  final String latest = row['latestChapterTitle'] ?? '';
                  final String intro = (row['intro'] ?? '').trim();
                  final key = author.isEmpty ? row['name'] : "${row['name']}-$author";
                  final result = Semantics(label: row['originName'], child: SearchResultTile(
                    config: widget.colors!, cover: widget.cover!(row),
                    book: {
                      'name': row['name'],
                      'by': context.label('author_show', '作者：%s').replaceFirst('%s', author),
                      'kinds': bookKinds(row),
                      'latest': latest.isEmpty ? '' : context.label('lasted_show', '最新：%s').replaceFirst('%s', latest),
                      'intro': intro.isEmpty ? context.label('intro_show_null', '简介：暂无简介')
                          : context.label('intro_show', '简介：%s').replaceFirst('%s', intro),
                      if (_grouped) 'count': group.length,
                      'inShelf': _shelf.contains(key) || _shelf.contains(row['bookUrl']),
                    },
                    onTap: () => _openResult(group),
                  ));
                  return _grouped ? result : Column(children: [result, const ReaderDivider()]);
                }
                return ListTile(
                  title: Text(row['name']),
                  subtitle: Text("${row['author']}  ${row['originName']}\n${row['latestChapterTitle']}"),
                  trailing: group.length == 1 ? null : Text('${group.length} 个来源'),
                  onTap: () => _openResult(group),
                );
              },
            ),
          ),
      ],
  );
}

class _FeedIcon extends StatefulWidget {
  const _FeedIcon({super.key, required this.db, required this.row});
  final Library db;
  final Map row;
  @override
  State<_FeedIcon> createState() => _FeedIconState();
}

class _FeedIconState extends State<_FeedIcon> {
  late final _image = _load();
  VoidCallback? _cancel;
  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  Future<Uint8List?> _load() async {
    if (widget.row['icon'] == null) return null;
    final source = await widget.db.source(true, widget.row['key']);
    final url = source['sourceIcon'];
    if (!mounted || url is! String || url.trim().isEmpty) return null;
    if (url == 'https://farfarfun-read.github.io/funread-cache/dist/assets/logo.svg') {
      return (await rootBundle.load('assets/navigation/source_center.png')).buffer.asUint8List();
    }
    return rssImage(url, rssWebSource(source), cancel: (cancel) => _cancel = cancel);
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset('assets/image_rss.jpg', fit: BoxFit.cover, excludeFromSemantics: true);
    return FutureBuilder<Uint8List?>(
      future: _image,
      builder: (_, result) => result.hasData
          ? Image.memory(result.requireData!, cacheWidth: 150, fit: BoxFit.cover,
              excludeFromSemantics: true, errorBuilder: (_, _, _) => fallback)
          : fallback,
    );
  }
}

class _FeedImage extends StatefulWidget {
  _FeedImage(this.source, this.link, this.style) : super(key: ValueKey(link));
  final Map source;
  final String? link;
  final int style;

  @override
  State<_FeedImage> createState() => _FeedImageState();
}

class _FeedImageState extends State<_FeedImage> {
  void Function()? _cancel;
  late final _bytes = widget.link == null ? null : rssImage(widget.link!, widget.source, cancel: (cancel) => _cancel = cancel);

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, result) {
      final grid = widget.style == 2, compact = !grid && widget.style != 1;
      Widget placeholder() => grid
          ? Image.asset('assets/image_rss_article.jpg', height: 272, fit: BoxFit.cover, excludeFromSemantics: true)
          : const SizedBox.shrink();
      if (!result.hasData) return placeholder();
      return Padding(
        padding: EdgeInsets.only(left: compact ? 16 : 0, bottom: widget.style == 1 ? 12 : 0),
        child: Image.memory(result.requireData, cacheWidth: 720, fit: BoxFit.cover,
            width: compact ? 94 : null, height: compact ? 68 : grid ? 272 : 208,
            excludeFromSemantics: true, errorBuilder: (_, _, _) => placeholder()),
      );
    },
  );
}

Future<void> _editRssFavorite(BuildContext context, Library db, Map row, [Map? colors]) {
  final theme = Theme.of(context);
  final palette = colors ?? {
    'background': theme.colorScheme.surface.toARGB32(),
    'primary': theme.primaryColor.toARGB32(),
    'accent': theme.colorScheme.primary.toARGB32(),
    'text': theme.colorScheme.onSurface.toARGB32(),
  };
  return showDialog<void>(
    context: context,
    builder: (dialog) => ReaderForm.favorite(
      config: {
        ...palette, 'card': palette['background'], 'group': row['group'], 'title': row['title'],
        'labels': {
          'favorite': context.label('favorite', '收藏'), 'title': context.label('title', '标题'),
          'groupName': context.label('group_name', '分组'), 'delete': context.label('delete', '删除'),
          'cancel': context.label('cancel', '取消'), 'ok': context.label('ok', '确定'),
        },
      },
      submit: (action, data) async {
        if (action == 'save') {
          final next = favoriteEdit(row, Map<String, String>.from(data));
          await db.editFavorite(row, next['title'], next['group']);
        } else if (action == 'delete') {
          await db.removeFavorite(row);
        }
        if (dialog.mounted) Navigator.pop(dialog);
      },
    ),
  );
}

Future<void> _checkRssSource(Library db, Map source) async {
  final row = await db.source(true, source['sourceUrl']);
  if (row['enabled'] != 1 || row['lastUpdateTime'] != source['lastUpdateTime'] ||
      (source[#variable] ?? '') != await db.sourceVariable(source['sourceUrl'])) {
    throw const FormatException('订阅源已变更，请重新打开');
  }
}

class _FeedChannels extends StatefulWidget {
  const _FeedChannels({required this.db, required this.source, required this.tabs,
    required this.colors, required this.onImport, required this.cache});
  final Library db;
  final RssCategoriesCache cache;
  final Map source, colors;
  final Map<String, String> tabs;
  final Future<void> Function(String) onImport;
  @override
  State<_FeedChannels> createState() => _FeedChannelsState();
}

class _FeedChannelsState extends State<_FeedChannels> {
  late Map _source = widget.source;
  late Map<String, String> _tabs = widget.tabs;
  late List<GlobalKey<_ArticlesState>> _keys = _makeKeys();
  late final StreamSubscription<Set<String>> _changes;
  int _index = 0;
  bool _busy = false, _cleared = false;
  VoidCallback? _cancelCategories;
  int get _style => _source['articleStyle'] ?? 0;
  String get _origin => _source['sourceUrl'];
  List<GlobalKey<_ArticlesState>> _makeKeys() => [for (final _ in _tabs.keys) GlobalKey<_ArticlesState>()];

  @override
  void initState() {
    super.initState();
    _changes = widget.db.changes.listen((tables) {
      if (!mounted || !(tables.contains('rssReadRecords') || tables.contains('rssArticles'))) return;
      for (final key in _keys) {
        key.currentState?._load();
      }
    });
  }

  @override
  void dispose() {
    _cancelCategories?.call();
    _changes.cancel();
    super.dispose();
  }

  void _reset(Map source, Map<String, String> tabs, String current, {bool cleared = false}) {
    setState(() {
      _source = source;
      _tabs = tabs;
      _keys = _makeKeys();
      final index = tabs.keys.toList().indexOf(current);
      _index = index < 0 ? 0 : index;
      _cleared = cleared;
    });
  }

  Future<void> _action(String action, int index) async {
    if (_busy) return;
    setState(() => _busy = true);
    final current = _tabs.keys.elementAt(index);
    try {
      if (action == '浏览记录') return await _showFeedArchive(context, widget.db, widget.onImport);
      if (action == '切换布局') {
        final style = _style;
        await widget.db.articleSettings(_source, style);
        if (mounted) setState(() => _source = {..._source, 'articleStyle': style == 0 ? 1 : style == 1 ? 2 : 0});
        return;
      }
      if (action == '清空文章缓存') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('清空该订阅源所有分类的文章缓存？'),
            content: const Text('保留收藏夹和浏览记录。下拉可重新获取文章。'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('清空')),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        for (final key in _keys) {
          key.currentState?._cancel();
        }
        await widget.db.articleSettings(_source, _style, clear: true);
        if (mounted) _reset(_source, _tabs, current, cleared: true);
        return;
      }
      if (action == '登录') {
        await showSourceLogin(context, _source);
      } else if (action == '设置源变量') {
        if (!await editSourceVariable(context, widget.colors, widget.db, _source)) return;
      } else if (action == '编辑订阅源') {
        final row = await widget.db.source(true, _origin);
        if (!mounted) return;
        await editLibrarySource(context, widget.db, true, row: row);
      }
      if (!mounted) return;
      Map row;
      try {
        row = await widget.db.source(true, _origin);
      } on FormatException {
        if (mounted) Navigator.pop(context);
        return;
      }
      if (!mounted) return;
      if (singleRss(row) || row['enabled'] != 1) return Navigator.pop(context);
      if (action == '编辑订阅源' && row['lastUpdateTime'] == _source['lastUpdateTime']) return;
      final source = await widget.db.runtimeSource(row);
      final tabs = await cancellableSourceRequest(() => widget.cache.load(source, refresh: true), (cancel) {
        if (!mounted) return cancel();
        _cancelCategories = cancel;
      });
      if (!mounted) return;
      await _checkRssSource(widget.db, source);
      if (mounted) _reset(source, tabs, current);
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      _cancelCategories = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    key: ObjectKey(_keys),
    length: _tabs.length,
    initialIndex: _index,
    child: Builder(builder: (context) {
      final controller = DefaultTabController.of(context);
      return Scaffold(
        appBar: AppBar(
          title: Text(_source['sourceName']),
          bottom: _tabs.length < 2 ? null : TabBar(
            isScrollable: true, tabs: [for (final name in _tabs.keys) Tab(text: name)],
          ),
          actions: [
            IconButton(tooltip: '刷新', onPressed: _busy ? null
                : () => _keys[controller.index].currentState?._load(refresh: true), icon: const Icon(Icons.refresh)),
            PopupMenuButton<String>(
              enabled: !_busy,
              tooltip: context.label('more_options', '更多选项'),
              onSelected: (action) => _action(action, controller.index),
              itemBuilder: (_) => [
                for (final (action, key) in [
                  if ((_source['loginUrl'] ?? '').trim().isNotEmpty) ('登录', 'login'),
                  ('刷新分类', 'refresh_sort'), ('设置源变量', 'set_source_variable'), ('编辑订阅源', 'edit_source'),
                  ('切换布局', 'switchLayout'), ('浏览记录', 'read_record'), ('清空文章缓存', 'clear'),
                ])
                  PopupMenuItem(value: action, child: Text(context.label(key, action))),
              ],
            ),
          ],
        ),
        body: Column(children: [
          if (_busy && ModalRoute.of(context)?.isCurrent == true) const LinearProgressIndicator(),
          Expanded(child: TabBarView(children: [
            for (final (i, entry) in _tabs.entries.indexed)
              _Articles(key: _keys[i], db: widget.db, source: _source, category: entry.key, path: entry.value,
                  cleared: _cleared, onImport: widget.onImport),
          ])),
        ]),
      );
    }),
  );
}

class _Articles extends StatefulWidget {
  const _Articles({super.key, required this.db, required this.source, required this.category, required this.path,
    required this.cleared, required this.onImport});
  final bool cleared;
  final Future<void> Function(String) onImport;
  final Library db;
  final Map source;
  final String category, path;
  @override
  State<_Articles> createState() => _ArticlesState();
}

class _ArticlesState extends State<_Articles> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  int get _style => widget.source['articleStyle'] ?? 0;
  int _request = 0;
  VoidCallback? _cancelRequest;
  bool _opening = false;
  String get origin => widget.source['sourceUrl'];
  List<Map> _rows = [];
  String? _error;
  bool _loading = false;
  final _pages = <String>[];
  String? _next;
  int? _after;
  bool _retryMore = false;

  @override
  void initState() {
    super.initState();
    _load(refresh: !widget.cleared);
  }

  void _cancel() {
    _request++;
    _cancelRequest?.call();
    _cancelRequest = null;
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _request++;
    _cancelRequest?.call();
    super.dispose();
  }

  Future<void> _load({bool refresh = false, bool more = false}) async {
    if (_loading) return;
    if (more && (_next == null || _after == null)) return;
    final request = ++_request;
    bool active() => mounted && request == _request;
    if (refresh || more) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      if (!more) {
        final cached = await widget.db.articles(origin, widget.category);
        if (!active()) return;
        setState(() => _rows = cached);
        if (!refresh) return;
      }
      await _checkRssSource(widget.db, widget.source);
      if (!active()) return;
      final page = await cancellableSourceRequest(() => subscriptionPage(
        widget.source,
        widget.category,
        more ? _next! : widget.path,
        previous: more ? _pages : const [],
      ), (cancel) {
        if (!active()) return cancel();
        _cancelRequest = cancel;
      });
      if (!active()) return;
      final cursor = await widget.db.saveArticles(
        widget.source,
        widget.category,
        page.items,
        paged: (widget.source['ruleNextPage'] ?? '').trim().isNotEmpty,
        after: more ? _after : null,
        next: page.next,
      );
      if (!active()) return;
      if (!more) _pages.clear();
      _pages.add(page.url);
      _after = cursor.first;
      _next = cursor.last;
      final items = await widget.db.articles(origin, widget.category);
      if (active()) setState(() => _rows = items);
    } catch (error) {
      if (active()) {
        setState(() {
          _error = '$error';
          _retryMore = more;
        });
      }
    } finally {
      if (active() && _loading) {
        _cancelRequest = null;
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _article(Map item) async {
    if (_opening) return;
    _opening = true;
    try {
      final row = await widget.db.article(origin, item['link']);
      if (row == null) throw const FormatException('文章已变更');
      if (!mounted) return;
      await openWeb(context, widget.db, row['title'], row['link'], article: row, source: widget.source,
          onImport: widget.onImport);
      if (mounted) await _load();
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      _opening = false;
    }
  }

  bool _scroll(ScrollUpdateNotification event) {
    if (event.depth == 0 && (event.scrollDelta ?? 0) > 0 && event.metrics.extentAfter <= 64 &&
        _next != null && !_loading && _error == null) {
      _load(more: true);
    }
    return false;
  }

  Widget _item(BuildContext context, int index) {
    if (index == _rows.length) {
      return TextButton(onPressed: () => _load(more: true), child: const Text('下一页'));
    }
    final row = _rows[index];
    final grid = _style == 2, compact = !grid && _style != 1;
    final image = _FeedImage(widget.source, row['image'], _style);
    final title = Text(row['title'], maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(
      color: row['read'] == true ? Theme.of(context).hintColor : null,
      fontSize: compact ? 16 : grid ? 13 : 15, height: 1.3,
      fontWeight: grid ? FontWeight.normal : FontWeight.bold,
    ));
    final date = Text(row['date'], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(
      color: Theme.of(context).textTheme.bodySmall?.color,
      fontSize: compact ? 12 : 11, height: 1.3,
      fontStyle: compact ? FontStyle.italic : FontStyle.normal,
    ));
    return InkWell(
      onTap: () => _article(row),
      child: compact
          ? Padding(padding: const EdgeInsets.all(16), child: Row(children: [
              Expanded(child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 68),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [title, date]),
              )),
              image,
            ]))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: grid ? const EdgeInsets.fromLTRB(4, 8, 4, 8) : const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  image,
                  if (grid) const SizedBox(height: 10),
                  title,
                  SizedBox(height: grid ? 8 : 10),
                  date,
                ]),
              ),
              if (!grid) SizedBox(height: 8, child: ColoredBox(color: Theme.of(context).dividerColor)),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scaler = MediaQuery.textScalerOf(context);
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _scroll,
      child: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            ListTile(
              title: Text(_error!),
              trailing: const Icon(Icons.refresh),
              onTap: () => _load(refresh: !_retryMore, more: _retryMore),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(refresh: true),
              child: _rows.isEmpty
                  ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                      if (!_loading && _error == null) const Center(child: Text('暂无文章')),
                    ])
                  : _style == 2
                  ? GridView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.symmetric(horizontal: 8 / MediaQuery.devicePixelRatioOf(context)),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisExtent: 310 + (2 * scaler.scale(13) + scaler.scale(11)) * 1.3,
                      ),
                      itemCount: _rows.length + (_next == null || _loading ? 0 : 1),
                      itemBuilder: _item,
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _rows.length + (_next == null || _loading ? 0 : 1),
                      itemBuilder: _item,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showFeedArchive(BuildContext context, Library db, Future<void> Function(String) onImport) =>
    showDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(dialog).width * .05, vertical: 24),
        constraints: const BoxConstraints(),
        child: _FeedArchive(db: db, onImport: onImport),
      ),
    );

class _FeedArchive extends StatefulWidget {
  const _FeedArchive({required this.db, required this.onImport});
  final Future<void> Function(String) onImport;
  final Library db;
  @override
  State<_FeedArchive> createState() => _FeedArchiveState();
}

class _FeedArchiveState extends State<_FeedArchive> {
  late Future<List<Map>> _rows = _load();
  bool _opening = false;

  Future<List<Map>> _load() => widget.db.rssHistory();

  Future<void> _open(Map row) async {
    if (_opening) return;
    _opening = true;
    try {
      final String link = row['record'] ?? row['link'];
      final article = await widget.db.historyArticle(link);
      if (!mounted) return;
      await openWeb(context, widget.db, row['title'] ?? link, link, article: article, onImport: widget.onImport);
      if (mounted) {
        setState(() {
          _rows = _load();
        });
      }
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      _opening = false;
    }
  }

  Future<void> _clear(int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('draw', '提醒')),
        content: Text("${context.label('sure_del', '是否确认删除？')}\n$count ${context.label('read_record', '浏览记录')}"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.db.clearRssHistory();
      if (mounted) {
        setState(() {
          _rows = _load();
        });
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map>>(
    future: _rows,
    builder: (context, snapshot) {
      final rows = snapshot.data ?? const <Map>[];
      final palette = Theme.of(context).colorScheme;
      final line = (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble();
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: kToolbarHeight, child: AppBar(
          primary: false,
          automaticallyImplyLeading: false,
          title: Text(context.label('read_record', '浏览记录')),
          actions: [TextButton(
            onPressed: rows.isEmpty ? null : () => _clear(rows.length),
            child: Text(context.label('clear', '清空'), style: TextStyle(
              color: Theme.of(context).appBarTheme.foregroundColor ?? palette.onSurface,
            )),
          )],
        )),
        if (snapshot.hasError)
          Padding(padding: const EdgeInsets.all(16), child: Text('${snapshot.error}'))
        else if (!snapshot.hasData)
          const LinearProgressIndicator()
        else if (rows.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('暂无记录'))
        else
          Flexible(child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemExtent: 2 * line + 12,
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              final String record = row['record'];
              return InkWell(
                onTap: () => _open(row),
                child: Padding(padding: const EdgeInsets.all(6), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (text, link) in [(row['title'] as String? ?? record, false), (record, true)])
                      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Text(
                        text, maxLines: 1, style: TextStyle(fontSize: 14, height: 1.35,
                          color: link ? palette.primary : palette.onSurfaceVariant,
                          decoration: link ? TextDecoration.underline : null),
                      )),
                  ],
                )),
              );
            },
          )),
      ]);
    },
  );
}

bool sourceImportLink(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && uri.scheme == 'funread' && uri.userInfo.isEmpty &&
      {'import', 'source', 'booksource', 'rsssource'}.contains(uri.host) &&
      {'bookSource', 'rssSource'}.contains(importRoute(uri));
}

// Legacy links in RSS articles and source import inputs go through
// the same source-only confirmation flow as the current app scheme.
String? sourceImportAddress(String value) {
  try {
    final uri = Uri.parse(value);
    if (!{'funread', 'legado', 'yuedu'}.contains(uri.scheme) || uri.hasPort) return null;
    final normalized = uri.replace(scheme: 'funread').toString();
    if (!sourceImportLink(normalized)) return null;
    final targets = uri.queryParametersAll['src'];
    if (targets == null || targets.length != 1) return null;
    final target = targets.single.trim();
    if (!target.startsWith('[') && !target.startsWith('{')) sourceUri(target);
    return normalized;
  } on FormatException {
    return null;
  }
}

Future<void> openWeb(BuildContext context, Library db, String title, String url, {
  Map? article, Map? source, Future<void> Function(String)? onImport, bool record = true,
}) async {
  final uri = sourceUri(url);
  final saved = article == null ? null : await db.favorite(article['origin'], url);
  if (article != null && source == null) {
    try {
      final row = await db.source(true, article['origin']);
      if (row['enabled'] == 1) {
        source = await db.runtimeSource(row);
        if (singleRss(row)) source = {...source, #rssArchived: true};
      }
    } on FormatException {
      // Removing a source leaves its archived favorites readable offline.
    }
  }
  if (saved != null) {
    title = saved['title'];
    article = {...saved, if (articleBody(saved).isEmpty && articleBody(article).isNotEmpty) 'content': articleBody(article)};
  }
  if (!context.mounted) return;
  if (record) await db.readArticle(url, title);
  if (context.mounted) {
    await _push(context, _WebPage(db: db, uri: uri, title: title, article: article, source: source,
        starred: saved != null, onImport: onImport));
  }
}

class _WebPage extends StatefulWidget {
  const _WebPage({
    required this.db,
    required this.uri,
    required this.title,
    required this.article,
    required this.source,
    required this.starred,
    this.onImport,
  });
  final Future<void> Function(String)? onImport;
  final Library db;
  final Uri uri;
  final String title;
  final Map? article, source;
  final bool starred;
  @override
  State<_WebPage> createState() => _WebPageState();
}

class _WebPageState extends State<_WebPage> {
  WebViewController? _controller;
  late final Map _webSource = rssWebSource(widget.source);
  Uri? _filteredUri;
  List<Uri>? _video;
  bool _fullscreen = false, _inlineVideo = false;
  int _videoRevision = 0;
  bool get _videoPage => widget.article != null && (directVideo(widget.uri) || videoRule(widget.source) != null);
  bool get _rssScripts => widget.source?['sourceUrl'] is String &&
      ![0, false].contains(widget.source?['enabled']) &&
      widget.article?['origin'] == widget.source?['sourceUrl'] &&
      [1, true].contains(widget.source?['enableJs']);
  Uri? get _baseUrl => _filteredUri ?? ([0, false].contains(widget.source?['loadWithBaseUrl']) ? null : widget.uri);
  late bool _starred = widget.starred;
  bool _saving = false, _canBack = false, _loading = false;
  late String _title = widget.title;
  String? _webTitle;
  int _page = 0;
  late String _body = articleBody(widget.article);
  late String? _variable = widget.article?['variable'];
  late List<String> _parts = articleSpeech(_body);
  int _navigation = 0;
  VoidCallback? _cancelSpeech, _cancelArticle;
  bool _importing = false;
  bool get _extract => widget.article != null && (widget.source?[#rssArchived] == true ||
      widget.source?[#rssRequest] != null || (widget.source?['ruleContent'] ?? '').trim().isNotEmpty);
  bool get _returnToArticle => _inlineVideo ||
      (!_videoPage && _body.isNotEmpty && (_controller != null || _error != null));

  Future<Uri> _address() async =>
      _video != null ? widget.uri : _filteredUri ?? sourceUri(await _controller?.currentUrl() ?? widget.uri.toString());
  Narration? _voice;
  FlutterTts? _tts;
  int _part = 0, _generation = 0;
  bool _speaking = false;

  void _pause() {
    _generation++;
    _cancelSpeech?.call();
    _cancelSpeech = null;
    _tts?.stop();
    _speaking = false;
  }

  void _stop() {
    _pause();
    _voice?.close();
    _voice = null;
    _part = 0;
  }

  void _closeWeb() {
    _navigation++;
    final web = _controller;
    _controller = null;
    _video = null;
    _inlineVideo = false;
    // A detached Android WebView can continue playing until it is collected.
    if (web != null && web.platform is AndroidWebViewController) {
      unawaited(web.loadHtmlString('<!doctype html><title></title>').onError<PlatformException>((_, _) {}));
    }
  }

  @override
  void dispose() {
    _closeWeb();
    _cancelArticle?.call();
    _stop();
    super.dispose();
  }

  Future<void> _read() async {
    if (!mounted || _speaking) return;
    final request = ++_generation;
    setState(() => _speaking = true);
    try {
      if (_controller != null && _parts.isEmpty) {
        final url = await _address();
        if (!mounted || request != _generation) return;
        final (_, body) = await cancellableSourceRequest(() => sourceDocument(url.toString(), source: _webSource), (cancel) {
          if (!mounted || request != _generation) return cancel();
          _cancelSpeech = cancel;
        });
        if (!mounted || request != _generation) return;
        _cancelSpeech = null;
        _parts = articleSpeech(body);
      }
      if (_parts.isEmpty) throw const FormatException('没有可朗读的文字');
      final voice = _voice ??= Narration(
        library: widget.db,
        onPause: () { if (mounted) setState(_pause); },
        play: _read,
        stop: () { if (mounted) setState(_stop); },
        skip: (step) {
          if (!mounted) return;
          final next = _part + step;
          if (next < 0 || next >= _parts.length) return;
          _pause();
          _part = next;
          _read();
        },
      );
      await voice.resume({'name': widget.uri.host, 'author': ''}, {'title': _webTitle ?? _title, 'url': widget.uri.toString()});
      if (!mounted || request != _generation) return;
      final tts = _tts ??= FlutterTts();
      await tts.awaitSpeakCompletion(true);
      while (mounted && request == _generation && _part < _parts.length) {
        await speakSystemText(tts, _parts[_part]);
        if (!mounted || request != _generation) return;
        _part++;
      }
    } catch (error) {
      if (mounted && request == _generation) _message(context, '朗读失败  $error');
    } finally {
      if (mounted && request == _generation) setState(_stop);
    }
  }
  String? _error;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    if (_videoPage) {
      _loadVideo();
    } else if (_body.isEmpty) {
      if (_extract) {
        _refresh();
      } else {
        _web(widget.uri);
      }
    }
  }

  Future<void> _loadVideo() async {
    setState(() {
      _loading = true;
      _error = null;
      _video = null;
      _fullscreen = false;
      _videoRevision++;
    });
    try {
      if (_webSource[#rssFilter] == true) throw const FormatException('当前订阅源设置了资源过滤，无法直接播放视频');
      var url = widget.uri;
      if ((videoRule(widget.source) ?? '').isNotEmpty) {
        final source = widget.source!;
        await _checkRssSource(widget.db, source);
        if (!mounted) return;
        final address = await cancellableSourceRequest(
          () => articleText(source, widget.article!), (cancel) => _cancelArticle = cancel,
        );
        url = sourceUri(address);
      }
      if (await rssBlocksNavigation(widget.source, url)) throw const FormatException('该地址被订阅源拦截');
      if (mounted) _video = [url];
    } on FormatException catch (error) {
      if (mounted) _error = error.message;
    } catch (_) {
      if (mounted) _error = '无法读取视频地址，请检查来源或重试';
    } finally {
      _cancelArticle = null;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _stop();
    if (_inlineVideo) {
      setState(() => _videoRevision++);
      return;
    }
    if (_videoPage) return _loadVideo();
    if (_filteredUri case final uri?) return _filtered(uri);
    setState(() => _loading = true);
    try {
      final web = _controller;
      if (web != null) {
        _parts = [];
        setState(() => _error = null);
        await web.reload();
        return;
      }
      if (!_extract) {
        if (_body.isEmpty) return await _web(widget.uri);
        final article = widget.article!;
        final String origin = article['origin'], link = article['link'];
        final current = await widget.db.favorite(origin, link) ?? await widget.db.article(origin, link);
        final content = articleBody(current);
        if (!mounted || content.isEmpty) return;
        setState(() {
          _body = content;
          _parts = articleSpeech(content);
          _error = null;
        });
        return;
      }
      final source = widget.source!;
      await _checkRssSource(widget.db, source);
      if (!mounted) return;
      final article = widget.article!;
      final result = await cancellableSourceRequest(
        () async {
          var input = source;
          if (source[#rssArchived] == true) {
            // Only the current source can supply POST options, never a saved link.
            final tabs = await evaluateSource(source, rssCategories);
            final (resolved, link) = rssSinglePage(source, tabs.values.single);
            if (link != article['link']) throw const FormatException('单页地址已变更，请从订阅源重新打开');
            if (resolved[#rssRequest] == null && (resolved['ruleContent'] ?? '').trim().isEmpty) return null;
            input = resolved;
          }
          if (!mounted) return null;
          return articlePage(input, {...article, 'title': _title, 'variable': _variable});
        },
        (cancel) {
          if (!mounted) return cancel();
          _cancelArticle = cancel;
        },
      );
      if (!mounted) return;
      if (result == null) return await _web(widget.uri);
      final (:content, :variable) = result;
      if (content.trim().isEmpty) throw const FormatException('未找到正文');
      await widget.db.articleContent(source, article['link'], content, variable: variable);
      if (!mounted) return;
      setState(() {
        _body = content;
        _variable = variable;
        _parts = articleSpeech(content);
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      if (_body.isEmpty && _controller == null) {
        setState(() => _error = '正文提取失败  $error');
      } else {
        _message(context, '刷新正文失败  $error');
      }
    } finally {
      _cancelArticle = null;
      if (mounted) setState(() => _loading = false);
    }
  }

  void _back() {
    if (_fullscreen) {
      setState(() => _fullscreen = false);
    } else if (_canBack) {
      _controller?.goBack();
    } else if (_returnToArticle) {
      _stop();
      setState(() {
        _closeWeb();
        _webTitle = null;
        _error = null;
        _parts = articleSpeech(_body);
      });
    }
  }

  Future<void> _import(String url) async {
    if (_importing) return;
    _importing = true;
    try {
      await widget.onImport!(url);
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      _importing = false;
    }
  }

  // The platform WebView cannot intercept every subresource. With source filters,
  // use the application's checked HTTP client for the page, links and images.
  Future<void> _filtered(Uri uri) async {
    setState(() => _loading = true);
    try {
      final page = await cancellableSourceRequest(() => rssWebDocument(uri, _webSource), (cancel) {
        if (!mounted) return cancel();
        _cancelArticle = cancel;
      });
      if (!mounted) return;
      setState(() {
        _filteredUri = page.base;
        _webTitle = page.title.isEmpty || page.base.toString().contains(page.title) ? null : page.title;
        _parts = articleSpeech(page.body);
        _body = page.body;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      _cancelArticle = null;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMedia(List<Uri> urls, bool video) async {
    if ((video || directVideo(urls.first)) && _webSource[#rssFilter] == true) {
      _message(context, '当前订阅源设置了资源过滤，无法直接播放视频');
      return;
    }
    final allowed = <Uri>[];
    for (final url in urls) {
      if (!await rssBlocksNavigation(widget.source, url)) allowed.add(url);
      if (!mounted) return;
    }
    if (allowed.isEmpty) {
      _message(context, '该地址被订阅源拦截');
      return;
    }
    if (!video && !directVideo(allowed.first)) return _web(allowed.first);
    _stop();
    setState(() {
      _video = allowed;
      _inlineVideo = true;
    });
  }

  Future<void> _web(Uri uri) async {
    _stop();
    if (_webSource[#rssFilter] == true) {
      if (_body.isEmpty) return _filtered(uri);
      return _push(context, _WebPage(db: widget.db, uri: uri, title: _title, article: null,
          source: widget.source, starred: false, onImport: widget.onImport));
    }
    final navigation = ++_navigation;
    bool active() => mounted && navigation == _navigation;
    _parts = [];
    try {
      final web = WebViewController();
      if (web.platform case final AndroidWebViewController android) {
        await android.setAllowFileAccess(false);
        await android.setAllowContentAccess(false);
      }
      await web.setJavaScriptMode(_rssScripts ? JavaScriptMode.unrestricted : JavaScriptMode.disabled);
      await web.setUserAgent(_webSource['header']['User-Agent']);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) async {
            if (!active()) return NavigationDecision.prevent;
            if (request.isMainFrame && widget.onImport != null) {
              final address = sourceImportAddress(request.url);
              if (address != null) {
                unawaited(_import(address));
                return NavigationDecision.prevent;
              }
            }
            try {
              final destination = sourceUri(request.url);
              if (request.isMainFrame && await rssBlocksNavigation(widget.source, destination)) {
                return NavigationDecision.prevent;
              }
              if (!active()) return NavigationDecision.prevent;
              return NavigationDecision.navigate;
            } on FormatException {
              return NavigationDecision.prevent;
            }
          },
          onPageStarted: (_) {
            if (!active()) return;
            _page++;
            _stop();
            setState(() {
              _webTitle = null;
              _parts = [];
              _error = null;
            });
          },
          onProgress: (value) {
            if (active()) setState(() => _progress = value);
          },
          onPageFinished: (url) async {
            if (!active()) return;
            final page = _page;
            try {
              final back = await web.canGoBack();
              if (!active() || page != _page) return;
              setState(() => _canBack = back);
              final title = (await web.getTitle())?.trim() ?? '';
              if (!active() || page != _page) return;
              setState(() => _webTitle = title.isEmpty || url == 'about:blank' || url.contains(title) ? null : title);
            } on PlatformException {
              // A page can be dismissed while the platform is returning its title.
            }
          },
          onWebResourceError: (error) {
            if (active() && error.isForMainFrame == true) setState(() => _error = error.description);
          },
        ),
      );
      if (!active()) return;
      setState(() {
        _controller = web;
        _canBack = false;
        _progress = 0;
        _error = null;
      });
      await web.loadRequest(uri);
    } catch (error) {
      if (active()) setState(() => _error = '$error');
    }
  }

  Future<void> _star() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final article = widget.article!;
      final String origin = article['origin'], link = article['link'];
      var saved = await widget.db.favorite(origin, link);
      if (saved == null) {
        await widget.db.starArticle(origin, link);
        saved = await widget.db.favorite(origin, link);
      }
      if (!mounted || saved == null) return;
      setState(() => _starred = true);
      await _editRssFavorite(context, widget.db, saved);
      final current = await widget.db.favorite(origin, link);
      final row = current ?? await widget.db.article(origin, link);
      if (mounted) {
        setState(() {
          _starred = current != null;
          _title = row?['title'] ?? _title;
        });
      }
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _action(String action) async {
    try {
      switch (action) {
        case '阅读原文':
          await _web(widget.uri);
        case '朗读':
          await _read();
        case '暂停朗读':
          if (_voice == null) {
            setState(_pause);
          } else {
            _voice!.pause();
          }
        case '停止朗读':
          setState(_stop);
        case '登录':
          await showSourceLogin(context, widget.source!);
          if (mounted) await _refresh();
        case '浏览器打开':
          await openAndroidPage(await _address());
        case '分享':
          final link = await _address();
          await SharePlus.instance.share(ShareParams(text: '$_title\n$link'));
        case '复制链接':
          await Clipboard.setData(ClipboardData(text: (await _address()).toString()));
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = _controller;
    final width = MediaQuery.sizeOf(context).width;
    final speech = _speaking ? '暂停朗读' : '朗读';
    final actions = [
      ('分享', context.label('share', '分享'), Icons.share, width >= 360),
      if (!_loading && _error == null && _video == null && (web != null || _body.isNotEmpty))
        (speech, _speaking ? speech : context.label('read_aloud', speech), _speaking ? Icons.pause : Icons.volume_up, width >= 412),
      if (!_loading && !_videoPage && _video == null && web == null && _filteredUri == null && (_body.isNotEmpty || (_error != null && _extract)))
        ('阅读原文', '阅读原文', Icons.open_in_browser, width >= 460),
    ];
    return PopScope(
      canPop: !_fullscreen && !_canBack && !_returnToArticle,
      onPopInvokedWithResult: (done, _) {
        if (!done) _back();
      },
      child: Scaffold(
        appBar: _fullscreen ? null : AppBar(
          title: Text(_webTitle ?? _title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: context.label('refresh', '刷新'),
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _refresh,
            ),
            if (widget.article != null)
              IconButton(
                tooltip: _starred ? context.label('in_favorites', '编辑收藏') : context.label('out_favorites', '收藏'),
                onPressed: _saving ? null : _star,
                icon: Icon(_starred ? Icons.star : Icons.star_border),
              ),
            for (final (action, label, icon, visible) in actions)
              if (visible) IconButton(tooltip: label, icon: Icon(icon), onPressed: () => _action(action)),
            PopupMenuButton<String>(
              tooltip: context.label('more_options', '更多选项'),
              onSelected: _action,
              itemBuilder: (_) => [
                for (final (action, label, _, visible) in actions)
                  if (!visible) PopupMenuItem(value: action, child: Text(label)),
                if ((widget.source?['loginUrl'] ?? '').trim().isNotEmpty)
                  PopupMenuItem(value: '登录', child: Text(context.label('login', '登录'))),
                PopupMenuItem(value: '浏览器打开', child: Text(context.label('open_in_browser', '浏览器打开'))),
                const PopupMenuItem(value: '复制链接', child: Text('复制链接')),
                if (_voice != null) const PopupMenuItem(value: '停止朗读', child: Text('停止朗读')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: _loading && web == null
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      TextButton(onPressed: _refresh, child: const Text('重试')),
                    ],
                  ),
                )
              : _video != null
              ? RssVideoDetail(
                  key: ValueKey(_videoRevision),
                  urls: _video!, source: widget.source ?? const {}, title: _title,
                  description: widget.article?['description'] ?? _body,
                  date: widget.article?['pubDate'] ?? '',
                  fullscreen: _fullscreen, toggleFullscreen: () => setState(() => _fullscreen = !_fullscreen),
                  retry: _refresh,
                )
              : web != null
              ? Column(
                  children: [
                    if (_progress < 100) LinearProgressIndicator(value: _progress / 100, minHeight: 1),
                    Expanded(child: WebViewWidget(controller: web)),
                  ],
                )
              : _body.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectionArea(
                    child: HtmlWidget(
                      _body,
                      baseUrl: _baseUrl,
                      customWidgetBuilder: (element) => rssMedia(element, _baseUrl, _openMedia),
                      factoryBuilder: () => RssDocumentFactory(_webSource, style: widget.source?['style'] ?? ''),
                      onTapUrl: (url) async {
                        try {
                          final address = widget.onImport == null ? null : sourceImportAddress(url);
                          if (address != null) {
                            await _import(address);
                          } else {
                            final destination = sourceUri(url, _baseUrl);
                            if (!await rssBlocksNavigation(widget.source, destination) && mounted) {
                              if (directVideo(destination)) {
                                await _openMedia([destination], true);
                              } else {
                                await _web(destination);
                              }
                            }
                          }
                        } on FormatException catch (error) {
                          if (context.mounted) _message(context, error);
                        }
                        return true;
                      },
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

Future<Map?> previewOnlineBook(BuildContext context, Map source, Map row, String action) {
  final future = onlineDetails(source, row);
  return showModalBottomSheet<Map>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: FutureBuilder<Map>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final data = snapshot.requireData;
          if (data['name'].trim().isEmpty) return const Center(child: Text('未识别到书名'));
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              Text(data['name'], style: Theme.of(context).textTheme.titleLarge),
              Text("${data['author']}  ${data['originName']}"),
              const SizedBox(height: 12),
              Text(data['intro'] ?? ''),
              FilledButton(
                onPressed: () => Navigator.pop(context, data),
                child: Text(action),
              ),
            ],
          );
        },
      ),
    ),
  );
}
