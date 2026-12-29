import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'library_audio.dart' show Narration;

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart' show bookKinds;
import 'reader_theme.dart';
import 'share_json.dart';
import 'rss_grid.dart';
import 'selection_bar.dart';
import 'explore.dart' show ExploreList;
import 'diagnostics.dart';
import 'document.dart';
import 'qr_actions.dart';
import 'reader_form.dart';
import 'favorites.dart';
import 'check_source.dart';
import 'source_login.dart';
import 'source_session.dart';
import 'source_fields.dart';
import 'source_groups.dart';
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
      final urls = history.where((item) => item.toLowerCase().contains(input.text.trim().toLowerCase()));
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
            if (urls.isEmpty) {
              if (menu.isOpen) menu.close();
            } else if (!menu.isOpen) {
              menu.open();
            }
          }
          return MenuAnchor(
            controller: menu,
            crossAxisUnconstrained: false,
            menuChildren: [
              for (final url in urls) SizedBox(width: bounds.maxWidth, child: Row(children: [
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
                hintText: 'url', isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 6),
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

List<Map> managedSources(List<Map> entries, {required bool rss, required String sort,
    required bool reverse, required String query, String? filter, bool byHost = false, Map<String, String>? domains}) {
  final name = rss ? 'sourceName' : 'bookSourceName';
  final url = rss ? 'sourceUrl' : 'bookSourceUrl';
  final group = rss ? 'sourceGroup' : 'bookSourceGroup';
  final needle = query.toLowerCase();
  final rows = entries.where((row) => switch (filter) {
    'enabled' => row['enabled'] == 1,
    'disabled' => row['enabled'] == 0,
    'need_login' => (row['loginUrl'] ?? '').trim().isNotEmpty,
    'no_group' => (row[group] ?? '').trim().isEmpty,
    'enabled_explore' => row['enabledExplore'] == 1,
    'disabled_explore' => row['enabledExplore'] == 0,
    _ => query.startsWith('group:')
        ? sourceGroups({'bookSourceGroup': row[group]}).contains(query.substring(6))
        : query.isEmpty || [row[name], row[url], row[group]].join(' ').toLowerCase().contains(needle),
  }).toList();
  if (!byHost && sort == 'manual') return reverse ? rows.reversed.toList() : rows;
  const modes = ['manual', 'name', 'url', 'weight', 'updated', 'enabled', 'response'];
  final mode = byHost ? 7 : modes.indexOf(sort);
  final field = switch (mode) {
    4 || 7 => 'lastUpdateTime',
    5 => 'enabled',
    6 => 'respondTime',
    _ => 'weight',
  };
  final result = sourceManagementOrder(mode, !reverse, [for (final row in rows) row[field] ?? 0], [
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

Future<void> editLibrarySource(BuildContext context, Library db, bool rss, {Map? row, bool debugOnly = false}) async {
  Future<void> debug(Map row) async {
    row = await db.runtimeSource(row, session: false);
    final isFeed = rss;
    Map<String, String> choices = {};
    try {
      choices = await evaluateSource(row, (input) => sourceCategories(input, isFeed));
    } catch (error) {
      if (context.mounted) _message(context, error);
    }
    if (!context.mounted) return;
    final theme = Theme.of(context);
    await _push(
      context,
      SourceDebugScreen(
        book: !rss,
        keyword: debugKeyword(row),
        choices: choices,
        run: (term, raw) => debugSource(row, isFeed, term, raw: raw),
        scan: () => scanText(context, {
          'primary': theme.primaryColor.toARGB32(),
          'background': theme.colorScheme.surface.toARGB32(),
          'accent': theme.colorScheme.primary.toARGB32(),
        }),
        link: (url) => openWeb(context, db, row[rss ? 'sourceName' : 'bookSourceName'] ?? '', url),
      ),
    );
  }

  if (debugOnly && row != null) return debug(row);
  final original = editableSource(row ?? const {}, rss);
  await _push(
    context,
    SourceFieldsPanel(
      maxLines: db.sourceEditMaxLine,
      original: original,
      rss: rss,
      debug: debug,
      keys: db.rules('keyboardAssists').then((rows) => rows.where((r) => r['type'] == 0).toList()),
      save: (draft) async {
        if (row == null) {
          if (await db.importSources(rss, false, [draft]) == 0) throw const FormatException('该地址已存在');
        } else {
          await db.editSource(rss, row, draft);
        }
      },
    ),
  );
}

Future<bool> editVariable(BuildContext context, Map colors, String title, String value,
    String comment, Future<void> Function(String) save) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialog) => ReaderForm.variable(
      config: {
        ...colors, 'card': colors['background'], 'title': title, 'variable': value, 'comment': comment,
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
      source['variableComment'] ?? '源变量可在js中通过source.getVariable()获取。请勿填写密码或 Cookie。',
      (value) => db.saveVariable(key, previous, value));
}

typedef OpenOnlineBook = Future<void> Function(List<(Map, Map)> matches);

class LibrarySources extends StatefulWidget {
  const LibrarySources({super.key, required this.importJson, required this.library, this.rssHome, this.help, this.importLink,
    required this.colors, required this.read, this.manage = false, this.openBook, this.cover});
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
  final _checks = <String, String>{};
  bool _checking = false;
  int _generation = 0;
  String get _id => rss ? 'sourceUrl' : 'bookSourceUrl';
  String get _name => rss ? 'sourceName' : 'bookSourceName';
  String get _group => rss ? 'sourceGroup' : 'bookSourceGroup';
  late final StreamSubscription<Set<String>> _subscription;
  late Future<Map> _results = _fetch();

  @override
  void initState() {
    super.initState();
    _subscription = db.changes.listen((tables) {
      if (mounted && tables.contains(rss ? 'rssSources' : 'book_sources')) _reload();
    });
  }

  @override
  void dispose() {
    _generation++;
    _subscription.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<Map> _fetch() async {
    if (!widget.manage) return db.sources(rss ? 'rss' : 'explore', _filter);
    final rows = await db.allSources(rss);
    final domains = <String, String>{};
    final visible = managedSources(rows, rss: rss, sort: _sort, reverse: _reverse, query: _filter,
        filter: _statusFilter, byHost: _byHost, domains: domains);
    return {
      'groups': rows.expand((row) => sourceGroups({'bookSourceGroup': row[_group]})).toSet().toList(),
      'items': [
        for (final row in visible)
          {...row, 'original': row, 'key': row[_id], 'name': row[_name], 'domain': domains[row[_id]]},
      ],
    };
  }

  void _reload() => setState(() {
    _results = _fetch();
  });

  Future<void> _import(String text) =>
      widget.importJson(text, expected: rss ? 'sources' : 'bookSource');

  Future<void> _importInput(String text) async {
    final uri = Uri.tryParse(text);
    if (uri?.scheme == 'funread' && sourceImportLink(text)) {
      if (!rss && importRoute(uri!) != 'bookSource') throw const FormatException('请选择书源链接');
      final handler = widget.rssHome?.importLink ?? widget.importLink;
      if (handler == null) throw const FormatException('无法处理此导入链接');
      await handler(text);
    } else if (uri?.scheme == 'https' || uri?.scheme == 'http') {
      final (_, data) = await sourceDocument(text);
      await _import(data);
    } else {
      await _import(text);
    }
  }

  Future<void> _menu(String action) async {
    try {
      switch (action) {
        case '新建':
          await editLibrarySource(context, db, rss);
        case '管理':
          await _push(context, LibrarySources(importJson: widget.importJson, library: db,
              rssHome: widget.rssHome, help: widget.help, colors: widget.colors, read: widget.read, manage: true));
        case '分组管理':
          await _push(context, SourceGroupsPanel(db: db, table: rss ? 'rssSources' : 'book_sources'));
          if (!mounted) return;
          _selected.clear();
          _query.clear();
          _search('');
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
          final file = await openFile(
            acceptedTypeGroups: [
              const XTypeGroup(label: 'JSON', extensions: ['json', 'txt']),
            ],
          );
          if (file == null) return;
          if (await file.length() > 32 << 20) throw const FormatException('来源文件过大');
          await _import(await file.readAsString());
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
              edit: _favorite,
              remove: db.removeFavorite,
              deleteGroup: db.deleteFavoriteGroup,
              clear: db.clearFavorites,
            ),
          );
        case '浏览记录':
          await _push(context, _FeedArchive(db: db, onImport: widget.rssHome!.importLink));
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<void> _favorite(Map row) => showDialog<void>(
    context: context,
    builder: (dialog) => ReaderForm.favorite(
      config: {
        ...widget.colors, 'card': widget.colors['background'], 'group': row['group'], 'title': row['title'],
        'labels': const {'favorite': '收藏', 'title': '标题', 'groupName': '分组', 'delete': '删除', 'cancel': '取消', 'ok': '确定'},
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

  Widget _tools(List items) {
    if (_checking) {
      return SafeArea(top: false, child: TextButton(
        onPressed: () => setState(() {
          _generation++;
          _checking = false;
        }),
        child: const Text('停止校验'),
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
      '分享': context.label('share_selected_source', '分享选中源'),
      '校验': context.label('check_select_source', '校验所选'),
      '区间': context.label('check_selected_interval', '选中所选区间'),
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
      menu: menu.values.toList().asMap(),
      send: (action) {
        if (action == 'main') {
          if (selected.isNotEmpty) _batch('删除', selected);
          return;
        }
        setState(() {
          final previous = _selected.keys.toSet();
          _selected.clear();
          for (final row in items) {
            if (action == 'all' ? !all : !previous.contains(row['key'])) {
              _selected[row['key']] = row['original'];
            }
          }
        });
      },
      onMenu: (index, revision) {
        if (revision != _generation || selected.isEmpty) return;
        final action = menu.keys.elementAt(index);
        if (action == '区间') {
          setState(() => selectSourceInterval(items, _selected));
        } else {
          _batch(action, selected);
        }
      },
    );
  }

  Future<void> _batch(String action, List<Map> rows) async {
    try {
      if (action == '校验') return await _check(rows);
      if (action == '分享') {
        final name = rss ? 'exportRssSource.json' : 'bookSource.json';
        final bytes = utf8.encode(jsonEncode(rows.map(webSource).toList()));
        await shareJson(name, bytes, '分享选中源');
        return;
      }
      if (action == '复制') {
        await Clipboard.setData(ClipboardData(text: jsonEncode(rows.map(webSource).toList())));
        if (mounted) _message(context, '已复制 ${rows.length} 个$_kind');
        return;
      }
      String? group;
      if (action == '添加分组' || action == '移除分组') {
        final names = await db.sourceGroups(rss ? 'rssSources' : 'book_sources');
        if (!mounted) return;
        var value = '';
        group = await showDialog<String>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(action),
            content: SizedBox(width: 320, child: Autocomplete<String>(
              optionsMaxHeight: 180,
              optionsBuilder: (input) => names.where((name) => name.contains(input.text.trim())),
              onSelected: (name) => value = name,
              fieldViewBuilder: (_, controller, focus, submit) => TextField(
                controller: controller, focusNode: focus, autofocus: true,
                decoration: const InputDecoration(hintText: '分组名称', helperText: '多个分组用逗号分隔'),
                onChanged: (text) => value = text,
                onSubmitted: (_) => submit(),
              ),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () {
                FocusScope.of(dialog).unfocus();
                Navigator.pop(dialog, value.trim());
              }, child: const Text('确定')),
            ],
          ),
        );
        if (!mounted || group == null || group.isEmpty) return;
      }
      if (action == '分组') {
        group = await inputTextDialog(context, '分组（逗号分隔，留空清除）', rows.length == 1 ? rows.single[_group] ?? '' : '');
        if (group == null || !mounted) return;
      }
      if (action == '删除') {
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('删除选中的 ${rows.length} 个$_kind？'),
            content: Text(rss ? '同时清除文章缓存，保留收藏。' : '保留已加入书架的书籍。'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('删除')),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
      await db.changeSources(rss, rows, action, group: group);
      if (mounted) setState(_selected.clear);
    } catch (e) {
      if (mounted) _message(context, e);
    }
  }

  Future<void> _check(List<Map> rows) async {
    final options = rss
        ? {'seconds': '60'}
        : await showDialog<Map>(
            context: context,
            builder: (dialog) => Dialog(child: CheckSourcePanel(submit: (v) => Navigator.pop(dialog, v))),
          );
    if (!mounted || options == null) return;
    final seconds = int.tryParse(options['seconds']);
    if (seconds == null || seconds < 1 || seconds > 600) throw const FormatException('超时范围为 1 到 600 秒');
    final token = ++_generation;
    setState(() {
      _checking = true;
      for (final row in rows) {
        _checks[row[_id]] = '待校验';
      }
    });
    var index = 0;
    Future<void> worker() async {
      while (mounted && token == _generation && index < rows.length) {
        final row = rows[index++];
        final String id = row[_id];
        final watch = Stopwatch()..start();
        bool active() => token == _generation && mounted && watch.elapsedMilliseconds < seconds * 1000;
        setState(() => _checks[id] = '校验中');
        String status;
        try {
          await checkSource(await db.runtimeSource(row), rss, options, active).timeout(Duration(seconds: seconds));
          status = '正常  ${watch.elapsedMilliseconds} ms';
        } on TimeoutException {
          status = '超时';
        } catch (e) {
          status = '$e';
        }
        if (mounted && token == _generation) setState(() => _checks[id] = status);
      }
    }

    final workers = db.sourceWorkers(rows.length);
    await Future.wait(List.generate(workers, (_) => worker()));
    if (mounted && token == _generation) setState(() => _checking = false);
  }

  Future<void> _edit(Map item, {bool direct = false}) async {
    try {
      final row = await db.source(rss, item['key']);
      if (!mounted) return;
      if (direct) return await editLibrarySource(context, db, rss, row: row);
      final action = await showModalBottomSheet<String>(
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
                '置顶',
                '置底',
                '调试',
                '复制',
                row['enabled'] == 1 ? '禁用' : '启用',
                if (!rss) row['enabledExplore'] == 1 ? '关闭发现' : '开启发现',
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
          await editLibrarySource(context, db, rss, row: row);
        case '登录':
          await showSourceLogin(context, row);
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
          await Clipboard.setData(ClipboardData(text: jsonEncode(webSource(row))));
        case '置顶' || '置底' || '启用' || '禁用' || '开启发现' || '关闭发现' || '分组':
          await _batch(action, [row]);
        case '删除':
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('删除 ${item['name']}？'),
              content: Text(rss ? '同时清除这个源的文章缓存，保留收藏。' : '书架内的书籍会保留。'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
              ],
            ),
          );
          if (confirmed == true) await db.removeSource(rss, row);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<void> _open(Map item) async {
    try {
      final source = await db.runtimeSource(await db.source(rss, item['key']));
      if (!mounted) return;
      if (rss && source['singleUrl'] == 1) {
        await openWeb(context, db, item['name'], item['key'], onImport: widget.rssHome!.importLink);
        return;
      }
      final choices = await evaluateSource(source, (input) => sourceCategories(input, true));
      if (!mounted) return;
      final tabs = choices.isEmpty ? <String, String>{'': source['sourceUrl']} : choices;
      await _push(context, DefaultTabController(
        length: tabs.length,
        child: TabBarView(children: [
          for (final entry in tabs.entries)
            _Articles(db: db, source: source, category: entry.key, path: entry.value,
                tabs: tabs.keys, onImport: widget.rssHome!.importLink),
        ]),
      ));
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<Map> _exploreSource(Map item) async {
    final source = await db.source(false, item['key']);
    if (source['lastUpdateTime'] != item['updated']) throw const FormatException('书源已更新，请重新展开');
    return db.runtimeSource(source);
  }

  void _search(String value, [String? status]) {
    _statusFilter = status;
    _selected.clear();
    _filter = value;
    _reload();
  }

  Widget _groups(List groups) => PopupMenuButton<(String, String?)>(
    constraints: widget.manage ? const BoxConstraints.tightFor(width: 196) : null,
    menuPadding: widget.manage ? EdgeInsets.zero : null,
    offset: widget.manage ? const Offset(40, 4) : Offset.zero,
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
        for (final (key, fallback) in [
          ('enabled', '已启用'), ('disabled', '已禁用'), ('need_login', '需要登录'), ('no_group', '未分组'),
          if (!rss) ...[('enabled_explore', '已启用发现'), ('disabled_explore', '已禁用发现')],
        ])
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
                  secondary: Color(colors['secondary']), accent: Color(colors['accent']),
                  onMenu: (_, row) => _edit(row),
                  load: (row) async {
                    final source = await _exploreSource(row);
                    final choices = await evaluateSource(source, (input) => sourceCategories(input, false));
                    if (choices.isEmpty) return [{'title': row['name'], 'url': source['exploreUrl']}];
                    return [for (final e in choices.entries) {'title': e.key, 'url': e.value}];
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
                  secondary: Color(colors['secondary']), rules: widget.rssHome!.rules, open: _open, menu: (_, row) => _edit(row),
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
    return FutureBuilder<Map>(
      future: _results,
      builder: (context, snapshot) {
        final List items = snapshot.data?['items'] ?? const [];
        final manual = _sort == 'manual' && !_byHost && snapshot.connectionState == ConnectionState.done;
        return Scaffold(
          backgroundColor: Color(widget.colors['background']),
          appBar: AppBar(
            titleSpacing: 0,
            title: ReaderSearchField(
              config: {...widget.colors, 'labels': {'clear': context.label('clear', '清空')}},
              hint: context.label(rss ? 'search_rss_source' : 'search_book_source', '筛选$_kind'),
              controller: _query, onChanged: _search,
            ),
            actions: [
              if (!rss) PopupMenuButton<String>(
                constraints: const BoxConstraints.tightFor(width: 196),
                menuPadding: EdgeInsets.zero, offset: const Offset(88, 4),
                icon: const ImageIcon(AssetImage('assets/navigation/sort.png')), tooltip: context.label('sort', '排序'),
                onSelected: (key) {
                  if (key == 'reverse') {
                    _reverse = !_reverse;
                  } else {
                    _sort = key;
                  }
                  _byHost = false;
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
              PopupMenuButton<String>(
                tooltip: context.label('more_options', '更多选项'),
                constraints: const BoxConstraints.tightFor(width: 196),
                menuPadding: EdgeInsets.zero, offset: const Offset(0, 4),
                onSelected: _menu,
                itemBuilder: (_) => [
                  for (final entry in {
                    '新建': rss ? context.label('add_rss_source', '新建订阅源') : context.label('add_book_source', '新建书源'),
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
              ),
            ],
          ),
          bottomNavigationBar: snapshot.hasData ? _tools(items) : null,
          body: snapshot.hasError ? Center(child: Text('${snapshot.error}'))
              : !snapshot.hasData ? const Center(child: CircularProgressIndicator())
              : items.isEmpty && _filter.isNotEmpty ? Center(child: Text('暂无$_kind'))
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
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
                    void toggle() => setState(() {
                      if (_selected.remove(row['key']) == null) _selected[row['key']] = row['original'];
                    });
                    final tile = InkWell(
                      onTap: toggle, onLongPress: manual ? null : () => _edit(row),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (host != null && (i == 0 || items[i - 1]['domain'] != host))
                            Text(host, style: TextStyle(color: Color(widget.colors['accent']))),
                          SizedBox(height: 36, child: Row(children: [
                            SizedBox(width: 32, child: Checkbox(value: _selected.containsKey(row['key']),
                                onChanged: (_) => toggle())),
                            Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                            SizedBox(width: 48, child: Semantics(label: enabled ? '已启用' : '已停用', child: Switch(
                              value: enabled, activeThumbColor: Color(widget.colors['accent']),
                              onChanged: (value) => _batch(value ? '启用' : '禁用', [row['original']]),
                            ))),
                            SizedBox.square(dimension: 36, child: IconButton(
                              tooltip: context.label('edit', '编辑'), padding: const EdgeInsets.all(6),
                              icon: const ImageIcon(AssetImage('assets/navigation/edit.png')),
                              onPressed: () => _edit(row, direct: true),
                            )),
                            SizedBox.square(dimension: 36, child: Stack(children: [
                              IconButton(tooltip: context.label('more_menu', '更多菜单'), padding: const EdgeInsets.all(6),
                                  icon: const Icon(Icons.more_vert), onPressed: () => _edit(row)),
                              if (!rss && (row['exploreUrl'] ?? '').trim().isNotEmpty)
                                Positioned(right: 0, top: 0, child: Icon(Icons.circle, size: 8,
                                  color: explore ? const Color(0xff00ff00) : const Color(0xffff0000),
                                  semanticLabel: explore ? context.label('tag_explore_enabled', '发现已启用')
                                      : context.label('tag_explore_disabled', '发现已禁用'))),
                            ])),
                          ])),
                          if (_checks[row['key']] case final message?) Text(message),
                        ]),
                      ),
                    );
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey<String>(row['key']), index: i, enabled: manual, child: tile,
                    );
                  },
                ),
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
    this.cover,
    this.source,
    this.path,
    this.title,
    this.term = '',
    this.previous,
    this.chooseCover = false,
    this.chapter,
  });
  final Library library;
  final Future<void> Function(String) read;
  final Map? colors;
  final VoidCallback? manageSources;
  final OpenOnlineBook? openBook;
  final Future<void> Function(bool)? setPrecision;
  final Widget Function(Map)? cover;
  final Map? source;
  final String? path, title;
  final String term;
  final Map? previous;
  final bool chooseCover;
  final Map? chapter;
  @override
  State<OnlineSearch> createState() => _OnlineSearchState();
}

class _OnlineSearchState extends State<OnlineSearch> {
  List<List<int>> _groups = [];
  Set<String> _shelf = const {};

  Future<void> _refreshKeys() async {
    if (widget.openBook == null) return;
    final keys = await widget.library.searchKeys();
    if (mounted) setState(() => _shelf = keys);
  }
  bool get _grouped => widget.source == null && widget.previous == null && !widget.chooseCover;
  final _items = <(Map, Map)>[];
  final _errors = <String>[];
  final _seen = <String>{};
  bool _loading = false, _more = false;
  int _request = 0, _page = 0;
  SearchScope _scope = const SearchScope();
  final _focus = FocusNode();
  late final _query = TextEditingController(text: widget.term);

  @override
  void dispose() {
    _request++;
    _focus.dispose();
    _query.dispose();
    super.dispose();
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
      setState(() => _scope = scope);
      if (!_grouped || _page > 0) await _search(_query.text);
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  late String _term = widget.term;

  @override
  void initState() {
    super.initState();
    if (_grouped && _term.isEmpty) _focus.requestFocus();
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
    final request = ++_request;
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
    var scopeName = _scope.groups.join('、');
    try {
      if (widget.source == null && _term.isEmpty) return;
      if (!more && _term.isNotEmpty) await widget.library.saveQuery(_term);
      if (!mounted || request != _request) return;
      final sources = widget.source == null
          ? (await widget.library.allSources(false)).where(_scope.accepts).toList()
          : [widget.source!];
      if (sources.isEmpty) throw const FormatException('请先导入并启用带搜索规则的书源');
      if (!more) await _refreshKeys();
      if (!mounted || request != _request) return;
      if (_scope.url != null) scopeName = sources.first['bookSourceName'];
      var cursor = 0;
      Future<void> worker() async {
        while (mounted && request == _request && cursor < sources.length) {
          var source = sources[cursor++];
          try {
            source = await widget.library.runtimeSource(source);
            if (!mounted || request != _request) return;
            final rows = await onlineResults(
              source,
              widget.path ?? source['searchUrl'],
              key: _term,
              page: _page,
              explore: widget.source != null,
            );
            if (!mounted || request != _request) return;
            final before = _items.length;
            for (final row in rows) {
              if (widget.chapter != null && source['bookSourceType'] != 0 && source['bookSourceType'] != null) continue;
              if (widget.chooseCover && (row['coverUrl'] ?? '').isEmpty) continue;
              final old = widget.previous;
              if (old != null &&
                  (row['name'] != old['name'] ||
                      row['author'] != old['author'] ||
                      row['bookUrl'] == old['bookUrl'])) {
                continue;
              }
              if (_seen.add(row['bookUrl'])) _items.add((source, row));
            }
            final count = _items.length;
            if (count == before) continue;
            _more = true;
            final groups = _grouped
                ? await searchGroups(_term, widget.library.precisionSearch, [
                    for (final (_, row) in _items) [row['name'], row['author'] ?? '', row['origin']],
                  ])
                : List.generate(count, (i) => [i]);
            if (mounted && request == _request && _items.length == count) setState(() => _groups = groups);
          } catch (error, stack) {
            if (diagnostics.debug) diagnostics.record('书源搜索', error, stack);
            if (mounted && request == _request) _errors.add("${source['bookSourceName']}  $error");
          }
        }
      }

      final workers = widget.library.sourceWorkers(sources.length);
      await Future.wait(List.generate(workers, (_) => worker()));
    } catch (error) {
      if (mounted && request == _request) _errors.add('$error');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
    if (!mounted || request != _request || more || !_grouped || _groups.isNotEmpty || _errors.isNotEmpty ||
        (_scope.url == null && _scope.groups.isEmpty)) {
      return;
    }
    final precise = widget.library.precisionSearch && widget.setPrecision != null;
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('搜索结果为空'),
        content: Text('$scopeName分组搜索结果为空，是否${precise ? '关闭精准搜索' : '切换到全部分组'}？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
        ],
      ),
    );
    if (retry != true || !mounted || request != _request) return;
    if (precise) {
      await widget.setPrecision!(false);
    } else {
      _scope = const SearchScope();
    }
    if (mounted && request == _request) await _search(_term);
  }

  bool _choosing = false;

  Future<void> _chooseChapter(Map source, Map row, Map chapter) async {
    final book = await onlineDetails(source, row);
    if (!mounted) return;
    final entries = await onlineDirectory(source, book);
    if (!mounted) return;
    final title = chapter['rawTitle'] ?? chapter['title'];
    final same = entries.indexWhere((e) => e['title'] == title);
    final initial = same >= 0 ? same : (chapter['index'] as int).clamp(0, entries.length - 1);
    final scroll = ScrollController(initialScrollOffset: initial * 56.0);
    final sheet = ModalBottomSheetRoute<int>(
      isScrollControlled: false,
      builder: (context) => SafeArea(
        child: Column(children: [
          ListTile(title: Text('替换「$title」'), subtitle: const Text('选择章节后预览，保存后仅替换本章')),
          Expanded(child: ListView.builder(
            controller: scroll,
            itemExtent: 56,
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final entry = entries[i];
              final blocked = entry['volume'] == true || entry['vip'] == true || entry['pay'] == true;
              return ListTile(
                selected: i == initial,
                enabled: !blocked,
                title: Text(entry['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: blocked ? null : () => Navigator.pop(context, i),
              );
            },
          )),
        ]),
      ),
    );
    final index = await Navigator.push(context, sheet);
    await sheet.completed;
    scroll.dispose();
    if (!mounted || index == null) return;
    final text = await onlineChapter(source, entries[index], index + 1 < entries.length ? entries[index + 1]['url'] : null, book: book);
    if (mounted) Navigator.pop(context, text);
  }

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
        if (mounted) setState(() => _choosing = false);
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
      if (widget.chooseCover) {
        Navigator.pop(context, row['coverUrl']);
        return;
      }
      final old = widget.previous;
      if (widget.chapter case final Map chapter) {
        if (_choosing) return;
        setState(() => _choosing = true);
        try {
          await _chooseChapter(source, row, chapter);
        } finally {
          if (mounted) setState(() => _choosing = false);
        }
        return;
      }
      final saved = await widget.library.book(row['bookUrl']);
      if (!mounted) return;
      if (saved != null) {
        if (old != null) throw const FormatException('目标书籍已在书架中');
        return await widget.read(row['bookUrl']);
      }
      final book = await previewOnlineBook(context, source, row,
          old == null ? '加入书架并阅读' : '确认换源，清除旧缓存并保留进度');
      if (book == null || !mounted) return;
      final entries = await onlineDirectory(source, book);
      if (!mounted) return;
      if (old != null) {
        await widget.library.switchOnline(old, book, entries, source['lastUpdateTime']);
        if (mounted) Navigator.pop(context, book['bookUrl']);
        return;
      }
      await widget.library.onlineBook(book, entries, source['lastUpdateTime']);
      if (mounted) await widget.read(book['bookUrl']);
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  void _edit(String text) {
    setState(() {
      _request++;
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
    final request = ++_request;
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

  Future<void> _clearHistory() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('draw', '提醒')),
        content: Text(context.label('sure_clear_search_history', '是否确认清除所有搜索历史记录')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
        ],
      ),
    );
    if (clear != true) return;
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
          search: _historyTap, clear: _clearHistory,
        );
      },
    );
  }

  Future<void> _menu() async {
    try {
      final rows = (await widget.library.allSources(false)).where(const SearchScope().accepts);
      if (!mounted) return;
      final groups = rows.expand(sourceGroups).toSet();
      final single = _scope.url == null ? null :
          rows.where((row) => row['bookSourceUrl'] == _scope.url).firstOrNull;
      final selected = _scope.groups.where(groups.contains).toList();
      PopupMenuItem<(String, String?)> item(String key, String title, [IconData? icon, String? group]) =>
          PopupMenuItem(value: (key, group), child: Row(children: [
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (icon != null) Icon(icon, size: 22, color: Color(widget.colors!['text'])),
          ]));
      final size = MediaQuery.sizeOf(context);
      final action = await showMenu<(String, String?)>(
        context: context, requestFocus: false,
        constraints: const BoxConstraints.tightFor(width: 196),
        menuPadding: EdgeInsets.zero,
        position: RelativeRect.fromLTRB(size.width - 48, MediaQuery.paddingOf(context).top + 52, 0, 0),
        items: [
          item('precision', context.label('precision_search', '精准搜索'),
              widget.library.precisionSearch ? Icons.check_box : Icons.check_box_outline_blank),
          item('manage', context.label('book_source_manage', '书源管理')),
          item('scope', context.label('groups_or_source', '多分组/书源')),
          if (single != null) item('all', single['bookSourceName'], Icons.check_box),
          for (final name in selected) item('remove', name, Icons.check_box, name),
          item('all', context.label('all_source', '全部书源'),
              selected.isEmpty && single == null ? Icons.radio_button_checked : Icons.radio_button_off),
          for (final name in groups.difference(selected.toSet())) item('group', name, Icons.radio_button_off, name),
          item('log', context.label('log', '日志')),
        ],
      );
      if (action == null || !mounted) return;
      switch (action.$1) {
        case 'precision':
          final request = _request;
          await widget.setPrecision!(!widget.library.precisionSearch);
          if (mounted && request == _request && _page > 0) await _search(_term);
        case 'manage':
          widget.manageSources!();
        case 'scope':
          await _chooseScope();
        case 'log':
          await _push(context, DiagnosticLog(crash: false, log: diagnostics));
        default:
          _scope = SearchScope(groups: switch (action.$1) {
            'remove' => (selected..remove(action.$2)),
            'group' => [action.$2!],
            _ => const [],
          });
          if (_page > 0) await _search(_term);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: widget.colors == null ? null : Color(widget.colors!['background']),
    floatingActionButton: !_grouped || (!_loading && !_more) ? null : FloatingActionButton(
      mini: true, tooltip: _loading ? context.label('stop', '停止') : '下一页',
      backgroundColor: widget.colors?['accent'] == null ? null : Color(widget.colors!['accent']),
      onPressed: !_loading ? () => _search(_term, more: true) : () => setState(() {
        _request++;
        _loading = false;
        _more = false;
      }),
      child: Icon(_loading ? Icons.stop : Icons.play_arrow),
    ),
    appBar: AppBar(
      titleSpacing: _grouped ? 0 : null,
      title: _grouped && widget.colors != null
          ? ReaderSearchField(
              config: {...widget.colors!, 'labels': {
                'clear': context.label('clear', '清除'),
                if (_page == 0) 'search': context.label('search', '搜索'),
              }},
              hint: context.label('search_book_key', '搜索书名、作者'),
              controller: _query, focusNode: _focus, onChanged: _edit, onSubmitted: _search,
            )
          : widget.source == null
          ? TextFormField(
              controller: _query,
              autofocus: _term.isEmpty,
              decoration: const InputDecoration(hintText: '搜索网络书籍'),
              textInputAction: TextInputAction.search,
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
    body: _grouped && widget.colors != null && _page == 0 ? _suggestions(widget.colors!) : Column(
      children: [
        if (_loading || _choosing) const LinearProgressIndicator(minHeight: 2),
        if (!_loading && _errors.isNotEmpty)
          ListTile(
            title: Text('${_errors.length} 个来源读取失败'),
            subtitle: Text(_errors.first, maxLines: 2),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  AlertDialog(content: SingleChildScrollView(child: SelectableText(_errors.join('\n')))),
            ),
          ),
        if (_groups.isEmpty && !_loading && _errors.isEmpty)
          Expanded(child: Center(child: Text(_page == 0 ? '请输入书名或作者' : '暂无结果')))
        else
          Expanded(
            child: ListView.builder(
              itemCount: _groups.length + 1,
              itemBuilder: (context, i) {
                if (i == _groups.length) {
                  return _grouped || _loading || _groups.isEmpty
                      ? const SizedBox.shrink()
                      : TextButton(onPressed: () => _search(_term, more: true), child: const Text('下一页'));
                }
                final group = _groups[i];
                final (_, row) = _items[group.first];
                if (widget.colors != null && widget.cover != null) {
                  final String author = row['author'] ?? '';
                  final String latest = row['latestChapterTitle'] ?? '';
                  final String intro = (row['intro'] ?? '').trim();
                  final key = author.isEmpty ? row['name'] : "${row['name']}-$author";
                  return Semantics(label: row['originName'], child: SearchResultTile(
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
    ),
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
  Future<Uint8List?> _load() async {
    if (widget.row['icon'] == null) return null;
    final source = await widget.db.source(true, widget.row['key']);
    final url = source['sourceIcon'];
    if (url == 'https://farfarfun-read.github.io/funread-cache/dist/assets/logo.svg') {
      return (await rootBundle.load('assets/navigation/source_center.png')).buffer.asUint8List();
    }
    return sourceImage(url, const {});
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
  _FeedImage(this.source, this.link) : super(key: ValueKey(link));
  final Map source;
  final String link;

  @override
  State<_FeedImage> createState() => _FeedImageState();
}

class _FeedImageState extends State<_FeedImage> {
  void Function()? _cancel;
  late final _bytes = sourceImage(widget.link, widget.source, cancel: (cancel) => _cancel = cancel);

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, result) => result.hasData
        ? Image.memory(result.requireData, cacheWidth: 720, fit: BoxFit.cover,
            excludeFromSemantics: true, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
        : const Icon(Icons.image_outlined),
  );
}

class _Articles extends StatefulWidget {
  const _Articles({required this.db, required this.source, required this.category, required this.path,
    required this.tabs, required this.onImport});
  final Iterable<String> tabs;
  final Future<void> Function(String) onImport;
  final Library db;
  final Map source;
  final String category, path;
  @override
  State<_Articles> createState() => _ArticlesState();
}

class _ArticlesState extends State<_Articles> {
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
    _load();
  }

  Future<void> _load({bool refresh = false, bool more = false}) async {
    if (_loading) return;
    if (more && (_next == null || _after == null)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var items = await widget.db.articles(origin, widget.category);
      if (!mounted) return;
      final bool paged = (widget.source['ruleNextPage'] ?? '').trim().isNotEmpty;
      if (more || refresh || items.isEmpty || (paged && _pages.isEmpty)) {
        if (_rows.isEmpty && items.isNotEmpty) setState(() => _rows = items);
        final page = await subscriptionPage(
          widget.source,
          widget.category,
          more ? _next! : widget.path,
          previous: more ? _pages : const [],
        );
        if (!mounted) return;
        final cursor = await widget.db.saveArticles(
          widget.source,
          widget.category,
          page.items,
          paged: paged,
          after: more ? _after : null,
          next: page.next,
        );
        if (!mounted) return;
        if (!more) _pages.clear();
        _pages.add(page.url);
        _after = cursor.first;
        _next = cursor.last;
        items = await widget.db.articles(origin, widget.category);
      }
      if (mounted) setState(() => _rows = items);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _retryMore = more;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _article(Map item) async {
    try {
      final row = await widget.db.article(origin, item['link']);
      if (row == null) throw const FormatException('文章已变更');
      if ((row['content'] ?? '').isEmpty && (widget.source['ruleContent'] ?? '').trim().isNotEmpty) {
        try {
          final content = await articleText(widget.source, row);
          if (content.isNotEmpty) {
            await widget.db.articleContent(widget.source, row['link'], content);
            row['content'] = content;
          }
        } catch (e) {
          if (mounted) _message(context, '正文提取失败，显示摘要或原文。$e');
        }
      }
      if (!mounted) return;
      await openWeb(context, widget.db, row['title'], row['link'], article: row, onImport: widget.onImport);
      if (mounted) await _load();
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  late int _style = widget.source['articleStyle'] ?? 0;

  Future<void> _action(String action) async {
    try {
      if (action == '浏览记录') return await _push(context, _FeedArchive(db: widget.db, onImport: widget.onImport));
      if (action == '登录') return await showSourceLogin(context, widget.source);
      final clear = action == '清空文章缓存';
      if (clear) {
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
      }
      if (_loading) return;
      setState(() => _loading = true);
      try {
        await widget.db.articleSettings(widget.source, _style, clear: clear);
        if (!mounted) return;
        if (clear) {
          _rows = [];
          _pages.clear();
          _after = null;
          _next = null;
          _error = null;
        } else {
          _style = _style == 0 ? 1 : _style == 1 ? 2 : 0;
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Widget _item(BuildContext context, int index) {
    if (index == _rows.length) {
      return TextButton(onPressed: () => _load(more: true), child: const Text('下一页'));
    }
    final row = _rows[index];
    final String? link = row['image'];
    final image = link == null ? null : _FeedImage(widget.source, link);
    final title = Text(row['title'], maxLines: 2, overflow: TextOverflow.ellipsis,
        style: row['read'] == true ? TextStyle(color: Theme.of(context).hintColor) : null);
    final date = Text(row['date'], maxLines: 1, overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall);
    if (_style != 1 && _style != 2) {
      return InkWell(
        onTap: () => _article(row),
        child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
          Expanded(child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                DefaultTextStyle.merge(style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), child: title),
                Text(row['date'], maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
              ]),
          )),
          if (image != null) ...[const SizedBox(width: 16), SizedBox(width: 94, height: 68, child: image)],
        ])),
      );
    }
    return InkWell(
      onTap: () => _article(row),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_style == 2)
            Expanded(child: image ?? const Icon(Icons.image_outlined))
          else if (image != null)
            SizedBox(height: 220, child: image),
          const SizedBox(height: 8),
          title,
          date,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.source['sourceName']),
      bottom: widget.tabs.length < 2 ? null : TabBar(
        isScrollable: true, tabs: [for (final name in widget.tabs) Tab(text: name)],
      ),
      actions: [
        IconButton(tooltip: '刷新', onPressed: () => _load(refresh: true), icon: const Icon(Icons.refresh)),
        PopupMenuButton<String>(
          enabled: !_loading,
          onSelected: _action,
          itemBuilder: (_) => [
            for (final label in ['切换布局', '浏览记录', '登录', '清空文章缓存'])
              PopupMenuItem(value: label, child: Text(label)),
          ],
        ),
      ],
    ),
    body: Column(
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
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 356),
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

class _FeedArchive extends StatefulWidget {
  const _FeedArchive({required this.db, required this.onImport});
  final Future<void> Function(String) onImport;
  final Library db;
  @override
  State<_FeedArchive> createState() => _FeedArchiveState();
}

class _FeedArchiveState extends State<_FeedArchive> {
  late Future<List<Map>> _rows = _load();

  Future<List<Map>> _load() => widget.db.rssHistory();

  Future<void> _open(Map row) async {
    try {
      if (!mounted) return;
      final String link = row['record'] ?? row['link'];
      await openWeb(context, widget.db, row['title'] ?? link, link, onImport: widget.onImport);
      if (mounted) {
        setState(() {
          _rows = _load();
        });
      }
    } catch (error) {
      if (mounted) _message(context, error);
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确定清空浏览记录？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
        ],
      ),
    );
    if (confirmed != true) return;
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('浏览记录'),
      actions: [IconButton(tooltip: '清空', onPressed: _clear, icon: const Icon(Icons.delete_outline))],
    ),
    body: FutureBuilder<List<Map>>(
      future: _rows,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snapshot.requireData;
        if (rows.isEmpty) return const Center(child: Text('暂无记录'));
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final row = rows[i];
            return ListTile(
              title: Text(row['title'] ?? row['record']),
              subtitle: Text(row['group'] ?? row['record']),
              onTap: () => _open(row),
            );
          },
        );
      },
    ),
  );
}

bool sourceImportLink(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && uri.scheme == 'funread' && uri.userInfo.isEmpty &&
      {'import', 'source', 'booksource', 'rsssource'}.contains(uri.host) &&
      {'bookSource', 'rssSource'}.contains(importRoute(uri));
}

Future<void> openWeb(BuildContext context, Library db, String title, String url, {
  Map? article, Future<void> Function(String)? onImport,
}) async {
  final uri = sourceUri(url);
  final saved = article == null ? null : await db.favorite(article['origin'], url);
  if (!context.mounted) return;
  await db.readArticle(url, title);
  if (context.mounted) {
    await _push(context, _WebPage(db: db, uri: uri, title: title, article: article, starred: saved != null, onImport: onImport));
  }
}

class _WebPage extends StatefulWidget {
  const _WebPage({
    required this.db,
    required this.uri,
    required this.title,
    required this.article,
    required this.starred,
    this.onImport,
  });
  final Future<void> Function(String)? onImport;
  final Library db;
  final Uri uri;
  final String title;
  final Map? article;
  final bool starred;
  @override
  State<_WebPage> createState() => _WebPageState();
}

class _WebPageState extends State<_WebPage> {
  WebViewController? _controller;
  late bool _starred = widget.starred;
  bool _saving = false, _canBack = false;
  late final String _body = articleBody(widget.article);
  late final _parts = articleSpeech(_body);
  Narration? _voice;
  FlutterTts? _tts;
  int _part = 0, _generation = 0;
  bool _speaking = false;

  void _pause() {
    _generation++;
    _tts?.stop();
    _speaking = false;
  }

  void _stop() {
    _pause();
    _voice?.close();
    _voice = null;
    _part = 0;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Future<void> _read() async {
    if (_speaking) return;
    final request = ++_generation;
    setState(() => _speaking = true);
    try {
      if (_parts.isEmpty) throw const FormatException('没有可朗读的文字');
      final voice = _voice ??= Narration(
        onPause: () => setState(_pause),
        play: _read,
        stop: () => setState(_stop),
        skip: (step) {
          final next = _part + step;
          if (next < 0 || next >= _parts.length) return;
          _pause();
          _part = next;
          _read();
        },
      );
      await voice.resume();
      if (!mounted || request != _generation) return;
      voice.chapter({'name': widget.uri.host, 'author': ''}, {'title': widget.title, 'url': widget.uri.toString()});
      final tts = _tts ??= FlutterTts();
      await tts.awaitSpeakCompletion(true);
      while (mounted && request == _generation && _part < _parts.length) {
        final ok = await tts.speak(_parts[_part]);
        if (!mounted || request != _generation) return;
        if (ok != 1) throw const FormatException('请检查系统语音引擎');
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
    if (_body.isEmpty) _web(widget.uri);
  }

  Future<void> _web(Uri uri) async {
    _stop();
    try {
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.disabled);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (mounted && request.isMainFrame && widget.onImport != null && sourceImportLink(request.url)) {
              unawaited(widget.onImport!(request.url));
              return NavigationDecision.prevent;
            }
            try {
              sourceUri(request.url);
              return NavigationDecision.navigate;
            } on FormatException {
              return NavigationDecision.prevent;
            }
          },
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onPageFinished: (_) async {
            final back = await web.canGoBack();
            if (mounted) setState(() => _canBack = back);
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) setState(() => _error = error.description);
          },
        ),
      );
      if (!mounted) return;
      setState(() {
        _controller = web;
        _error = null;
      });
      await web.loadRequest(uri);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _star() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (_starred) {
        await widget.db.removeFavorite(widget.article!);
      } else {
        await widget.db.starArticle(widget.article!['origin'], widget.article!['link']);
      }
      if (mounted) setState(() => _starred = !_starred);
    } catch (error) {
      if (mounted) _message(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = _controller;
    return PopScope(
      canPop: !_canBack,
      onPopInvokedWithResult: (done, _) {
        if (!done && web != null) web.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            if (widget.article != null)
              IconButton(
                tooltip: _starred ? '取消收藏' : '收藏',
                onPressed: _saving ? null : _star,
                icon: Icon(_starred ? Icons.star : Icons.star_border),
              ),
            if (web == null && _body.isNotEmpty)
              IconButton(
                tooltip: '阅读原文',
                onPressed: () => _web(widget.uri),
                icon: const Icon(Icons.open_in_browser),
              ),
            if (web == null && _body.isNotEmpty)
              IconButton(
                tooltip: _speaking ? '暂停朗读' : '朗读',
                icon: Icon(_speaking ? Icons.pause : Icons.record_voice_over),
                onPressed: _speaking ? () => _voice?.pause() : _read,
              ),
            PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == '停止朗读') {
                  setState(_stop);
                  return;
                }
                try {
                  final link = sourceUri(await web?.currentUrl() ?? widget.uri.toString()).toString();
                  if (action == '分享') {
                    await SharePlus.instance.share(ShareParams(text: '${widget.title}\n$link'));
                  } else {
                    await Clipboard.setData(ClipboardData(text: link));
                  }
                } catch (error) {
                  if (context.mounted) _message(context, error);
                }
              },
              itemBuilder: (_) => [
                for (final label in ['复制链接', '分享', if (_voice != null) '停止朗读'])
                  PopupMenuItem(value: label, child: Text(label)),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      TextButton(onPressed: () => _web(widget.uri), child: const Text('重试')),
                    ],
                  ),
                )
              : web != null
              ? Column(
                  children: [
                    if (_progress < 100) LinearProgressIndicator(value: _progress / 100),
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
                      baseUrl: widget.uri,
                      factoryBuilder: DocumentFactory.new,
                      onTapUrl: (url) async {
                        try {
                          if (widget.onImport != null && sourceImportLink(url)) {
                            await widget.onImport!(url);
                          } else {
                            await _web(sourceUri(url, widget.uri));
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
