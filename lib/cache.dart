part of 'library_offline.dart';

class CacheScreen extends StatefulWidget {
  const CacheScreen({super.key, required this.db, required this.groups, required this.group,
    required this.sort, required this.open, required this.refresh, required this.save, this.loadCover});

  final Library db;
  final List<Map> groups;
  final int group, sort;
  final Future<void> Function(Map) open, refresh;
  final Future<void> Function(String, Object) save;
  final Future<Uint8List>? Function(Map)? loadCover;

  @override
  State<CacheScreen> createState() => _CacheState();
}

class _CacheState extends State<CacheScreen> {
  Library get db => widget.db;
  late int _group = widget.group == -100 ? -1 : widget.group;
  late Future<List<Map>> _books = _load();
  final _status = <String, String>{};
  final _counts = <String, Future<int>>{};
  final _progress = <String, double>{};
  bool _busy = false, _stop = false;
  _Download? _active;
  Dav? _upload;

  Future<List<Map>> _load() async {
    final id = _group;
    final sort = widget.groups.where((g) => g['groupId'] == id).firstOrNull?['bookSort'];
    final rows = await db.shelf({
      'group': id, 'sort': sort is int && sort >= 0 && sort <= 5 ? sort : widget.sort,
      'folders': false, 'showTime': false, 'showUnread': false,
    });
    final books = {for (final book in await db.books()) book['bookUrl']: book};
    return [
      for (final row in rows)
        if (books[row['key']] case final Map book when _supported(book)) book,
    ];
  }

  bool _supported(Map book) {
    final String url = book['bookUrl'];
    if (book['origin'] == 'loc_book') {
      return url.startsWith('${db.directoryPath}/books/') && !url.endsWith('.pdf');
    }
    return (book['type'] as int) & (8 | 64) != 0;
  }

  void _cancel() {
    _stop = true;
    _upload?.close();
    _active?.stop();
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  Future<void> _downloadOptions(BuildContext button, List<Map> books) async {
    final bounds = button.findRenderObject() as RenderBox;
    final overlay = Overlay.of(button).context.findRenderObject() as RenderBox;
    final anchor = bounds.localToGlobal(Offset(0, bounds.size.height), ancestor: overlay);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(anchor & Size(bounds.size.width, 0), overlay.size),
      items: [
        PopupMenuItem(value: '从当前章下载', child: Text(context.label('menu_download_after', '下载之后章节'))),
        PopupMenuItem(value: '下载全部', child: Text(context.label('menu_download_all', '下载全部章节'))),
      ],
    );
    if (mounted && choice != null) await _batch(choice, books);
  }

  Future<void> _batch(String mode, List<Map> books, {bool upload = false, bool direct = false}) async {
    final export = mode == 'EPUB' || mode == 'TXT';
    final targets = books.where((b) => export
        ? (b['type'] as int) & 8 != 0 : b['origin'] != 'loc_book').toList();
    if (targets.isEmpty || _busy) return;
    final pictures = mode == 'TXT' && db.exportPictureFile && !upload;
    if (!upload && !direct) {
      final ok = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text('${export ? '导出 $mode' : mode} · ${targets.length} 本'),
        content: Text('将通过原书源下载缺失内容。${pictures ? 'TXT 和缓存插图将写入所选文件夹。' : export ? '成功的书籍将交给系统分享。' : ''}退出此页将停止批量任务。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('开始')),
        ],
      ));
      if (!mounted || ok != true) return;
    }
    setState(() {
      _busy = true;
      _stop = false;
      if (direct && targets.length == 1) {
        _status.remove(targets.single['bookUrl']);
      } else {
        _status.clear();
      }
    });
    var approved = !export || !direct;
    Future<bool> confirmDownload() async {
      if (!mounted || _stop) return false;
      if (approved || _upload != null) return true;
      approved = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('下载缺失内容？'),
        content: Text('所选的 ${targets.length} 本书中有未缓存的章节。继续后将通过原书源下载缺失内容再导出。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('action_download', '下载'))),
        ],
      )) == true;
      if (!approved) _stop = true;
      return !_stop;
    }
    final files = <XFile>[];
    try {
      Uri? folder;
      List<List<String>>? assets;
      if (upload) {
        _upload = await _confirmUpload(context, targets.length, mode);
        if (_upload == null || _stop) return;
      } else if (pictures || (direct && export)) {
        folder = await _exportFolder(context, db, widget.save);
        if (folder == null || _stop) return;
        if (mode == 'EPUB') assets = await epubDirectoryAssets(folder);
        if (direct && db.exportToWebDav && mounted) {
          try {
            _upload = await _confirmUpload(context, targets.length, mode, exported: true);
          } catch (error) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('仅导出本地，$error')));
          }
        }
      }
      for (final item in targets) {
        if (_stop) break;
        final String url = item['bookUrl'];
        setState(() => _status[url] = '准备中');
        try {
          final book = await db.book(url);
          if (book == null || book['origin'] != item['origin'] || book['name'] != item['name'] ||
              book['author'] != item['author']) {
            throw const FormatException('书籍已变更');
          }
          final local = book['origin'] == 'loc_book';
          if (!local && !await db.hasDirectory(url)) {
            if (!await confirmDownload()) break;
            await widget.refresh(book);
          }
          final entries = await db.directory(url);
          if (_stop) break;
          if (entries.isEmpty) throw const FormatException('目录为空');
          List<List<int>>? volumes;
          if (direct && mode == 'EPUB' && targets.length == 1 && db.enableCustomExport && mounted) {
            final plan = await _chooseEpub(context, db, book, entries.length, widget.save);
            if (plan == null || _stop) {
              _status.remove(url);
              break;
            }
            if (plan.isNotEmpty) volumes = plan;
          }
          final selection = volumes?.expand((part) => part).toSet();
          if (!local) {
            final media = (book['type'] as int) & 96 != 0;
            final cached = media ? (await savedMedia(db, url)).keys.toSet() : await db.cachedPages(url);
            if (_stop) break;
            if (_Download.active.containsKey((db, url))) throw const FormatException('已有下载任务');
            final first = mode == '从当前章下载'
                ? (book['durChapterIndex'] as int).clamp(0, entries.length - 1) : 0;
            final needed = selection ?? Iterable<int>.generate(entries.length);
            if (!export || needed.any((i) => entries[i]['isVolume'] != 1 && !cached.contains(entries[i]['index']))) {
              if (!await confirmDownload()) break;
              final task = _Download(db, book, entries, cached, first, entries.length - 1);
              setState(() => _active = task);
              void progress() {
                if (mounted) setState(() => _status[url] = '已缓存 ${task.cached.length}/${entries.length}');
              }
              task.addListener(progress);
              try {
                await task.run(false, selection: selection, illustrations: !export);
              } finally {
                task.removeListener(progress);
                _counts.remove(url);
                _active = null;
              }
              if (_stop || task.timedOut || (!task.completed && task.failed.isEmpty)) {
                _stop = true;
                _status[url] = task.timedOut ? '后台传输已超时，请重新开始下载' : '已停止';
                break;
              }
              if (task.failed.isNotEmpty) throw FormatException(task.failed.values.first);
            }
          }
          if (export) {
            setState(() => _status[url] = '正在导出 $mode');
            final exported = await _exportVolumes(db, book, entries, mode == 'EPUB',
                volumes: volumes, loadCover: widget.loadCover, assets: assets, stopped: () => _stop,
                progress: (fraction) => setState(() => _progress[url] = fraction));
            if (_stop) break;
            for (final file in exported) {
              if (_stop) break;
              if (folder != null) {
                await saveBookExport(File(file.path), folder);
              } else if (!upload) {
                files.add(file);
              }
              if (!_stop && _upload != null) await _upload!.uploadBook(file, exported: direct);
            }
          }
          _status[url] = _stop ? '已停止' : _upload != null ? '已上传到 WebDAV' : export ? '已生成 $mode' : '下载完成';
        } catch (error, stack) {
          if (!_stop) diagnostics.record('缓存与导出', error, stack);
          if (error is FileSystemException && folder != null && mounted) {
            db.exportBookPath = null;
            await widget.save('exportBookPath', '');
          }
          _status[url] = _stop ? '已停止' : '$error';
        } finally {
          _progress.remove(url);
          if (_stop && _status[url] != '后台传输已超时，请重新开始下载') _status[url] = '已停止';
        }
      }
      if (mounted && !_stop && files.isNotEmpty) {
        await SharePlus.instance.share(ShareParams(files: files, title: '批量导出 $mode'));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      _upload?.close();
      _upload = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setting(String key, List<Map> books, Map<String, (String, bool)> toggles) async {
    try {
      if (toggles[key] case final option?) {
        await widget.save(key, !option.$2);
      } else if (key == 'all') {
        await _batch(db.exportType, books, direct: true);
      } else if (key == 'folder') {
        await _exportFolder(context, db, widget.save, change: true);
      } else if (key == 'log') {
        await Navigator.push<void>(context, MaterialPageRoute(
            builder: (_) => DiagnosticLog(crash: false, log: diagnostics)));
      } else if (key == 'exportType' || key == 'exportCharset') {
        final format = key == 'exportType';
        final options = format ? const ['txt', 'epub'] : exportCharsets;
        final selected = await showDialog<int>(context: context, builder: (dialog) => SimpleDialog(
          title: Text(format ? context.label('export_type', '导出格式') : context.label('set_charset', '设置编码')),
          children: [
            for (final (index, option) in options.indexed)
              SimpleDialogOption(onPressed: () => Navigator.pop(dialog, index), child: Text(option)),
          ],
        ));
        if (selected != null && mounted) await widget.save(key, format ? selected : options[selected]);
      } else if (key == 'bookExportFileName') {
        var text = db.bookExportFileName;
        final value = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
          title: Text(context.label('export_file_name', '导出文件名')),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Variable: name, author.'),
            TextFormField(
              initialValue: text, maxLength: 4096,
              decoration: const InputDecoration(hintText: 'file name js'),
              onChanged: (value) => text = value,
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
            TextButton(onPressed: () => Navigator.pop(dialog, text), child: Text(context.label('ok', '确定'))),
          ],
        ));
        if (value != null && mounted) await widget.save(key, value);
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Widget _settings(List<Map> books) {
    final toggles = {
      'exportUseReplace': (context.label('replace_purify', '替换净化'), db.exportUseReplace),
      'enableCustomExport': (context.label('custom_export_section', '自定义Epub导出章节'), db.enableCustomExport),
      'webDavCacheBackup': (context.label('export_to_web_dav', '导出到 WebDav'), db.exportToWebDav),
      'exportNoChapterName': (context.label('export_no_chapter_name', 'TXT 不导出章节名'), db.exportNoChapterName),
      'exportPictureFile': (context.label('export_pics_file', 'TXT 导出图片'), db.exportPictureFile),
      'parallelExportBook': (context.label('parallel_export_book', '多线程导出'), db.parallelExportBook),
    };
    return PopupMenuButton<String>(
      tooltip: context.label('more_options', '更多'),
      onSelected: (key) async {
        await _setting(key, books, toggles);
        if (mounted) setState(() {});
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'all', enabled: books.any((book) => (book['type'] as int) & 8 != 0),
            child: Text(context.label('export_all', '导出所有'))),
        for (final entry in toggles.entries)
          CheckedPopupMenuItem(value: entry.key, checked: entry.value.$2, child: Text(entry.value.$1)),
        PopupMenuItem(value: 'folder', child: Text(context.label('export_folder', '导出文件夹'))),
        PopupMenuItem(value: 'bookExportFileName', child: Text(context.label('export_file_name', '导出文件名'))),
        PopupMenuItem(value: 'exportType',
            child: Text("${context.label('export_type', '导出格式')}(${db.exportType.toLowerCase()})")),
        PopupMenuItem(value: 'exportCharset',
            child: Text("${context.label('export_charset', '导出编码')}(${db.exportCharset})")),
        PopupMenuItem(value: 'log', child: Text(context.label('log', '日志'))),
      ],
    );
  }

  Future<int> _count(Map book) async {
    final String url = book['bookUrl'];
    return (book['type'] as int) & 96 != 0
        ? (await savedMedia(db, url)).length : (await db.cachedPages(url)).length;
  }

  Widget _row(Map book) {
    final task = _Download.active[(db, book['bookUrl'] as String)];
    if (task == null || task == _active) return _bookTile(book);
    _counts.remove(book['bookUrl']);
    return ListenableBuilder(listenable: task, builder: (_, _) => _bookTile(book));
  }

  Widget _bookTile(Map book) {
    final String url = book['bookUrl'];
    final local = book['origin'] == 'loc_book';
    final active = _Download.active[(db, url)];
    final style = Theme.of(context).textTheme.bodyMedium;
    Text line(String label, [TextStyle? style]) =>
        Text(label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    Widget count(int value) => line(context.label('download_count', r'已下载 %1$d/%2$d')
        .replaceAll(r'%1$d', '$value').replaceAll(r'%2$d', "${active?.chapters.length ?? book['totalChapterNum']}"));
    return InkWell(
      onTap: _busy ? null : () async {
        await widget.open(book);
        if (!mounted) return;
        setState(() {
          _counts.remove(url);
          _status.remove(url);
          _books = _load();
        });
      },
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                line(book['name'], style),
                line(context.label('author_show', '作者：%s').replaceFirst('%s', bookAuthor(book['author'])), style),
                if (local)
                  line(context.label('local_book', '本地书籍'))
                else if (active != null)
                  count(active.cached.length)
                else
                  FutureBuilder<int>(future: _counts.putIfAbsent(url, () => _count(book)), builder: (_, snapshot) =>
                    snapshot.hasData ? count(snapshot.data!) : line(snapshot.hasError ? '${snapshot.error}' : context.label('loading', '加载中'))),
              ])),
              if (!local) IconButton(
                constraints: const BoxConstraints.tightFor(width: 36, height: 36), padding: const EdgeInsets.all(6),
                tooltip: active == null ? context.label('start', '开始') : context.label('stop', '停止'),
                onPressed: active != null
                    ? () => setState(active == _active ? _cancel : active.stop)
                    : _busy ? null : () => _batch('下载全部', [book], direct: true),
                icon: Icon(active == null ? Icons.play_arrow : Icons.stop),
              ),
              if ((book['type'] as int) & 8 != 0)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: style?.color, padding: const EdgeInsets.all(10),
                      minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: _busy ? null : () => _batch(db.exportType, [book], direct: true),
                  child: Text(context.label('export', '导出')),
                ),
            ]),
            if (_status[url] case final message?) Text(message),
            if (_progress[url] case final fraction?) LinearProgressIndicator(value: fraction),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map>>(
    future: _books,
    builder: (context, snapshot) {
      final books = snapshot.connectionState == ConnectionState.done ? snapshot.data ?? <Map>[] : <Map>[];
      return Scaffold(
        appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(container: true, child: Text(context.label('offline_cache', '离线缓存'))),
          Text(widget.groups.where((g) => g['groupId'] == _group).firstOrNull?['groupName'] ?? context.label('no_group', '未分组'),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
        ]), actions: [
          if (_busy) IconButton(tooltip: '停止', onPressed: _cancel, icon: const Icon(Icons.stop))
          else ...[
            if (books.any((book) => book['origin'] != 'loc_book')) Builder(builder: (button) => IconButton(
              tooltip: context.label('action_download', '下载'), icon: const Icon(Icons.play_arrow),
              onPressed: () => _batch('从当前章下载', books),
              onLongPress: () => _downloadOptions(button, books),
            )),
            PopupMenuButton<int>(
              icon: const Icon(Icons.folder_outlined), tooltip: '分组',
              onSelected: (id) => setState(() { _group = id; _books = _load(); _status.clear(); _counts.clear(); }),
              itemBuilder: (_) => [
                for (final group in widget.groups)
                  if (group['groupId'] != -100)
                    CheckedPopupMenuItem(value: group['groupId'], checked: _group == group['groupId'],
                        child: Text(group['groupName'])),
              ],
            ),
            PopupMenuButton<(String, bool)>(
              icon: const Icon(Icons.download), tooltip: '批量下载或导出', enabled: books.isNotEmpty,
              onSelected: (mode) => _batch(mode.$1, books, upload: mode.$2),
              itemBuilder: (_) => [
                if (books.any((book) => book['origin'] != 'loc_book'))
                  for (final mode in ['从当前章下载', '下载全部']) PopupMenuItem(value: (mode, false), child: Text(mode)),
                if (books.any((book) => (book['type'] as int) & 8 != 0)) ...[
                  for (final mode in ['TXT', 'EPUB']) PopupMenuItem(value: (mode, false), child: Text('导出全部 $mode')),
                  for (final mode in ['TXT', 'EPUB'])
                    PopupMenuItem(value: (mode, true), child: Text('上传全部 $mode 到 WebDAV')),
                ],
              ],
            ),
            _settings(books),
          ],
        ]),
        body: SafeArea(child: snapshot.hasError ? Center(child: Text('${snapshot.error}'))
            : snapshot.connectionState != ConnectionState.done ? const Center(child: CircularProgressIndicator())
            : books.isEmpty ? const Center(child: Text('此分组没有可缓存的书籍'))
            : ListView.builder(itemCount: books.length, itemBuilder: (_, i) => _row(books[i]))),
      );
    },
  );
}
