import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dynamic_icon_plus/flutter_dynamic_icon_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'package:receive_intent/receive_intent.dart';
import 'package:uri_content/uri_content.dart';

import 'api.dart';
import 'edit_book.dart';
import 'library_backup.dart';
import 'library_audio.dart';
import 'library_manga.dart';
import 'library_offline.dart';
import 'library_pdf.dart';
import 'library_reader.dart';
import 'library_rules.dart';
import 'library_sources.dart';
import 'library_web.dart';
import 'photo.dart';
import 'qr_actions.dart';
import 'reader_cover.dart';
import 'reader_theme.dart';
import 'rule_subscriptions.dart';
import 'shelf.dart';
import 'source_reader.dart';
import 'welcome.dart';

part 'library_shelf.dart';
part 'library_intents.dart';

const _assets = 'android/app/src/main/assets';
const _cover = 'assets/image_cover_default.jpg';

class LibraryHome extends StatefulWidget {
  const LibraryHome({super.key});

  @override
  State<LibraryHome> createState() => _LibraryHomeState();
}

class _LibraryHomeState extends State<LibraryHome> {
  StreamSubscription<Intent?>? _intents;
  final _refreshing = <String>{};
  final _covers = <(String, String), Future<Uint8List>>{};
  bool _handling = false;
  Library? _library;
  final _pages = PageController();
  final _scroll = ScrollController();
  StreamSubscription<Set<String>>? _changes;
  late Directory _directory;
  late File _settings;
  Map<String, dynamic> _options = {};
  Future<void> _saving = Future.value();
  bool _welcoming = true;
  File? _background;
  String get _period => _options['night'] == true ? 'night' : 'day';
  Map<String, dynamic> _labels = {};
  String _label(String key, String fallback) => _labels[key] ?? fallback;
  int _selected = 0;
  int _request = 0;
  List<Map> _groups = [];
  List? _items;
  String? _error;
  bool _importing = false, _reading = false;

  int get _group => _options['group'] ?? -1;
  int get _sort => _options['sort'] ?? 0;
  int get _layout => _options['layout'] ?? 0;
  Library get db => _library!;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _request++;
    _intents?.cancel();
    _changes?.cancel();
    _library?.close();
    _scroll.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _save(String key, Object value) {
    setState(() => _options[key] = value);
    final text = jsonEncode(_options);
    return _saving = _saving
        .then((_) async {
          final file = await File('${_settings.path}.tmp').writeAsString(text, flush: true);
          await file.rename(_settings.path);
        })
        .catchError(_report);
  }

  void _report(Object error) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
  }

  Future<void> _open() async {
    try {
      final support = await getApplicationSupportDirectory();
      if (!mounted) return;
      final locale = Localizations.localeOf(context);
      final language = locale.languageCode == 'zh' && ['TW', 'HK'].contains(locale.countryCode)
          ? 'zh_${locale.countryCode}'
          : locale.languageCode;
      _labels = jsonDecode(await rootBundle.loadString('assets/strings/$language.json'));
      _settings = File('${support.path}/preferences.json');
      if (await _settings.exists()) _options = jsonDecode(await _settings.readAsString());
      if (!mounted) return;
      final image = File('${support.path}/welcome-$_period');
      final custom = await image.exists();
      if (!mounted) return;
      setState(() {
        _error = null;
        _background = custom ? image : null;
      });
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      setState(() => _welcoming = false);
      if (_options['privacy'] != true) {
        final title = _label('privacy_policy', '用户隐私与协议');
        final refuse = _label('refuse', '拒绝');
        final accept = _label('agree', '同意');
        final content = await rootBundle.loadString('$_assets/privacyPolicy.md');
        if (!mounted) return;
        final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(content)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(refuse)),
              TextButton(onPressed: () => Navigator.pop(context, true), child: Text(accept)),
            ],
          ),
        );
        if (!mounted) return;
        if (accepted != true) {
          await SystemNavigator.pop();
          return;
        }
        await _save('privacy', true);
      }
      _directory = Directory('${Platform.isAndroid ? support.parent.path : support.path}/databases');
      final store = await Library.open(_directory.path, Platform.localeName);
      if (!mounted) {
        await store.close();
        return;
      }
      unawaited(cleanMedia(store).catchError(_report));
      _library = store;
      if (_options['defaultFeeds'] != true) {
        final data = await rootBundle.loadString('$_assets/defaultData/rssSources.json');
        await db.importSources(true, false, (jsonDecode(data) as List).cast<Map>());
        if (!mounted) return;
        await _save('defaultFeeds', true);
        if (!mounted) return;
      }
      if (_options['defaultDict'] != true) {
        final existing = await db.rules('dictRules');
        if (existing.isEmpty) {
          for (final (name, url, selector) in const [
            ('海词中文', 'https://hanyu.dict.cn/{{key}}', '#cy@text'),
            ('海词英文', 'https://apii.dict.cn/mini.php?q={{key}}', 'body@text'),
            ('百度汉语', 'https://dict.baidu.com/s?wd={{key}}', '#poem-list-items@text'),
          ]) {
            await db.saveRule(false, null, {'name': name, 'urlRule': url, 'showRule': selector});
          }
        }
        if (!mounted) return;
        await _save('defaultDict', true);
        if (!mounted) return;
      }
      _changes = db.changes.listen((tables) {
        if (!_reading &&
            !_importing &&
            _refreshing.isEmpty &&
            (tables.contains('books') || tables.contains('book_groups')))
          _reload();
      });
      await _reload();
      if (mounted && _error == null && await _listen()) return;
      if (mounted && _error == null && _options['defaultToRead'] == true) {
        final book = await db.lastRead();
        if (mounted && book != null) await _read(book['bookUrl']);
      }
    } catch (error) {
      await _intents?.cancel();
      await _changes?.cancel();
      await _library?.close();
      _library = null;
      if (mounted) setState(() => _error = error.toString());
    }
  }

  void _loadingBooks(List<String> urls, bool loading) => setState(() {
    if (loading) {
      _refreshing.addAll(urls);
    } else {
      _refreshing.removeAll(urls);
    }
  });

  Future<void> _reload() async {
    final request = ++_request;
    try {
      final groups = await db.groups();
      if (!mounted || request != _request) return;
      if (!groups.any((row) => row['groupId'] == _group)) _options.remove('group');
      final items = await db.shelf({
        'group': _group,
        'sort': _groupSort(groups),
        'folders': false,
        'showTime': _options['time'] != false,
        'showUnread': _options['unread'] != false,
      });
      if (!mounted || request != _request) return;
      setState(() {
        _error = null;
        _groups = groups;
        _items = items;
      });
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error.toString());
    }
  }

  Future<void> _importArchive(XFile file) async {
    final parent = await Directory('${_directory.path}/books').create(recursive: true);
    final temp = await parent.createTemp();
    try {
      final path = '${temp.path}/archive';
      await file.saveTo(path);
      final entries = await db.unpack(path);
      if (entries.isEmpty) throw const FormatException('压缩包内没有可导入的电子书');
      if (!mounted || !await _confirm('导入压缩包内的 ${entries.length} 本书？')) return;
      for (final row in entries) {
        if (!mounted) return;
        try {
          await importPrivateBook(db, _directory, row[1], (target) async {
            await File('${temp.path}/entries/${row[0]}').copy(target);
          });
        } catch (error) {
          _report('${row[1]}  $error');
        }
      }
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final files = await openFiles(
        acceptedTypeGroups: [
          const XTypeGroup(label: '电子书', extensions: [...bookExtensions, ...archiveExtensions]),
        ],
      );
      for (final file in files) {
        if (!mounted) return;
        try {
          if (archiveExtensions.contains(file.name.split('.').last.toLowerCase())) {
            await _importArchive(file);
          } else {
            await importPrivateBook(db, _directory, file.name, file.saveTo);
          }
        } catch (error) {
          _report('${file.name}  $error');
        }
      }
    } catch (error) {
      _report(error);
    } finally {
      if (mounted) {
        setState(() => _importing = false);
        await _reload();
      }
    }
  }

  Future<void> _read(String url, {int? chapter, int? position}) async {
    if (!mounted) return;
    if (_reading) return;
    _reading = true;
    try {
      final book = await db.book(url);
      if (book == null) throw const FormatException('书籍已删除');
      if (!mounted) return;
      final int type = book['type'];
      final Widget page;
      if (book['origin'] == 'loc_book' && url.endsWith('.pdf')) {
        page = LibraryPdf(db: db, book: book, chapter: chapter);
      } else if (type & 32 != 0) {
        page = LibraryAudio(library: db, url: url, chapter: chapter, position: position, colors: _colors);
      } else if (type & 64 != 0) {
        page = LibraryManga(
          library: db,
          url: url,
          chapter: chapter,
          position: position,
          flags: _options['mangaFlags'] ?? 0,
          onFlags: (value) => _save('mangaFlags', value),
        );
      } else {
        page = LibraryReader(
          library: db,
          url: url,
          chapter: chapter,
          position: position,
          recordTime: _options['record'] != false,
          fontSize: (_options['fontSize'] as num?)?.toDouble() ?? 20,
          onFontSize: (size) => _save('fontSize', size),
          style: _options['readingStyle'] ?? const {},
          onStyle: (settings) => _save('readingStyle', settings),
          dark: _period == 'night',
        );
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReaderTheme(config: _colors, child: page),
        ),
      );
    } catch (error) {
      _report(error);
    } finally {
      _reading = false;
      if (mounted) await _reload();
    }
  }

  Future<void> _info(String url) async {
    final book = await db.book(url);
    if (!mounted || book == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(book['name']), subtitle: Text([book['author'], book['originName']].join('  '))),
            if ((book['customIntro'] ?? book['intro'] ?? '').isNotEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(book['customIntro'] ?? book['intro'])),
            for (final action in [
              '阅读',
              '编辑书籍',
              '置顶',
              if (book['origin'] != 'loc_book') ...['换源', book['canUpdate'] == 1 ? '关闭更新' : '启用更新'],
              '分组',
              if (book['origin'] != 'loc_book') '更新目录',
              if ((book['type'] as int) & 8 != 0 && !url.endsWith('.pdf')) '离线、搜索与导出',
              if ((book['type'] as int) & 96 != 0) '媒体离线',
              '移出书架',
            ])
              ListTile(title: Text(action), onTap: () => Navigator.pop(context, action)),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case '阅读':
        await _read(url);
      case '置顶':
        await db.moveTop(url);
      case '分组':
        await _assign([book]);
      case '编辑书籍':
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => ReaderTheme(
              config: _colors,
              child: EditBookScreen(
                book: book,
                cover: (path, name, author) => _artwork(path, name, author, book['origin'], book['bookUrl']),
                pick: (local) => local ? _pickCover() : _chooseVersion(book, cover: true),
                save: (draft) => db.editMetadata(book, draft),
              ),
            ),
          ),
        );
      case '换源':
        final next = await _chooseVersion(book);
        if (next != null && mounted) await _read(next);
      case '启用更新':
      case '关闭更新':
        await db.updates([url], choice == '启用更新');
      case '媒体离线':
      case '离线、搜索与导出':
        final choice = await Navigator.push<(int, int)>(
          context,
          MaterialPageRoute(
            builder: (_) => ReaderTheme(
              config: _colors,
              child: OfflineBook(library: db, book: book),
            ),
          ),
        );
        if (mounted && choice != null) await _read(url, chapter: choice.$1, position: choice.$2);
      case '更新目录':
        final source = await db.source(false, book['origin']);
        final chapters = await onlineDirectory(source, book);
        await db.onlineBook(book, chapters, source['lastUpdateTime'], previous: book['lastCheckTime']);
        _report('目录已更新');
      case '移出书架':
        if (await _confirm('确定将《${book['name']}》移出书架？')) await db.removeBook(book);
    }
  }

  bool _userGroup(int id) => id > 0 || id == -9223372036854775808;

  Future<bool> _confirm(String message) async =>
      (await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确定')),
          ],
        ),
      )) ==
      true;

  Future<void> _editGroup([Map? group]) async {
    String name = group?['groupName'] ?? '';
    int sort = group?['bookSort'] ?? -1;
    bool refresh = group?['enableRefresh'] != 0;
    if (sort < -1 || sort >= _sorts.length) sort = -1;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(group == null ? '新建分组' : '编辑分组'),
        content: StatefulBuilder(
          builder: (_, update) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  autofocus: true,
                  onChanged: (s) => name = s,
                  decoration: const InputDecoration(labelText: '分组名称'),
                ),
                DropdownButton<int>(
                  isExpanded: true,
                  value: sort,
                  items: [
                    const DropdownMenuItem(value: -1, child: Text('跟随书架排序')),
                    for (final (i, label) in _sorts.indexed) DropdownMenuItem(value: i, child: Text(label)),
                  ],
                  onChanged: (v) => update(() => sort = v ?? -1),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('允许下拉更新'),
                  value: refresh,
                  onChanged: (v) => update(() => refresh = v),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (group != null && _userGroup(group['groupId']))
            TextButton(onPressed: () => Navigator.pop(context, 'delete'), child: const Text('删除')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('确定')),
        ],
      ),
    );
    if (!mounted) return;
    if (result == 'save') {
      await db.saveGroup(group, name.trim(), sort, refresh, group?['cover']);
    } else if (result == 'delete' && await _confirm('删除分组，保留组内书籍？')) {
      await db.removeGroup(group!);
    }
  }

  Future<void> _action(String method, [Object? value]) async {
    try {
      switch (method) {
        case 'read':
          await _read((value as Map)['key']);
        case 'info':
          await _info((value as Map)['key']);
        case 'tab':
          if (_scroll.hasClients) _scroll.jumpTo(0);
          await _save('group', (value as Map)['id']);
          await _reload();
        case 'editFolder':
          await _editGroup(_groups.singleWhere((g) => g['groupId'] == value));
        case 'refresh':
          await _refreshShelf();
        case 'item':
          switch (value) {
            case 0:
              await _search();
            case 1:
              await _import();
            case 2:
              await _editGroup();
            case 3:
              await _save('layout', (_layout + 1) % 4);
            case 4:
              await _sortBy();
            case 6:
              await _manage(groups: false);
            case 7:
              await _manage(groups: true);
            case 8:
              await _refreshShelf();
            case 5:
              await Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => ReaderTheme(
                    config: _colors,
                    child: OnlineSearch(library: db, read: _read),
                  ),
                ),
              );
          }
      }
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _sortBy() async {
    final sort = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('书架排序'),
        children: [
          for (final (id, label) in _sorts.indexed)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, id), child: Text(label)),
        ],
      ),
    );
    if (!mounted || sort == null) return;
    await _save('sort', sort);
    await _reload();
  }

  Future<void> _search() async {
    final url = await showSearch<String>(context: context, delegate: _BookSearch(db));
    if (mounted && url != null && url.isNotEmpty) await _read(url);
  }

  Widget _shelf(Map theme) => ShelfView(
    data: {
      'items': _items,
      'layout': _layout,
      'fast': true,
      'refresh': _groups.where((g) => g['groupId'] == _group).firstOrNull?['enableRefresh'] != 0,
      'group': _group,
      'folderTitle': '',
      'position': _groups.indexWhere((row) => row['groupId'] == _group).clamp(0, _groups.length),
      'tabs': [
        for (final row in _groups) {'id': row['groupId'], 'name': row['groupName']},
      ],
    },
    scroll: _scroll,
    loading: _refreshing,
    invoke: _action,
    onNextPage: () => _pages.jumpToPage(1),
    cover: (item) => _artwork(item['cover'], item['name'], item['author'], item['origin'], item['key']),
    config: {
      ...theme,
      'search': 0,
      'labels': {
        'empty': '书架暂无书籍，可从右上角菜单导入本地书籍',
        'title': _label('bookshelf', '书架'),
        'search': _label('search', '搜索'),
        'more': _label('more_options', '更多选项'),
        'cover': _label('img_cover', '封面'),
      },
      'actions': const {
        1: '导入本地书籍',
        2: '新建分组',
        3: '切换布局',
        4: '书架排序',
        5: '搜索网络书籍',
        6: '书架管理',
        7: '分组管理',
        8: '更新当前书架',
      },
    },
  );

  Future<void> _showText(String title, String file) async {
    final text = await rootBundle.loadString('$_assets/$file');
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: SelectableText(text)),
          ),
        ),
      ),
    );
  }

  Future<void> _records({bool bookmarks = false}) async {
    var sort = _options['recordSort'] as int? ?? 0;
    Future<List> load() async {
      if (!bookmarks) return (await db.records(sort, ''))['rows'];
      final sections = await db.allBookmarks();
      return [for (final section in sections) ...section['entries']];
    }

    var items = load();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (route) => StatefulBuilder(
          builder: (context, refresh) => Scaffold(
            appBar: AppBar(
              title: Text(bookmarks ? '全部书签' : '阅读记录'),
              actions: [
                if (!bookmarks)
                  PopupMenuButton<int>(
                    onSelected: (value) {
                      sort = value;
                      _save('recordSort', value);
                      refresh(() => items = load());
                    },
                    itemBuilder: (_) => [
                      for (final (i, title) in ['名称排序', '阅读时长排序', '阅读时间排序'].indexed)
                        PopupMenuItem(value: i, child: Text(title)),
                    ],
                  ),
              ],
            ),
            body: FutureBuilder<List>(
              future: items,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final rows = snapshot.requireData;
                if (rows.isEmpty) return const Center(child: Text('暂无记录'));
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final item = rows[index];
                    final String title = item[bookmarks ? 'bookName' : 'name'];
                    return ListTile(
                      title: Text(title),
                      subtitle: Text(
                        bookmarks
                            ? "${item['chapterName']}\n${item['bookText']}"
                            : "${item['date']}  ${item['time']}",
                      ),
                      onTap: () async {
                        final book = await db.named(title, item['bookAuthor']);
                        if (!mounted || !route.mounted) return;
                        if (book == null) {
                          _report('书架中未找到《$title》');
                          return;
                        }
                        await _read(book['bookUrl'], chapter: item['chapterIndex'], position: item['chapterPos']);
                        if (route.mounted) refresh(() => items = load());
                      },
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: '删除',
                        onPressed: () async {
                          if (!await _confirm('删除《$title》的${bookmarks ? '书签' : '阅读记录'}？')) return;
                          if (bookmarks) {
                            await db.removeMark(item['time']);
                          } else {
                            await db.removeRecord(title);
                          }
                          if (route.mounted) refresh(() => items = load());
                        },
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _backup() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ReaderTheme(
          config: _colors,
          child: BackupScreen(
            library: db,
            directory: _directory,
            settings: _options,
            onSettings: (values) async {
              if (!mounted || values.isEmpty) return;
              _options.addAll(values);
              await _save(values.keys.first, values.values.first);
              if (mounted) await _reload();
            },
          ),
        ),
      ),
    );
  }

  Future<void> _chooseWelcome(bool reset) async {
    final period = _period;
    try {
      final image = File('${_settings.parent.path}/welcome-$period');
      if (reset) {
        if (await image.exists()) await image.delete();
      } else {
        final selected = await openFile(
          acceptedTypeGroups: [
            const XTypeGroup(label: '启动图片', extensions: ['jpg', 'jpeg', 'webp', 'png']),
          ],
        );
        if (selected == null) return;
        if (await selected.length() > (20 << 20)) throw const FormatException('启动图片不能超过 20 MB');
        final temporary = File('${image.path}.tmp');
        await selected.saveTo(temporary.path);
        final picture = await decodeImageFromList(await temporary.readAsBytes());
        picture.dispose();
        await temporary.rename(image.path);
      }
      await FileImage(image).evict();
      _report(reset ? '已恢复默认启动图' : '新图片将在下次启动时生效');
    } catch (error) {
      _report(error);
    }
  }

  Future<void> _launcherIcon(bool light) async {
    try {
      await FlutterDynamicIconPlus.setAlternateIconName(iconName: light ? 'Launcher1' : 'DEFAULT');
      if (mounted) await _save('lightIcon', light);
    } catch (error) {
      _report(error);
    }
  }

  Widget _profile() => Scaffold(
    appBar: AppBar(
      title: Text(_label('my', '我的')),
      actions: [
        IconButton(
          onPressed: () => _showText('帮助', 'web/help/md/appHelp.md'),
          icon: const Icon(Icons.help_outline),
        ),
      ],
    ),
    body: ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.qr_code_scanner),
          title: Text(_label('camera_scan', '扫一扫')),
          onTap: _scan,
        ),
        ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('应用主题'), onTap: () => _theme()),
        ListTile(
          leading: const Icon(Icons.file_open_outlined),
          title: const Text('导入规则、来源或主题'),
          onTap: () async {
            try {
              final file = await openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(label: '配置', extensions: ['json', 'txt']),
                ],
              );
              if (file == null) return;
              if (await file.length() > 8 << 20) throw const FormatException('配置过大');
              await _importJson(await file.readAsString());
            } catch (error) {
              _report(error);
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.bookmarks_outlined),
          title: const Text('全部书签'),
          onTap: () => _records(bookmarks: true),
        ),
        ListTile(
          leading: const Icon(Icons.subscriptions_outlined),
          title: const Text('规则订阅'),
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => RuleSubscriptionsScreen(
                colors: _colors,
                load: () => db.rules('ruleSubs'),
                changes: db.changes,
                move: db.moveSubscription,
                save: (row, name, url, type) async {
                  if (name.trim().isEmpty) throw const FormatException('请填写名称');
                  sourceUri(url);
                  await db.saveSubscription(row, name, url, type);
                },
                delete: (row) async {
                  if (await _confirm('删除规则订阅「${row['name']}」？已导入的规则会保留。')) await db.deleteSubscription(row);
                },
                open: (row) async {
                  final (_, data) = await sourceDocument(row['url']);
                  await _importJson(data, expected: ['bookSource', 'rssSource', 'replaceRule'][row['type']]);
                },
              ),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.rule),
          title: const Text('规则管理'),
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => ReaderTheme(
                config: _colors,
                child: LibraryRules(library: db, colors: _colors),
              ),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.wifi),
          title: const Text('局域网 Web 服务'),
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => ReaderTheme(
                config: _colors,
                child: WebPanel(db: db, directory: _directory),
              ),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_sync_outlined),
          title: Text(_label('backup_restore', '备份与恢复')),
          onTap: _backup,
        ),
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(_label('read_record', '阅读记录')),
          onTap: () => _records(),
        ),
        SwitchListTile(
          title: const Text('记录阅读时长'),
          value: _options['record'] != false,
          onChanged: (v) => _save('record', v),
        ),
        SwitchListTile(
          title: const Text('夜间模式'),
          value: _options['night'] == true,
          onChanged: (v) => _save('night', v),
        ),
        SwitchListTile(
          title: const Text('启动时继续上次阅读'),
          value: _options['defaultToRead'] == true,
          onChanged: (v) => _save('defaultToRead', v),
        ),
        if (Platform.isAndroid)
          SwitchListTile(
            title: const Text('浅色桌面图标'),
            subtitle: const Text('应用退出后更换'),
            value: _options['lightIcon'] == true,
            onChanged: _launcherIcon,
          ),
        ExpansionTile(
          title: Text(_period == 'night' ? '夜间启动图' : '日间启动图'),
          children: [
            ListTile(
              title: const Text('选择图片'),
              onTap: () => _chooseWelcome(false),
              trailing: TextButton(onPressed: () => _chooseWelcome(true), child: const Text('恢复默认')),
            ),
            for (final entry in const {'Title': '显示标题', 'Logo': '显示图标'}.entries)
              SwitchListTile(
                title: Text(entry.value),
                value: _options['$_period${entry.key}'] != false,
                onChanged: (value) => _save('$_period${entry.key}', value),
              ),
          ],
        ),
        for (final setting in const {'unread': '显示未读章节数', 'time': '显示更新时间'}.entries)
          SwitchListTile(
            title: Text(setting.value),
            value: _options[setting.key] != false,
            onChanged: (v) async {
              await _save(setting.key, v);
              if (mounted) await _reload();
            },
          ),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('隐私政策'),
          onTap: () => _showText('隐私政策', 'privacyPolicy.md'),
        ),
      ],
    ),
  );

  Map<String, int> get _colors {
    final dark = _options['night'] == true;
    return {
      'primary': dark ? 0xff1e2640 : 0xff2435c8,
      'accent': dark ? 0xff5e8bff : 0xff105ffa,
      'background': dark ? 0xff161b29 : 0xfff6f7fb,
      'text': dark ? 0xffeeeeee : 0xff212121,
      'secondary': dark ? 0xffbdbdbd : 0xff737373,
      ...Map<String, int>.from(_options[dark ? 'nightPalette' : 'dayPalette'] ?? const {}),
      'divider': dark ? 0xff444444 : 0xffe3e3e3,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!),
              TextButton(onPressed: _library == null ? _open : _reload, child: Text(_label('retry', '重试'))),
            ],
          ),
        ),
      );
    }
    if (_welcoming) {
      final title = _label('app_name', 'FunRead');
      Widget welcome({bool custom = false}) => WelcomeScreen(
        title: title,
        accent: Color(_colors['accent']!),
        showText: !custom || _options['${_period}Title'] != false,
        showIcon: !custom || _options['${_period}Logo'] != false,
      );
      return Material(
        color: Color(_colors['background']!),
        child: _background == null
            ? welcome()
            : Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(
                    _background!,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, _, _) =>
                        Stack(fit: StackFit.expand, children: [child, welcome(custom: true)]),
                    cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                    errorBuilder: (_, _, _) => welcome(),
                  ),
                ],
              ),
      );
    }
    if (_items == null) return const Material(child: Center(child: CircularProgressIndicator()));
    final theme = _colors;
    return ReaderTheme(
      config: theme,
      child: PopScope(
        canPop: _selected == 0,
        onPopInvokedWithResult: (done, _) {
          if (!done && _pages.hasClients) _pages.jumpToPage(0);
        },
        child: Scaffold(
          body: Stack(
            children: [
              PageView(
                controller: _pages,
                onPageChanged: (index) => setState(() => _selected = index),
                children: [
                  _shelf(theme),
                  LibrarySources(library: db, rss: false, read: _read),
                  LibrarySources(library: db, rss: true, read: _read),
                  _profile(),
                ],
              ),
              if (_importing) const SafeArea(child: LinearProgressIndicator()),
            ],
          ),
          bottomNavigationBar: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            currentIndex: _selected,
            selectedItemColor: Color(theme['accent']!),
            onTap: (index) {
              if (index == 0 && _selected == 0 && _scroll.hasClients) _scroll.jumpTo(0);
              _pages.jumpToPage(index);
            },
            items: [
              BottomNavigationBarItem(
                icon: const Icon(Icons.library_books_outlined),
                label: _label('bookshelf', '书架'),
              ),
              BottomNavigationBarItem(icon: const Icon(Icons.explore_outlined), label: _label('discovery', '发现')),
              BottomNavigationBarItem(icon: const Icon(Icons.rss_feed), label: _label('rss', '订阅')),
              BottomNavigationBarItem(icon: const Icon(Icons.person_outline), label: _label('my', '我的')),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookSearch extends SearchDelegate<String> {
  _BookSearch(this.db) : super(searchFieldLabel: '搜索书名或作者');
  final Library db;

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget buildLeading(BuildContext context) => BackButton(onPressed: () => close(context, ''));

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) => FutureBuilder<List<Map>>(
    future: query.isEmpty ? db.history() : db.search(query),
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
      final rows = snapshot.data ?? const [];
      if (rows.isEmpty) return const Center(child: Text('暂无结果'));
      return ListView.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final item = rows[i];
          if (item.containsKey('word')) {
            return ListTile(
              leading: const Icon(Icons.history),
              title: Text(item['word']),
              onTap: () => query = item['word'],
            );
          }
          return ListTile(
            title: Text(item['name']),
            subtitle: Text(item['author']),
            onTap: () async {
              if (query.trim().isNotEmpty) await db.saveQuery(query.trim());
              if (context.mounted) close(context, item['bookUrl']);
            },
          );
        },
      );
    },
  );
}
