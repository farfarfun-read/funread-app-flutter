part of 'library_home.dart';

const _sorts = ['最近阅读', '最新更新', '书名', '手动排序', '最近阅读或更新', '作者'];

List<Map> shelfList(Iterable<Map> books) => [
  for (final book in books)
    {
      'name': book['name'],
      'author': book['author'] ?? '',
      'intro': book['customIntro'] ?? book['intro'] ?? '',
    },
];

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
        final pattern = RegExp('^(?:${row['bookUrlPattern']})\$');
        if (pattern.hasMatch(url)) return row;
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

  Future<void> _addByUrl() async {
    if (_importing) return;
    final text = await inputTextDialog(context, _label('add_book_url', '添加书籍网址'), '', multiline: true);
    if (text == null || !mounted || text.isEmpty) return;
    final urls = const LineSplitter().convert(text).map((line) => line.trim()).where((s) => s.isNotEmpty).toSet();
    _setImporting(true);
    var added = 0, existing = 0;
    final errors = <String>[];
    try {
      final sources = await db.allSources(false);
      for (final url in urls) {
        if (!mounted) return;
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
          if (!sameOrigin) source.remove('header');
          final book = await onlineDetails(source, {
            'bookUrl': url, 'origin': source['bookSourceUrl'], 'originName': source['bookSourceName'], 'author': '',
          });
          if ((book['name'] ?? '').trim().isEmpty) throw const FormatException('未解析到书名');
          final entries = await onlineDirectory(source, book);
          if (!mounted) return;
          await db.onlineBook(book, entries, source['lastUpdateTime']);
          added++;
        } catch (error) {
          errors.add('$error');
        }
      }
    } finally {
      if (mounted) {
        _setImporting(false);
        await _reload();
        if (mounted) {
          _report('已加入 $added 本，已在书架 $existing 本，失败 ${errors.length} 本'
              '${errors.isEmpty ? '' : '\n${errors.first}'}');
        }
      }
    }
  }

  Future<void> _exportList([List<Map>? selected]) async {
    final keys = {for (final row in _items!) row['key']};
    final books = selected ?? (await db.books()).where((row) => keys.contains(row['bookUrl']));
    final data = shelfList(books);
    if (data.isEmpty) throw const FormatException('当前书架没有可导出的书籍');
    if (!mounted || !await _confirm('导出 ${data.length} 本书的书名、作者和简介？不包含正文和阅读进度。')) return;
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(utf8.encode(jsonEncode(data)), mimeType: 'application/json')],
      fileNameOverrides: ['books.json'],
      title: '导出书单',
    ));
  }

  Future<void> _pickList() async {
    var input = '';
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('导入书单'),
        content: TextField(
          maxLines: 4,
          onChanged: (text) => input = text.trim(),
          decoration: const InputDecoration(hintText: '粘贴原版书单 JSON 或网址'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, ''), child: const Text('选择文件')),
          TextButton(onPressed: () {
            if (input.isNotEmpty) Navigator.pop(dialog, input);
          }, child: const Text('下一步')),
        ],
      ),
    );
    if (!mounted || value == null) return;
    var text = value;
    if (text.isEmpty) {
      final file = await openFile(acceptedTypeGroups: [const XTypeGroup(label: '书单', extensions: ['json', 'txt'])]);
      if (file == null) return;
      if (await file.length() > 8 << 20) throw const FormatException('书单过大');
      text = await file.readAsString();
    } else if (!text.startsWith('[')) {
      final url = sourceUri(text);
      if (!await _confirm('从 $url 下载书单？')) return;
      text = (await sourceDocument(url.toString())).$2;
    }
    if (text.length > 8 << 20) throw const FormatException('书单过大');
    final data = jsonDecode(text);
    if (data is! List) throw const FormatException('请选择 JSON 数组格式的书单');
    if (mounted) await _importList(data);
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
    final group = _group;
    var added = 0, ungrouped = 0;
    var stopped = false;
    _setImporting(true);
    final notice = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('正在匹配 ${titles.length} 本书'),
      duration: const Duration(days: 1),
      action: SnackBarAction(label: '停止', onPressed: () => stopped = true),
    ));
    try {
      for (final (name, author) in titles) {
        for (final row in sources) {
          if (!mounted || stopped) return;
          try {
            final source = await db.runtimeSource(row);
            final results = await onlineResults(source, source['searchUrl'], key: name);
            bool matches(Map book) => book['name'] == name && (book['author'] ?? '') == author;
            final found = results.where(matches).firstOrNull;
            if (found == null || !mounted || stopped) continue;
            final book = await onlineDetails(source, found);
            if (!matches(book) || !mounted || stopped) continue;
            final chapters = await onlineDirectory(source, book);
            if (!mounted || stopped) return;
            await db.onlineBook(book, chapters, source['lastUpdateTime']);
            added++;
            if (_userGroup(group)) {
              try {
                final saved = await db.book(book['bookUrl']);
                if (saved != null) await db.assignGroups([saved], _groups, group, true);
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
    } finally {
      if (mounted) {
        notice.close();
        _report('${stopped ? '已停止，' : ''}已加入 $added 本，未加入 ${titles.length - added} 本'
            '${ungrouped == 0 ? '' : '，分组失败 $ungrouped 本'}');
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
      insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(), clipBehavior: Clip.antiAlias,
      child: ReaderTheme(config: _colors, child: ChangeSourceResults(
        library: db, book: book, chapter: chapter, reading: reading, colors: _colors,
        settings: _options['changeSource'] ?? const {},
        save: (values) => _save('changeSource', {...values}, report: false),
        manage: _manageSources, edit: _editOrigin,
      )),
    ),
  );

  Future<String?> _chapterSource(Map book, Map chapter) async {
    final selection = await _pickSource(book, chapter: chapter, reading: true);
    if (!mounted || selection == null || selection.index == null) return null;
    final i = selection.index!, entries = selection.chapters;
    return onlineChapter(selection.source, entries[i], i + 1 < entries.length ? entries[i + 1]['url'] : null,
        book: selection.book);
  }

  Future<String?> _changeSource(Map previous, {bool reading = false}) async {
    final selection = await _pickSource(previous, reading: reading);
    if (!mounted || selection == null) return null;
    final book = selection.book;
    final edited = await db.hasChapterEdits(previous['bookUrl']);
    final variables = previous['origin'] != book['origin'] &&
        !const [null, '', '{}'].contains(previous['variable']);
    if (!mounted) return null;
    if (edited || variables) {
      final lost = [if (edited) '本地章节修改', if (variables) '原书籍变量'].join('和');
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x99000000),
        builder: (dialog) => readerAlert(_colors, _label('draw', '提醒'),
          Text("换源会清除$lost，是否切换至「${book['originName']}」？"), [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_label('dialog_confirm', '确定'))),
        ]),
      );
      if (ok != true || !mounted) return null;
    }
    await db.switchOnline(previous, book, selection.chapters, selection.source['lastUpdateTime'],
        discardEdits: edited, changeType: (previous['type'] as int) & 488 != sourceBookType(selection.source));
    return book['bookUrl'];
  }

  Future<String?> _chooseCover(Map book) => Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) => ReaderTheme(
        config: _colors,
        child: OnlineSearch(
          library: db,
          read: _read,
          term: book['name'],
          chooseCover: true,
        ),
      ),
    ),
  );

  Future<String?> _pickCover() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: '图片', extensions: ['jpg', 'jpeg', 'webp', 'png']),
      ],
    );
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
    final embedded = origin == 'loc_book' && url.endsWith('.epub') && (path == null || path.isEmpty);
    if (!embedded && (path == null || path.isEmpty || path == 'use_default_cover')) return fallback();
    final key = (origin, embedded ? url : path!);
    if (_covers.length >= 16 && !_covers.containsKey(key)) _covers.remove(_covers.keys.first);
    final future = _covers.putIfAbsent(key, () => embedded ? epubCover(db, url) : _image(path!, origin));
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<Uint8List>(
        key: ValueKey(key),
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
          shape: const RoundedRectangleBorder(),
          child: SizedBox(width: (size.width * .9).floorToDouble() - 32, height: (size.height * .9).floorToDouble() - 32,
            child: ReaderTheme(config: _colors, child: Scaffold(
              primary: false,
              backgroundColor: Color(_colors['background']!),
              appBar: AppBar(
                primary: false, automaticallyImplyLeading: false,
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
                Padding(padding: const EdgeInsets.only(right: 16), child: Wrap(children: [
                  TextButton(onPressed: busy ? null : () => Navigator.pop(page),
                    child: Text(_label('cancel', '取消'), style: TextStyle(color: Color(_colors['secondary']!)))),
                  if (multi) TextButton(onPressed: busy || mask == 0 ? null : () => Navigator.pop(page, true),
                    child: const Text('追加')),
                  TextButton(onPressed: busy ? null : () => Navigator.pop(page, false),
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
          if (source['enabled'] != 1) continue;
          final chapters = await onlineDirectory(source, book);
          await db.onlineBook(
            book,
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

  Future<void> _manage({required bool groups}) async {
    Future<List<Map>> load() async {
      if (groups) return db.groups(all: true);
      final books = (await db.books()).where((b) => (b['type'] as int) & 1024 == 0).toList();
      books.sort((a, b) => (a['order'] as int).compareTo(b['order']));
      return books;
    }

    var rows = await load();
    if (!mounted) return;
    final selected = <Map>{};
    bool busy = false, dirty = false;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (route) => ReaderTheme(
          config: _colors,
          child: StatefulBuilder(
            builder: (context, update) {
              Future<void> execute(String action, {Map? item}) async {
                if (busy) return;
                update(() => busy = true);
                try {
                  final books = selected.toList();
                  switch (action) {
                    case '导出书单':
                      await _exportList(books);
                    case '分组':
                      await _assign(books);
                    case '启用更新':
                    case '关闭更新':
                      await db.updates([
                        for (final b in books)
                          if (b['origin'] != 'loc_book') b['bookUrl'],
                      ], action == '启用更新');
                    case '移出书架':
                      if (!await _confirm('确定将选中的 ${books.length} 本书移出书架？')) return;
                      await db.removeBooks(books);
                    case '分组编辑':
                      await _editGroup(item);
                    case '显示':
                      await db.showGroup(item!, item['show'] != 1);
                    case '排序':
                      if (groups) {
                        await db.orderGroups(rows);
                      } else {
                        await db.orderBooks(rows);
                        if (mounted) await _save('sort', 3);
                      }
                      dirty = false;
                  }
                  rows = await load();
                  selected.clear();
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
                  appBar: AppBar(
                    title: Text(groups ? '分组管理' : '书架管理 (${selected.length}/${rows.length})'),
                    actions: [
                      if (dirty)
                        IconButton(
                          tooltip: '保存排序',
                          onPressed: busy ? null : () => execute('排序'),
                          icon: const Icon(Icons.save_outlined),
                        )
                      else if (groups)
                        IconButton(
                          tooltip: '新建分组',
                          onPressed: busy ? null : () => execute('分组编辑'),
                          icon: const Icon(Icons.add),
                        )
                      else ...[
                        IconButton(
                          tooltip: '全选或取消',
                          icon: const Icon(Icons.select_all),
                          onPressed: busy
                              ? null
                              : () => update(() {
                                  if (selected.length == rows.length) {
                                    selected.clear();
                                  } else {
                                    selected.addAll(rows);
                                  }
                                }),
                        ),
                        PopupMenuButton<String>(
                          enabled: !busy && selected.isNotEmpty,
                          onSelected: (s) => execute(s),
                          itemBuilder: (_) => [
                            for (final label in ['分组', '启用更新', '关闭更新', '导出书单', '移出书架'])
                              PopupMenuItem(value: label, child: Text(label)),
                          ],
                        ),
                      ],
                    ],
                  ),
                  body: busy
                      ? const Center(child: CircularProgressIndicator())
                      : rows.isEmpty
                      ? const Center(child: Text('暂无内容'))
                      : ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          itemCount: rows.length,
                          onReorderItem: (from, to) => update(() {
                            rows.insert(to, rows.removeAt(from));
                            dirty = true;
                          }),
                          itemBuilder: (_, index) {
                            final row = rows[index];
                            void toggle() => update(() {
                              if (!selected.add(row)) selected.remove(row);
                            });
                            return ListTile(
                              key: ValueKey(row[groups ? 'groupId' : 'bookUrl']),
                              title: Text(row[groups ? 'groupName' : 'name']),
                              subtitle: groups ? null : Text("${row['author']}  ${row['originName']}"),
                              leading: groups
                                  ? Switch(
                                      value: row['show'] == 1,
                                      onChanged: dirty ? null : (_) => execute('显示', item: row),
                                    )
                                  : Checkbox(
                                      value: selected.contains(row),
                                      onChanged: dirty ? null : (_) => toggle(),
                                    ),
                              onTap: dirty
                                  ? null
                                  : groups
                                  ? () => execute('分组编辑', item: row)
                                  : toggle,
                              trailing: ReorderableDragStartListener(
                                index: index,
                                child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.drag_handle)),
                              ),
                            );
                          },
                        ),
                ),
              );
            },
          ),
        ),
      ),
    );
    if (mounted) await _reload();
  }
}
