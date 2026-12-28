part of 'library_offline.dart';

class CacheScreen extends StatefulWidget {
  const CacheScreen({super.key, required this.db, required this.groups, required this.group,
    required this.sort, required this.open, required this.refresh});

  final Library db;
  final List<Map> groups;
  final int group, sort;
  final Future<void> Function(Map) open, refresh;

  @override
  State<CacheScreen> createState() => _CacheState();
}

class _CacheState extends State<CacheScreen> {
  Library get db => widget.db;
  late int _group = widget.group == -100 ? -1 : widget.group;
  late Future<List<Map>> _books = _load();
  final _status = <String, String>{};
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
    return (book['type'] as int) & (8 | 32 | 64) != 0;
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

  Future<void> _batch(String mode, List<Map> books, {bool upload = false}) async {
    final export = mode == 'EPUB' || mode == 'TXT';
    final targets = books.where((b) => export
        ? (b['type'] as int) & 8 != 0 : b['origin'] != 'loc_book').toList();
    if (targets.isEmpty || _busy) return;
    if (!upload) {
      final ok = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text('${export ? '导出 $mode' : mode} · ${targets.length} 本'),
        content: Text('将通过原书源下载缺失内容。${export ? '成功的书籍将交给系统分享。' : ''}退出此页将停止批量任务。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('开始')),
        ],
      ));
      if (!mounted || ok != true) return;
    }
    setState(() { _busy = true; _stop = false; _status.clear(); });
    final files = <XFile>[];
    try {
      if (upload) {
        _upload = await _confirmUpload(context, targets.length, mode);
        if (_upload == null || _stop) return;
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
          if (!local && !await db.hasDirectory(url) && !_stop) await widget.refresh(book);
          final entries = await db.directory(url);
          if (_stop) break;
          if (entries.isEmpty) throw const FormatException('目录为空');
          if (!local) {
            final media = (book['type'] as int) & 96 != 0;
            final cached = media ? (await savedMedia(db, url)).keys.toSet() : await db.cachedPages(url);
            if (_stop) break;
            if (_Download.active.containsKey((db, url))) throw const FormatException('已有下载任务');
            final first = mode == '从当前章下载'
                ? (book['durChapterIndex'] as int).clamp(0, entries.length - 1) : 0;
            final task = _Download(db, book, entries, cached, first, entries.length - 1);
            _active = task;
            void progress() {
              if (mounted) setState(() => _status[url] = '已缓存 ${task.cached.length}/${entries.length}');
            }
            task.addListener(progress);
            try {
              await task.run(false);
            } finally {
              task.removeListener(progress);
              _active = null;
            }
            if (_stop || task.timedOut || (!task.completed && task.failed.isEmpty)) {
              _stop = true;
              _status[url] = task.timedOut ? '后台传输已超时，请重新开始下载' : '已停止';
              break;
            }
            if (task.failed.isNotEmpty) throw FormatException(task.failed.values.first);
          }
          if (export) {
            final file = XFile(await db.exportText(book, entries, mode == 'EPUB', _uuid()));
            if (_stop) break;
            if (upload) {
              await _upload!.uploadBook(file);
              _status[url] = '已上传到 WebDAV';
              continue;
            }
            files.add(file);
          }
          _status[url] = export ? '已生成 $mode' : '下载完成';
        } catch (error) {
          _status[url] = _stop ? '已停止' : '$error';
        } finally {
          if (_stop && _status[url] == '准备中') _status[url] = '已停止';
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

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map>>(
    future: _books,
    builder: (context, snapshot) {
      final books = snapshot.connectionState == ConnectionState.done ? snapshot.data ?? <Map>[] : <Map>[];
      return Scaffold(
        appBar: AppBar(title: const Text('离线缓存'), actions: [
          if (_busy) IconButton(tooltip: '停止', onPressed: _cancel, icon: const Icon(Icons.stop))
          else ...[
            PopupMenuButton<int>(
              icon: const Icon(Icons.folder_outlined), tooltip: '分组',
              onSelected: (id) => setState(() { _group = id; _books = _load(); _status.clear(); }),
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
          ],
        ]),
        body: SafeArea(child: snapshot.hasError ? Center(child: Text('${snapshot.error}'))
            : snapshot.connectionState != ConnectionState.done ? const Center(child: CircularProgressIndicator())
            : books.isEmpty ? const Center(child: Text('此分组没有可缓存的书籍'))
            : ListView.builder(itemCount: books.length, itemBuilder: (_, i) {
                final book = books[i];
                final url = book['bookUrl'];
                return ListTile(
                  title: Text(book['name']), enabled: !_busy,
                  subtitle: Text(_status[url] ?? (book['origin'] == 'loc_book' ? '本地书籍' : book['originName'] ?? '网络书籍')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.open(book),
                );
              })),
      );
    },
  );
}
