part of 'library_home.dart';

const _sorts = ['最近阅读', '最新更新', '书名', '手动排序', '最近阅读或更新', '作者'];

extension _ShelfActions on _LibraryHomeState {
  int _groupSort(List<Map> groups) {
    final int? sort = groups.where((g) => g['groupId'] == _group).firstOrNull?['bookSort'];
    return sort != null && sort >= 0 && sort < _sorts.length ? sort : _sort;
  }

  Future<String?> _chooseVersion(Map book, {bool cover = false}) => Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) => ReaderTheme(
        config: _colors,
        child: OnlineSearch(
          library: db,
          read: _read,
          term: book['name'],
          previous: cover ? null : book,
          chooseCover: cover,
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
    final bytes = await sourceImage(path, {'bookSourceUrl': origin});
    if (bytes.length > 2 << 20) _covers.remove((origin, path));
    return bytes;
  }

  Widget _artwork(String? path, String name, String author, String origin, String url) {
    Widget fallback() => CustomPaint(
      foregroundPainter: CoverText(name, author, Color(_colors['accent']!)),
      child: Image.asset(_cover, fit: BoxFit.cover),
    );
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
    final groups = (await db.groups(all: true)).where((g) => _userGroup(g['groupId'])).toList();
    if (!mounted) return;
    if (groups.isEmpty) {
      _report('请先在书架菜单中新建分组');
      return;
    }
    int mask = books.length == 1 ? books.single['group'] : 0;
    final append = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('为 ${books.length} 本书设置分组'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in groups)
                  CheckboxListTile(
                    title: Text(item['groupName']),
                    value: mask & (item['groupId'] as int) != 0,
                    onChanged: (_) => update(() => mask ^= item['groupId'] as int),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            if (books.length > 1)
              TextButton(
                onPressed: mask == 0 ? null : () => Navigator.pop(context, true),
                child: const Text('追加'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(books.length == 1 ? '确定' : '替换分组'),
            ),
          ],
        ),
      ),
    );
    if (append != null) await db.assignGroups(books, groups, mask, append);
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
                            for (final label in ['分组', '启用更新', '关闭更新', '移出书架'])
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
