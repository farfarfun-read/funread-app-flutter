part of 'library_home.dart';

const _sorts = ['最近阅读', '最新更新', '书名', '手动排序', '最近阅读或更新', '作者'];

List<Map> shelfList(Iterable<Map> books) => [
  for (final book in books)
    {
      'name': book['name'],
      'author': book['author'] ?? '',
      'intro': ?((book['customIntro'] ?? '').isEmpty ? book['intro'] : book['customIntro']),
    },
];

Future<void> exportBookshelf(BuildContext context, Map colors, List<Map> books,
    Future<bool> Function(String) confirm, {List<String>? order}) async {
  // Only entries shown in the current group belong to this export. The
  // management page already supplies its selection in display order.
  if (order != null) {
    final byUrl = {for (final row in books) row['bookUrl']: row};
    books = [for (final url in order) ?byUrl[url]];
  }
  final data = shelfList(books);
  if (data.isEmpty) throw const FormatException('当前书架没有可导出的书籍');
  if (!await confirm('导出 ${data.length} 本书的书名、作者和简介？不包含正文和阅读进度。') || !context.mounted) return;
  await exportJson(context, colors, 'bookshelf.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
}

Future<void> exportUsedBookSources(BuildContext context, Map colors, Library db,
    Future<bool> Function(String) confirm) async {
  final rows = await db.usedBookSources();
  if (rows.isEmpty) throw const FormatException('书架中没有可导出的书源');
  if (!context.mounted || !await confirm('导出所有书籍使用的 ${rows.length} 个书源？书源规则中可能包含私有网址或请求头，请谨慎分享。')) return;
  final published = await db.publishedSources('bookSource', rows);
  if (context.mounted) await exportJson(context, colors, 'bookSource.json', sourceExportJson(published));
}

Set<(String, String)> shelfTitles(List rows) {
  final titles = <(String, String)>{};
  for (final row in rows) {
    if (row is! Map || row['name'] is! String || (row['author'] ?? '') is! String) {
      throw const FormatException('书单需要书名和作者');
    }
    final String name = row['name'].trim(), author = (row['author'] ?? '').trim();
    if (name.length > 512 || author.length > 512) throw const FormatException('书名或作者过长');
    if (name.isNotEmpty) titles.add((name, author));
  }
  return titles;
}

Future<List?> readShelfList(String text, Future<bool> Function(String origin) confirm, {
  Future<String> Function(String url) fetch = sourceJson,
}) async {
  final seen = <String>{};
  for (;;) {
    if (text.length > 8 << 20) throw const FormatException('书单过大');
    text = text.trim();
    if (text.startsWith('[')) {
      try {
        return jsonDecode(text) as List;
      } on FormatException {
        throw const FormatException('书单 JSON 格式无效');
      }
    }
    final Uri url;
    try {
      url = sourceUri(text);
    } on FormatException {
      throw const FormatException('请选择 JSON 数组格式的书单或 HTTP(S) 地址');
    }
    if (!seen.add(url.removeFragment().toString()) || seen.length > 6) {
      throw const FormatException('书单地址循环或层级过多');
    }
    if (!await confirm(url.origin)) return null;
    try {
      text = await fetch(url.toString());
    } on Exception {
      throw const FormatException('书单下载失败');
    }
  }
}

class ShelfImport {
  final _requests = SourceRequestGroup();
  bool stopped = false;
  int added = 0, ungrouped = 0;
  int changed = 0, existing = 0, failed = 0;

  void stop() {
    stopped = true;
    _requests.cancel();
  }

  Future<void> addUrls(Library db, Iterable<String> urls, {
    required ValueChanged<int> progress,
    required Future<bool> Function(Map previous, SourcePick next) switchBook,
  }) => _requests.run(() async {
    final sources = await db.allSources(false);
    // URL additions are ordered. Two successive URLs may refer to editions
    // of the same book, in which case the latter migrates the former.
    for (final url in urls) {
      if (stopped) return;
      try {
        final target = sourceUri(url);
        if (await db.book(url) != null) {
          existing++;
          continue;
        }
        final row = await bookSourceForUrl(target, sources);
        if (row == null) throw const FormatException('未找到匹配的已启用书源');
        final root = Uri.tryParse(row['bookSourceUrl']);
        final sameOrigin = root != null && root.host.isNotEmpty &&
            const {'https', 'http'}.contains(root.scheme) && root.origin == target.origin;
        final source = await db.runtimeSource(row, session: sameOrigin);
        if (stopped) return;
        if (!sameOrigin) source.remove('header');
        final book = await onlineDetails(source, {
          'bookUrl': url, 'origin': source['bookSourceUrl'], 'originName': source['bookSourceName'], 'author': '',
        });
        if (stopped) return;
        if ((book['name'] ?? '').trim().isEmpty) throw const FormatException('未解析到书名');
        final previous = await db.named(book['name'], book['author']);
        if (stopped) return;
        if (previous == null) {
          await db.addShelfBook(source, book);
          added++;
        } else if (previous['origin'] == 'loc_book' || savedWebFile(previous) ||
            (previous['type'] as int) & (256 | 1024) != 0 || source['bookSourceType'] == 3) {
          existing++;
        } else {
          final chapters = await onlineDirectory(source, book);
          if (stopped) return;
          if (await switchBook(previous, (source: source, book: book, chapters: chapters, content: null))) {
            changed++;
          } else {
            existing++;
          }
        }
        if (!stopped) progress(added + existing + changed);
      } on Exception {
        if (!stopped) failed++;
      }
    }
  });

  Future<void> run(Library db, Set<(String, String)> titles, List<Map> sources, {
    int? group, List<Map> groups = const [],
  }) async {
    // Titles share the configured worker limit. For each title the first
    // exact match wins in source order, regardless of response speed.
    final pending = titles.iterator;
    Future<void> worker() async {
      while (!stopped && pending.moveNext()) {
        final (name, author) = pending.current;
        for (final row in sources) {
          if (stopped) return;
          try {
            final source = await db.runtimeSource(row);
            if (stopped) return;
            final hits = await onlineResults(source, source['searchUrl'], key: name);
            if (stopped) return;
            final book = hits.where((hit) => hit['name'] == name && (hit['author'] ?? '') == author).firstOrNull;
            if (book == null) continue;
            await db.addShelfBook(source, book);
            added++;
            if (group != null) {
              try {
                final saved = await db.book(book['bookUrl']);
                if (saved == null || saved['origin'] != book['origin'] ||
                    saved['name'] != name || (saved['author'] ?? '') != author) {
                  throw const FormatException('书籍已变更');
                }
                await db.assignGroups([saved], groups, group, true);
              } on Exception {
                ungrouped++;
              }
            }
            break;
          } on Exception {
            continue;
          }
        }
      }
    }
    await Future.wait(List.generate(db.sourceWorkers(titles.length), (_) => _requests.run(worker)));
  }
}

Future<Map?> bookSourceForUrl(Uri target, List<Map> sources) async {
  final enabled = sources.where((row) => row['enabled'] == 1);
  for (final row in enabled) {
    if (row['bookSourceUrl'] == target.origin) return row;
  }
  final patterns = [
    for (final row in enabled)
      if (row['bookUrlPattern'] case final String pattern when pattern.trim().isNotEmpty && pattern != 'NONE') row,
  ];
  if (patterns.isEmpty) return null;
  final url = target.toString();
  return evaluateSource<Map?>(const {}, (_) {
    for (final row in patterns) {
      try {
        if (matchesBookUrl(row['bookUrlPattern'], url)) return row;
      } on FormatException {
        continue;
      }
    }
    return null;
  });
}

extension _ShelfActions on _LibraryHomeState {
  Future<void> _shelfSettings() async {
    final draft = await showDialog<Int32List>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (_) => SafeArea(child: ShelfSettingsPanel(config: {
        ..._colors, 'card': _colors['background'],
        'values': Int32List.fromList([
          _folders ? 1 : 0, _layout, _sort, _options['unread'] != false ? 1 : 0,
          for (final key in ['time', 'waitCount', 'fast']) _options[key] == true ? 1 : 0,
        ]),
        'groups': ['标签', '文件夹'],
        'layouts': [
          _label('layout_list', '列表'),
          for (var n = 3; n <= 6; n++) _label('layout_grid$n', '网格$n列'),
        ],
        'sorts': [for (final (i, name) in _sorts.indexed) _label('bookshelf_px_$i', name)],
        'switches': [
          _label('show_unread', '显示未读标志'), _label('show_last_update_time', '显示上次更新时间'),
          _label('show_wait_up_count', '显示等待更新数量'), _label('show_bookshelf_fast_scroller', '显示快速滚动条'),
        ],
        'labels': {
          'title': _label('bookshelf_layout', '书架布局'), 'group': _label('group_style', '分组样式'),
          'view': _label('view', '视图'), 'sort': _label('sort', '排序'),
          'ok': MaterialLocalizations.of(context).okButtonLabel, 'cancel': _label('cancel', '取消'),
        },
      })),
    );
    if (draft == null || !mounted) return;
    final folders = draft[0] == 1;
    if (_folders != folders) _options.remove('group');
    _options.addAll({
      'folders': folders, 'sort': draft[2], 'unread': draft[3] == 1,
      'time': draft[4] == 1, 'waitCount': draft[5] == 1, 'fast': draft[6] == 1,
    });
    await _save('layout', draft[1]);
    if (mounted) await _reload();
  }

  Future<String?> _shelfInput({required bool list}) {
    var input = '';
    return showDialog<String>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (dialog) => readerAlert(_colors,
        list ? _label('import_bookshelf', '导入书单') : _label('add_book_url', '添加书籍网址'),
        SingleChildScrollView(child: TextField(
          autofocus: true,
          maxLines: null,
          onChanged: (text) => input = text.trim(),
          decoration: InputDecoration(hintText: list ? 'url/json' : 'url'),
        )), [
          if (list) TextButton(onPressed: () => Navigator.pop(dialog, ''), child: Text(_label('select_file', '选择文件'))),
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_label('dialog_cancel', '取消'))),
          TextButton(onPressed: () {
            if (input.isNotEmpty) Navigator.pop(dialog, input);
          }, child: Text(_label('dialog_confirm', '确定'))),
        ],
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      ),
    );
  }

  Future<void> _addByUrl() async {
    if (_importing) return;
    final text = await _shelfInput(list: false);
    if (text == null || !mounted || text.isEmpty || _importing) return;
    final urls = const LineSplitter().convert(text).map((line) => line.trim()).where((s) => s.isNotEmpty);
    final batch = _shelfImport = ShelfImport();
    final progress = ValueNotifier(0);
    final navigator = Navigator.of(context);
    final route = DialogRoute<void>(context: context, barrierColor: const Color(0x99000000), builder: (dialog) => PopScope(
      canPop: false, onPopInvokedWithResult: (done, _) { if (!done) batch.stop(); },
      child: Center(child: Material(color: Color(_colors['background']!), elevation: 8,
        child: ValueListenableBuilder<int>(valueListenable: progress, builder: (_, count, _) =>
            waitMessage(dialog, count == 0 ? '添加中...' : '添加中... ($count)',
              Color(_colors['text']!), Color(_colors['accent']!))))),
    ));
    unawaited(navigator.push(route));
    _setImporting(true);
    try {
      await batch.addUrls(db, urls, progress: (count) => progress.value = count, switchBook: (previous, pick) async {
        final url = previous['bookUrl'];
        final cached = (await db.cachedPages(url)).isNotEmpty || (await db.mediaList(url)).isNotEmpty;
        final type = (previous['type'] as int) & 488 != sourceBookType(pick.source);
        if (!mounted || batch.stopped) return false;
        if (cached || type) {
          final lost = [if (cached) '清除原离线缓存', if (type) '更改书籍类型'].join('和');
          if (!await _confirm('《${previous['name']}》已在书架，切换至新网址会$lost，是否继续？')) return false;
        }
        return mounted && !batch.stopped && await _changeSource(previous, chosen: pick) != null;
      });
    } finally {
      if (route.isActive) navigator.removeRoute(route);
      progress.dispose();
      _shelfImport = null;
      if (mounted) {
        _setImporting(false);
        if (batch.changed > 0) await cleanMedia(db);
        await _reload();
        if (mounted && !batch.stopped) {
          _report(batch.added + batch.existing + batch.changed > 0 ? _label('success', '成功') : '添加网址失败');
        }
      }
    }
  }

  Future<void> _exportList([List<Map>? selected]) async {
    final order = selected == null ? <String>[
      for (final item in _items ?? const []) if (item['key'] case final String url) url,
    ] : null;
    final books = selected ?? await db.books();
    if (mounted) await exportBookshelf(context, _colors, books, _confirm, order: order);
  }

  Future<void> _pickList() async {
    if (_importing) return;
    final value = await _shelfInput(list: true);
    if (!mounted || value == null) return;
    var text = value;
    if (text.isEmpty) {
      final file = await pickJsonFile(context, _colors);
      if (file == null || !mounted) return;
      if (await file.length() > 8 << 20) throw const FormatException('书单过大');
      text = await sharedJsonDocument(await file.readAsBytes());
    }
    final data = await readShelfList(text, (origin) async => mounted && await _confirm('从 $origin 下载书单？'));
    if (mounted && data != null) await _importList(data);
  }

  Future<void> _importList(List rows) async {
    if (_importing) return;
    final titles = shelfTitles(rows)..removeAll(shelfTitles(await db.books()));
    if (titles.isEmpty) {
      _report('书单中没有新书');
      return;
    }
    final sources = (await db.allSources(false)).where(const SearchScope().accepts).toList();
    if (sources.isEmpty) throw const FormatException('请先启用可搜索的书源');
    if (!mounted || !await _confirm(
      '将向已启用的书源发送 ${titles.length} 个书名，仅添加书名和作者相符的结果。已有书籍会保留。\n\n'
      '${titles.take(5).map((item) => item.$1).join('\n')}',
    ) || !mounted) {
      return;
    }
    if (_importing) return;
    final batch = _shelfImport = ShelfImport();
    _setImporting(true);
    final notice = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('正在匹配 ${titles.length} 本书'),
      duration: const Duration(days: 1),
      action: SnackBarAction(label: '停止', onPressed: batch.stop),
    ));
    try {
      await batch.run(db, titles, sources, group: _userGroup(_group) ? _group : null, groups: _groups);
    } finally {
      _shelfImport = null;
      if (mounted) {
        notice.close();
        _report('${batch.stopped ? '已停止，' : ''}已加入 ${batch.added} 本，未加入 ${titles.length - batch.added} 本'
            '${batch.ungrouped == 0 ? '' : '，分组失败 ${batch.ungrouped} 本'}');
        _setImporting(false);
        await _reload();
      }
    }
  }

  int _groupSort(List<Map> groups) {
    final int? sort = groups.where((g) => g['groupId'] == _group).firstOrNull?['bookSort'];
    return sort != null && sort >= 0 && sort < _sorts.length ? sort : _sort;
  }

  Future<SourcePick?> _pickSource(Map book, {Map? chapter, bool reading = false}) => showDialog<SourcePick>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
      clipBehavior: Clip.antiAlias,
      child: ReaderTheme(config: _colors, child: ChangeSourceResults(
        library: db, book: book, chapter: chapter, reading: reading, colors: _colors,
        style: _options['readingStyle'] ?? const {},
        settings: _options['changeSource'] ?? const {},
        save: (values) => _save('changeSource', {...values}, report: false),
        manage: _manageSources, edit: _editOrigin,
      )),
    ),
  );

  Future<String?> _changeSource(Map previous, {bool reading = false, SourcePick? chosen, BatchSourceChange? batch}) async {
    final selection = chosen ?? await _pickSource(previous, reading: reading);
    if (!mounted || selection == null || batch?.stopped == true) return null;
    final book = selection.book;
    final edited = await db.hasChapterEdits(previous['bookUrl']);
    final variables = previous['origin'] != book['origin'] &&
        !const [null, '', '{}'].contains(previous['variable']);
    if (!mounted || batch?.stopped == true) return null;
    if (edited || variables) {
      final lost = [if (edited) '本地章节修改', if (variables) '原书籍变量'].join('和');
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x99000000),
        builder: (dialog) => readerAlert(_colors, _label('draw', '提醒'),
          Text("《${previous['name']}》换源会清除$lost，是否切换至「${book['originName']}」？"), [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_label('dialog_confirm', '确定'))),
        ]),
      );
      if (ok != true || !mounted || batch?.stopped == true) return null;
    }
    await db.switchOnline(previous, book, selection.chapters, selection.source['lastUpdateTime'],
        discardEdits: edited, changeType: (previous['type'] as int) & 488 != sourceBookType(selection.source));
    return book['bookUrl'];
  }

  Future<String?> _pickCover() async {
    final file = await pickArtwork(context, _colors);
    if (file == null) return null;
    if (await file.length() > 16 << 20) throw const FormatException('封面图片不能超过 16 MB');
    final buffer = await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > 48000000) throw const FormatException('图片尺寸过大');
        final codec = await descriptor.instantiateCodec(targetWidth: 240, targetHeight: 336);
        try {
          final frame = await codec.getNextFrame();
          try {
            final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
            if (png == null) throw const FormatException('图片转换失败');
            return 'data:image/png;base64,${base64Encode(png.buffer.asUint8List())}';
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<Uint8List> _image(String path, String origin) async {
    if (path.startsWith('data:image/') && path.length < 2 << 20) return Uri.parse(path).data!.contentAsBytes();
    if (!await canLoadCover(db.coverOnlyWifi)) {
      _covers.remove((origin, path));
      throw const FormatException('仅在 WiFi 下加载网络封面');
    }
    final bytes = await sourceImage(path, {'bookSourceUrl': origin});
    if (bytes.length > 2 << 20) _covers.remove((origin, path));
    return bytes;
  }

  Future<Uint8List>? _coverBytes(String? path, String origin, String url) {
    final embedded = origin == 'loc_book' && (url.endsWith('.epub') || url.endsWith('.pdf')) &&
        (path == null || path.isEmpty);
    if (!embedded && (path == null || path.isEmpty || path == 'use_default_cover')) return null;
    final key = (origin, embedded ? url : path!);
    if (_covers.length >= 16 && !_covers.containsKey(key)) _covers.remove(_covers.keys.first);
    return _covers.putIfAbsent(key, () {
      if (!embedded) return _image(path!, origin);
      return url.endsWith('.pdf') ? pdfPageImage(db, url, 0, 240) : epubCover(db, url);
    });
  }

  Widget _artwork(String? path, String name, String author, String origin, String url, {bool background = false}) {
    final suffix = _period == 'night' ? 'N' : '';
    final slot = '${_period}Cover';
    Widget builtIn() => Image.asset(_cover, fit: BoxFit.cover);
    Widget fallback() => CustomPaint(
      foregroundPainter: background || _options['coverShowName$suffix'] == false ? null : CoverText(
        name, _options['coverShowAuthor$suffix'] == false ? null : author, Color(_colors['accent']!),
      ),
      child: _options[slot] == true
          ? Image.file(File('${db.directoryPath}/$slot'), fit: BoxFit.cover, errorBuilder: (_, _, _) => builtIn())
          : builtIn(),
    );
    if (_options['useDefaultCover'] == true) return fallback();
    final future = _coverBytes(path, origin, url);
    if (future == null) return fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<Uint8List>(
        key: ValueKey((origin, path, url)),
        future: future,
        builder: (_, snapshot) => snapshot.hasData
            ? Image.memory(
                snapshot.requireData,
                fit: BoxFit.cover,
                cacheWidth: 240,
                cacheHeight: 336,
                errorBuilder: (_, _, _) => fallback(),
              )
            : fallback(),
      ),
    );
  }

  Future<void> _assign(List<Map> books) async {
    final choice = await _pickGroups(books.length == 1 ? books.single['group'] : 0, multi: books.length > 1);
    if (choice != null) await db.assignGroups(books, choice.$1, choice.$2, choice.$3);
  }

  Future<(List<Map>, int, bool)?> _pickGroups(int mask, {bool multi = false}) async {
    var all = await db.groups(all: true);
    List<Map> selectable() => all.where((g) => _userGroup(g['groupId'])).toList();
    var groups = selectable();
    if (!mounted) return null;
    final size = MediaQuery.viewPaddingOf(context).deflateSize(MediaQuery.sizeOf(context));
    final actionStyle = TextButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap, minimumSize: Size.zero, padding: const EdgeInsets.all(12),
      textStyle: const TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0, fontWeight: FontWeight.normal),
    );
    bool busy = false;
    final append = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (page) => StatefulBuilder(builder: (dialog, update) {
        Future<void> change(Future<void> Function() action) async {
          if (busy) return;
          update(() => busy = true);
          try {
            await action();
            all = await db.groups(all: true);
            groups = selectable();
            mask &= groups.fold<int>(0, (value, g) => value | (g['groupId'] as int));
          } catch (error) {
            if (mounted) _report(error);
          } finally {
            if (dialog.mounted) update(() => busy = false);
          }
        }
        return Dialog(
          insetPadding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(2))),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: (size.width * .9).floorToDouble() - 32, height: (size.height * .9).floorToDouble() - 32,
            child: ReaderTheme(config: _colors, child: Scaffold(
              primary: false,
              backgroundColor: Color(_colors['background']!),
              appBar: AppBar(
                primary: false, automaticallyImplyLeading: false, elevation: 0,
                title: Text(_label('group_select', '分组选择')),
                actions: [IconButton(tooltip: _label('add', '添加'), icon: const Icon(Icons.add),
                    onPressed: busy ? null : () => change(_editGroup))],
              ),
              body: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: ReorderableListView.builder(
                  itemCount: groups.length,
                  onReorderItem: (from, to) => change(() async {
                    final sorted = [...groups];
                    sorted.insert(to, sorted.removeAt(from));
                    var i = 0;
                    await db.orderGroups([for (final row in all) _userGroup(row['groupId']) ? sorted[i++] : row]);
                  }),
                  itemBuilder: (_, index) {
                    final item = groups[index];
                    final int id = item['groupId'];
                    return Material(key: ValueKey(id), child: Column(children: [
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [
                        Expanded(child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(item['groupName'], maxLines: 1, overflow: TextOverflow.ellipsis),
                          value: mask & id != 0,
                          onChanged: busy ? null : (_) => update(() => mask ^= id),
                        )),
                        TextButton(onPressed: busy ? null : () => change(() => _editGroup(item)),
                          child: Text(_label('edit', '编辑'))),
                      ])),
                      const Divider(height: 1),
                    ]));
                  },
                )),
                Padding(padding: const EdgeInsets.only(right: 16), child: Wrap(spacing: 16, children: [
                  TextButton(style: actionStyle, onPressed: busy ? null : () => Navigator.pop(page),
                    child: Text(_label('cancel', '取消'), style: TextStyle(color: Color(_colors['secondary']!)))),
                  if (multi) TextButton(style: actionStyle, onPressed: busy || mask == 0 ? null : () => Navigator.pop(page, true),
                    child: const Text('追加')),
                  TextButton(style: actionStyle, onPressed: busy ? null : () => Navigator.pop(page, false),
                    child: Text(multi ? '替换分组' : _label('ok', '确认'))),
                ])),
              ]),
            )),
          ),
        );
      }),
    );
    return append == null ? null : (groups, mask, append);
  }

  Future<void> _refreshShelf() async {
    if (_refreshing.isNotEmpty) return;
    final urls = [
      for (final item in _items ?? [])
        if (item['online'] == true) item['key'] as String,
    ];
    final allowed = await db.refreshUrls();
    if (!mounted || _refreshing.isNotEmpty) return;
    urls.removeWhere((key) => !allowed.contains(key));
    if (urls.isEmpty) {
      await _reload();
      return;
    }
    _loadingBooks(urls, true);
    var cursor = 0, updated = 0;
    final errors = <String>[];
    Future<void> worker() async {
      while (mounted && cursor < urls.length) {
        final key = urls[cursor++];
        Map? book;
        try {
          book = await db.book(key);
          if (book == null || book['canUpdate'] != 1) continue;
          final source = await db.runtimeSource(await db.source(false, book['origin']));
          if (source['enabled'] != 1 || source['bookSourceType'] == 3) continue;
          final details = await prepareDirectory(source, book, onSourceVariable: (value) => source[#variable] = value);
          final chapters = await onlineDirectory(source, details);
          await db.onlineBook(
            details,
            chapters,
            source['lastUpdateTime'],
            previous: book['lastCheckTime'],
            auto: true,
          );
          updated++;
        } catch (e) {
          errors.add("${book?['name'] ?? key}  $e");
          if (mounted && book != null) await db.refreshFailed(book).catchError(_report);
        } finally {
          if (mounted) _loadingBooks([key], false);
        }
      }
    }

    await Future.wait(List.generate(urls.length.clamp(1, 4), (_) => worker()));
    if (!mounted) return;
    await _reload();
    _report('已更新 $updated 本${errors.isEmpty ? '' : '，失败 ${errors.length} 本\n${errors.first}'}');
  }

  Future<void> _manageBooks() async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ReaderTheme(
      config: _colors, child: BookManagement(
        library: db, colors: _colors, options: _options, group: _group, confirm: _confirm, action: _manageAction,
      ),
    )));
    if (mounted) await _reload();
  }

  Future<void> _manageAction(String action, List<Map> books) async {
    switch (action) {
      case 'info':
        await _info(books.single['bookUrl']);
      case 'title':
        await _save('openBookInfoByClickTitle', _options['openBookInfoByClickTitle'] == false, report: false);
      case 'groups':
        await _manageGroups();
      case 'sources':
        await exportUsedBookSources(context, _colors, db, _confirm);
      case 'export':
        await _exportList(books);
      case 'group':
        await _assign(books);
      case 'move':
      case 'add':
        final choice = await _pickGroups(0);
        if (choice != null) await db.assignGroups(books, choice.$1, choice.$2, action == 'add');
      case 'enable':
      case 'disable':
        await db.updates([for (final b in books) b['bookUrl']], action == 'enable');
      case 'clear':
        if (await _confirm('清理所选 ${books.length} 本书的离线缓存？本地文件和已编辑的章节会保留。')) {
          await db.clearSelectedCache(books);
          await cleanMedia(db);
          _report(_label('clear_cache_success', '清理缓存成功'));
        }
      case 'delete':
        await _removeBooks(books);
      case 'change':
        await _batchSource(books);
    }
  }

  Future<bool> _removeBooks(List<Map> books, {bool prompt = true}) async {
    final copies = <File>[];
    if (prompt) {
      for (final book in books) {
        if (book['origin'] != 'loc_book') continue;
        final copy = await privateBookFile(_directory, book['bookUrl']);
        if (copy != null) copies.add(copy);
      }
    }
    if (!mounted) return false;
    final removeFile = !prompt ? false : await confirmRemoveBook(context, _colors,
      privateCopy: copies.isNotEmpty, count: books.length);
    if (removeFile == null) return false;
    await db.removeBooks(books);
    if (removeFile) {
      for (final copy in copies) {
        if (await db.book(copy.path) == null && await privateBookFile(_directory, copy.path) != null) {
          await copy.delete();
        }
      }
    }
    await cleanMedia(db);
    return true;
  }

  Future<void> _batchSource(List<Map> books) async {
    final sources = await db.allSources(false);
    if (!mounted) return;
    final row = await pickBatchSource(context, _colors, sources, _options['batchChangeSourceDelay'] ?? 0,
      (value) => _save('batchChangeSourceDelay', value));
    if (!mounted || row == null) return;
    if (!await _confirm('向「${row['bookSourceName']}」发送所选书名并批量换源？仅匹配同名同作者的书籍。'
        '本地书、同源和类型不同的书会跳过。换源成功后会清除原离线缓存。') || !mounted) {
      return;
    }
    final batch = BatchSourceChange();
    final progress = ValueNotifier(0);
    final navigator = Navigator.of(context);
    final route = DialogRoute<void>(context: context, barrierDismissible: false, builder: (dialog) => PopScope(
      canPop: false, onPopInvokedWithResult: (done, _) { if (!done) batch.stop(); },
      child: readerAlert(_colors, _label('change_source_batch', '批量换源'),
        ValueListenableBuilder<int>(valueListenable: progress, builder: (_, value, _) => Text('$value / ${books.length}')),
        [TextButton(onPressed: batch.stop, child: Text(_label('cancel', '取消')))]),
    ));
    unawaited(navigator.push(route));
    try {
      await batch.run(db, books, row, _options['batchChangeSourceDelay'] ?? 0,
        progress: (value) {
          if (!mounted || !route.isActive) batch.stop();
          progress.value = value;
        },
        apply: (book, pick) async => await _changeSource(book, chosen: pick, batch: batch) != null,
      );
    } finally {
      if (route.isActive) navigator.removeRoute(route);
      progress.dispose();
      if (batch.changed > 0) await cleanMedia(db);
    }
    if (mounted) {
      _report('${batch.stopped ? '已取消，' : ''}成功 ${batch.changed} 本，失败 ${batch.failed} 本，'
          '跳过 ${batch.skipped} 本${batch.firstFailure == null ? '' : '\n${batch.firstFailure}'}');
    }
  }

  Future<void> _manageGroups() async {
    var rows = await db.groups(all: true);
    if (!mounted) return;
    bool busy = false, dirty = false;
    await Navigator.push<void>(context, MaterialPageRoute(builder: (route) => ReaderTheme(
      config: _colors,
      child: StatefulBuilder(builder: (context, update) {
        Future<void> execute(String action, [Map? item]) async {
          if (busy) return;
          update(() => busy = true);
          try {
            switch (action) {
              case '分组编辑':
                await _editGroup(item);
              case '显示':
                await db.showGroup(item!, item['show'] != 1);
              case '排序':
                await db.orderGroups(rows);
                dirty = false;
            }
            rows = await db.groups(all: true);
          } catch (e) {
            _report(e);
          } finally {
            if (route.mounted) update(() => busy = false);
          }
        }

        return PopScope(
          canPop: !busy && !dirty,
          onPopInvokedWithResult: (done, _) async {
            if (!done && !busy && dirty && await _confirm('放弃未保存的排序？') && route.mounted) {
              Navigator.pop(route);
            }
          },
          child: Scaffold(
            appBar: AppBar(title: Text(_label('group_manage', '分组管理')), actions: [
              IconButton(tooltip: dirty ? '保存排序' : '新建分组',
                onPressed: busy ? null : () => execute(dirty ? '排序' : '分组编辑'),
                icon: Icon(dirty ? Icons.save_outlined : Icons.add)),
            ]),
            body: busy ? const Center(child: CircularProgressIndicator())
              : rows.isEmpty ? const Center(child: Text('暂无内容'))
              : ReorderableListView.builder(
                buildDefaultDragHandles: false, itemCount: rows.length,
                onReorderItem: (from, to) => update(() {
                  rows.insert(to, rows.removeAt(from));
                  dirty = true;
                }),
                itemBuilder: (_, index) {
                  final row = rows[index];
                  return ListTile(
                    key: ValueKey(row['groupId']), title: Text(row['groupName']),
                    leading: Switch(value: row['show'] == 1, onChanged: dirty ? null : (_) => execute('显示', row)),
                    onTap: dirty ? null : () => execute('分组编辑', row),
                    trailing: ReorderableDragStartListener(index: index,
                      child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.drag_handle))),
                  );
                },
              ),
          ),
        );
      }),
    )));
    if (mounted) await _reload();
  }
}
