part of 'library_backup.dart';

// The previous secure-store format was [address, user, password]. Keep that
// prefix so upgrades and rollbacks can both read a saved connection.
bool remoteServerIds(Map<String, List<dynamic>> entries) {
  final used = <int>{};
  final reserved = {for (final row in entries.values) if (row.length == 4) row[3]};
  var next = DateTime.now().millisecondsSinceEpoch;
  var changed = false;
  for (final entry in entries.entries) {
    final values = entry.value;
    if (entry.key.isEmpty || Dav._controls.hasMatch(entry.key) || values.length < 3 || values.length > 4 ||
        !values.take(3).every((field) => field is String) ||
        values.length == 4 && values[3] is! int) {
      throw const FormatException('书库配置无效');
    }
    Dav._address(values[0], values[1], values[2]);
    if (values.length == 4 && values[3] > 0 && used.add(values[3])) continue;
    while (used.contains(next) || reserved.contains(next)) {
      next++;
    }
    entries[entry.key] = [...values.take(3), next];
    used.add(next++);
    changed = true;
  }
  return changed;
}

class RemoteFile {
  const RemoteFile(this.name, {this.folder = false, this.size = 0, this.modified = 0, this.revision});
  final String name;
  final bool folder;
  final int size, modified;
  final String? revision;

  bool get archive => archiveExtensions.contains(name.split('.').last.toLowerCase());

  factory RemoteFile.fromDav(Map entry) {
    var modified = 0;
    try {
      modified = HttpDate.parse(entry['modified']).millisecondsSinceEpoch;
    } on HttpException {
      // An absent or invalid last-modified header sorts with undated files.
    }
    return RemoteFile(entry['name'], folder: entry['directory'], size: entry['size'], modified: modified,
        revision: entry['deletable'] ? entry['etag'] : null);
  }
}

List<RemoteFile> orderedRemoteBooks(Iterable<RemoteFile> files, {required bool byName, required bool ascending}) {
  // Kotlin's sortedWith preserves PROPFIND order for ties. List.sort is unstable.
  final entries = files.indexed.toList()..sort((a, b) {
    final left = a.$2, right = b.$2;
    if (left.folder != right.folder) return left.folder ? -1 : 1;
    final order = byName ? compareBookNames(left.name, right.name) : left.modified.compareTo(right.modified);
    if (order == 0) return a.$1.compareTo(b.$1);
    return ascending ? order : -order;
  });
  return [for (final entry in entries) entry.$2];
}

typedef RemoteArchiveImporter = Future<bool> Function(Future<void> Function(String), {
  String? archiveName, Future<void> Function(File)? onImported,
});

class RemoteBooks extends StatefulWidget {
  const RemoteBooks({
    super.key, required this.dav, required this.useDefault, required this.library, required this.directory,
    required this.colors, this.openBook, this.importArchive, this.bookFolder, this.help, this.firstHelp,
  });
  final Dav dav;
  final bool useDefault;
  final Library library;
  final Directory directory;
  final Map<String, int> colors;
  final Future<void> Function(String)? openBook;
  final RemoteArchiveImporter? importArchive;
  final Uri? bookFolder;
  final Future<void> Function()? help, firstHelp;

  @override
  State<RemoteBooks> createState() => _RemoteBooksState();
}

enum _RemoteAction { name, time, refresh, servers, help, log }

class _RemoteBooksState extends State<RemoteBooks> {
  final _search = TextEditingController();
  final _selected = <RemoteFile>{};
  final _shelf = <String, List<Map>>{};
  final _path = <String>[];
  List<RemoteFile> _rows = [];
  var _sort = _RemoteAction.time;
  var _ascending = false, _loading = false, _busy = false;
  var _revision = 0, _request = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.firstHelp != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          try {
            await widget.firstHelp!();
          } catch (_) {
            _message('帮助文件加载失败');
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _readShelf() async {
    final books = await widget.library.books();
    if (!mounted) return;
    _shelf.clear();
    for (final book in books) {
      final String origin = book['origin'] ?? '';
      if (origin != 'loc_book' && !origin.startsWith('webDav::') && !origin.startsWith('loc_book::')) continue;
      final archive = bookArchiveName(book);
      final String? filename = book['originName'];
      for (final key in <String>{?archive, ?filename}) {
        _shelf.putIfAbsent(key, () => []).add(book);
      }
    }
  }

  List<String> get _directory => [if (widget.useDefault) 'books', ..._path];
  bool _added(RemoteFile row) => _shelf.containsKey(row.name);
  bool _available(RemoteFile row) => !row.folder && !_added(row);
  bool _matches(RemoteFile row) => _search.text.trim().isEmpty || row.name.contains(_search.text);

  Future<void> _load() async {
    final request = ++_request;
    _revision++;
    setState(() {
      _selected.clear();
      _rows = [];
      _loading = true;
      _error = null;
    });
    try {
      final files = await widget.dav.remoteBooks(_directory);
      if (!mounted || request != _request) return;
      await _readShelf();
      if (!mounted || request != _request) return;
      _rows = files;
    } catch (_) {
      if (mounted && request == _request) _error = '获取 WebDav 书籍失败，请检查网络、账号和目录后刷新';
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _add(List<RemoteFile> files, {Map? previous}) async {
    if (_busy || files.isEmpty) return;
    final revision = _revision;
    final folder = widget.bookFolder;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('add_to_bookshelf', '放入书架')),
        scrollable: true,
        content: Text([
          previous != null ? '重新下载并关联这本书？' : '下载并加入书架（${files.length}）？',
          ...files.take(5).map((row) => row.name),
          if (files.length > 5) '…',
          if (folder != null) '同时将原文件保存到所选书籍目录，不覆盖同名文件。'
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('ok', '确认'))),
        ],
      ),
    );
    if (!mounted || confirmed != true || revision != _revision) return;
    setState(() => _busy = true);
    final failed = <String>[];
    var added = 0, copyFailures = 0;
    try {
      for (final row in files) {
        if (!mounted) return;
        Future<void> save(String path) => widget.dav.downloadBook(_directory, row, File(path));
        Future<void> copy(File file) async {
          if (folder == null) return;
          try {
            await saveSharedBook(file, row.name, folder, library: widget.directory);
          } catch (_) {
            copyFailures++;
          }
        }
        try {
          if (row.archive) {
            if (widget.importArchive == null) throw const FormatException('无法导入压缩包');
            if (!await widget.importArchive!(save, archiveName: row.name, onImported: copy)) continue;
          } else {
            final path = await importPrivateBook(widget.library, widget.directory, row.name, save,
                previous: previous, redownload: previous != null);
            await copy(File(path));
          }
          added++;
          _selected.remove(row);
        } catch (error) {
          final reason = error is FormatException && const {
            '本地章节已有修改，已保留原书', '书籍已变更，请刷新后重试',
            '所选文件缺少进度或书签对应的章节，已保留原书',
          }.contains(error.message) ? error.message : '请刷新后重试';
          failed.add('${row.name}  $reason');
        }
      }
      if (!mounted) return;
      await _readShelf();
      if (failed.isNotEmpty || copyFailures > 0) {
        _message([
          '成功 $added，失败 ${failed.length}', if (failed.isNotEmpty) failed.first,
          if (copyFailures > 0) '书架副本已保留，$copyFailures 个原文件无法另存，请检查目录授权或同名文件',
        ].join('\n'));
      } else if (added > 0) {
        _message('添加书架成功');
      }
    } finally {
      if (mounted) setState(() { _busy = false; _revision++; });
    }
  }

  Future<String?> _archiveUrl(RemoteFile row, List<Map> books, Uri folder) async {
    final doc = await savedArchiveDocument(folder, row.name);
    if (!mounted) return null;
    if (doc == null) {
      final yes = await confirmLocalImport(context, widget.colors,
          context.label('archive_not_found', '未能在书籍保存目录找到压缩文件，是否重新导入？'));
      if (!mounted || yes != true) return null;
    }
    return chooseArchiveBook(context, widget.library, widget.directory, widget.colors, row.name, books,
      (path) => doc == null ? widget.dav.downloadBook(_directory, row, File(path)) : copyLocalBook(doc, path),
      onExtracted: doc != null ? null : (file) async {
        try {
          await saveSharedBook(file, row.name, folder, library: widget.directory);
        } catch (_) {
          _message('压缩包无法另存，请检查目录授权或同名文件');
        }
      },
    );
  }

  Future<void> _openArchive(RemoteFile row, List<Map> books, Uri folder) async {
    setState(() => _busy = true);
    try {
      String? url;
      try {
        url = await _archiveUrl(row, books, folder);
      } on FileSystemException {
        // Losing the folder grant must not lock the reader out of private copies.
        if (!mounted) return;
        final copies = [for (final book in books)
          if (book['origin'] == 'loc_book' && !(book['bookUrl'] as String).startsWith('pending-local:')) book];
        if (copies.isEmpty) rethrow;
        _message('无法访问压缩包，使用书架上的副本');
        url = (await chooseStoredBook(context, copies))?['bookUrl'];
      }
      if (!mounted || url == null) return;
      await widget.openBook?.call(url);
      if (mounted) await _readShelf();
    } on FormatException catch (error) {
      _message(error.message);
    } finally {
      if (mounted) setState(() { _busy = false; _revision++; });
    }
  }

  Future<void> _open(RemoteFile row, bool reimport) async {
    final books = _shelf[row.name] ?? [];
    if (books.isEmpty || row.archive && reimport) return _add([row]);
    if (row.archive && widget.bookFolder != null) return _openArchive(row, books, widget.bookFolder!);
    final book = await chooseStoredBook(context, books);
    if (!mounted || book == null) return;
    if (reimport || book['origin'] != 'loc_book' || (book['bookUrl'] as String).startsWith('pending-local:')) {
      return _add([row], previous: row.archive ? null : book);
    }
    await widget.openBook?.call(book['bookUrl']);
    if (mounted) await _readShelf();
    if (mounted) setState(() => _revision++);
  }

  void _back() {
    if (_busy) return;
    if (_path.isEmpty) {
      Navigator.maybePop(context);
    } else {
      _path.removeLast();
      _load();
    }
  }

  Future<void> _action(_RemoteAction action) async {
    switch (action) {
      case _RemoteAction.refresh:
        if (!_loading) await _load();
      case _RemoteAction.name || _RemoteAction.time:
        setState(() {
          _ascending = action != _sort || !_ascending;
          _sort = action;
          _revision++;
          _selected.clear();
        });
      case _RemoteAction.servers:
        Navigator.pop(context, true);
      case _RemoteAction.help:
        await widget.help?.call();
      case _RemoteAction.log:
        await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => DiagnosticLog(crash: false, log: diagnostics)));
    }
  }

  Future<void> _dispatch(String method, Object? args, List<RemoteFile> rows) async {
    if (_busy) return;
    try {
      if (method == 'back' || method == 'parent') return _back();
      if (method == 'item') return await _action(_RemoteAction.values[args as int]);
      if (_loading) return;
      if (method == 'filter') {
        setState(() {
          _selected.removeWhere((row) => !_matches(row));
          _revision++;
        });
        return;
      }
      if (args is! Map || args['revision'] != _revision) return;
      void toggle(RemoteFile row) {
        if (!_selected.remove(row)) _selected.add(row);
      }
      switch (method) {
        case 'tap' || 'hold':
          final row = rows[args['index']];
          if (row.folder) {
            _path.add(row.name);
            await _load();
          } else if (_added(row)) {
            await _open(row, method == 'hold');
          } else {
            setState(() { toggle(row); _revision++; });
          }
        case 'all' || 'inverse':
          setState(() {
            if (method == 'inverse') {
              rows.where(_available).forEach(toggle);
            } else if (args['value'] == true) {
              _selected.addAll(rows.where(_available));
            } else {
              _selected.clear();
            }
            _revision++;
          });
        case 'add':
          await _add(rows.where(_selected.contains).toList());
      }
    } catch (_) {
      _message('书库操作失败，请刷新后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = orderedRemoteBooks(_rows.where(_matches), byName: _sort == _RemoteAction.name, ascending: _ascending);
    final count = rows.where(_available).length;
    final colors = widget.colors;
    final config = {
      ...colors,
      'disabled': colors['disabled'] ?? 0xff949494,
      'secondary': colors['secondary'] ?? colors['text'],
      'bottomText': colors['bottomText'] ?? colors['text'],
      'bottom': colors['bottom'] ?? colors['background'],
      'elevation': colors['elevation'] ?? 4,
      'hint': "${context.label('screen', '筛选')} • ${context.label('remote_book', '远程书籍')}",
      'empty': _error ?? context.label('empty', '空'),
      'actionLabel': context.label('refresh', '刷新'),
      'primaryAction': _RemoteAction.refresh.index,
      'local': false,
      'labels': {
        'clear': context.label('clear', '清除'),
        'sort': context.label('sort', '排序'),
        'overflow': context.label('more_options', '更多选项'),
        'parent': context.label('go_back', '上级'),
        'inverse': context.label('revert_selection', '反选'),
        'add': context.label('add_to_bookshelf', '放入书架'),
      },
      'sortActions': {
        _RemoteAction.name.index: context.label('sort_by_name', '名称排序'),
        _RemoteAction.time.index: context.label('sort_by_lastUpdateTime', '更新时间排序'),
      },
      'actions': {
        _RemoteAction.servers.index: context.label('server_config', '服务器配置'),
        if (widget.help != null) _RemoteAction.help.index: context.label('help', '帮助'),
        _RemoteAction.log.index: context.label('log', '日志'),
      },
    };
    return PopScope(
      canPop: !_busy && _path.isEmpty,
      onPopInvokedWithResult: (popped, _) { if (!popped && !_busy) _back(); },
      child: Scaffold(body: ImportFilesView(
        config: config, search: _search,
        rows: [
          for (final file in rows) {
            'name': file.name, 'folder': file.folder, 'book': _added(file), 'reimport': _added(file),
            'type': file.name.split('.').last, 'size': bookFileSize(file.size),
            'date': bookFileDate(file.modified), 'checked': _selected.contains(file),
          },
        ],
        state: {
          'path': "${widget.useDefault ? 'books/' : '/'}${_path.map((name) => '$name/').join()}",
          'parent': _path.isNotEmpty, 'loading': _loading || (_busy && ModalRoute.isCurrentOf(context) == true),
          'sort': _sort.index, 'empty': !_loading && rows.isEmpty,
        },
        selection: {
          'enabled': !_loading && !_busy && _selected.isNotEmpty,
          'all': count > 0 && rows.where(_available).every(_selected.contains),
          'count': selectionCount(context, _selected.length, count),
          'revision': _revision,
        },
        invoke: (method, [args]) => _dispatch(method, args, rows),
      )),
    );
  }
}
