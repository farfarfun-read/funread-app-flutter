import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'app_labels.dart';
import 'document_tree.dart';
import 'file_manager.dart' show pickExportDirectory;
import 'import_files.dart';
import 'library_offline.dart';
import 'local_book_files.dart';
import 'reader_choice.dart';
import 'reader_theme.dart';
import 'selection_bar.dart';

const importRuleHint = '使用js处理文件名变量src，将书名作者分别赋值到变量name author';

Future<String?> editBookImportRule(BuildContext context, Map colors, String current) {
  var rule = current;
  return showDialog<String>(
    context: context,
    builder: (dialog) => readerAlert(
      colors,
      context.label('import_file_name', '导入文件名'),
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(importRuleHint),
          TextFormField(
            initialValue: current,
            maxLines: 8,
            minLines: 2,
            maxLength: 4096,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))],
            decoration: const InputDecoration(hintText: 'js'),
            onChanged: (value) => rule = value,
          ),
        ],
      ),
      [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: () => Navigator.pop(dialog, rule), child: Text(context.label('dialog_confirm', '确定'))),
      ],
    ),
  );
}

typedef PickImportGroups = Future<Map<int, String>?> Function(int mask);
typedef AddArchive = Future<bool> Function(
  String name,
  Future<void> Function(String) save,
  Map<int, String> groups,
  String? charset,
);

class LocalBookImport extends StatefulWidget {
  const LocalBookImport({
    super.key,
    required this.db,
    required this.directory,
    required this.colors,
    required this.save,
    required this.open,
    required this.pickGroups,
    required this.archive,
    this.folder,
    this.initialGroups = const {},
  });

  final Library db;
  final Directory directory;
  final Map colors;
  final Uri? folder;
  final Map<int, String> initialGroups;
  final Future<void> Function(String, Object) save;
  final Future<void> Function(String) open;
  final PickImportGroups pickGroups;
  final AddArchive archive;

  @override
  State<LocalBookImport> createState() => _LocalBookImportState();
}

enum _Action { name, size, time, folder, scan, rule, files, charset, group }

class _LocalBookImportState extends State<LocalBookImport> {
  final _search = TextEditingController();
  final _path = <(Uri, String)>[];
  final _rows = <StorageDocument>[];
  final _selected = <StorageDocument>{};
  final _shelf = <String, List<Map>>{};
  late int _sort = widget.db.localBookImportSort;
  late Map<int, String> _groups = widget.initialGroups;
  String? _charset;
  int _request = 0, _revision = 0;
  bool _loading = false, _busy = false, _shelfLoaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final folder = widget.folder;
      if (folder != null) {
        _root(folder, remember: false);
      } else {
        _action(_Action.folder);
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _message(Object message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$message')));
  }

  Future<void> _readShelf() async {
    final books = await widget.db.books();
    if (!mounted) return;
    _shelf.clear();
    for (final book in books) {
      if (book['origin'] != 'loc_book' && (book['type'] as int) & 256 == 0) continue;
      _shelf.putIfAbsent(book['originName'], () => []).add(book);
      if (bookArchiveName(book) case final String archive when archive != book['originName']) {
        _shelf.putIfAbsent(archive, () => []).add(book);
      }
    }
    _shelfLoaded = true;
  }

  Future<void> _root(Uri folder, {required bool remember}) async {
    final name = folder.pathSegments.where((part) => part.isNotEmpty).lastOrNull ?? '';
    final label = folder.scheme == 'content' ? name.split('/').last.split(':').last : name;
    _path
      ..clear()
      ..add((folder, label));
    await _load(remember: remember);
  }

  Future<void> _load({bool scan = false, bool remember = false}) async {
    if (_path.isEmpty) return;
    final token = ++_request;
    final folder = _path.last.$1;
    setState(() {
      _loading = true;
      _rows.clear();
      _selected.clear();
      _revision++;
    });
    Future<void> read(bool persist) async {
      await for (final chunk in localBookFiles(folder, scan: scan, persist: persist)) {
        if (!mounted || token != _request) return;
        setState(() {
          _rows.addAll(chunk);
          _revision++;
        });
      }
    }

    var pickAgain = false;
    try {
      if (!_shelfLoaded) await _readShelf();
      if (!mounted || token != _request) return;
      try {
        await read(remember);
      } on FileSystemException {
        if (!remember || folder.scheme != 'content' || _rows.isNotEmpty || !mounted || token != _request) rethrow;
        // Some document providers only grant temporary access to the selected tree.
        await read(false);
        if (mounted && token == _request) _message('此文件夹仅限本次访问');
        return;
      }
      if (remember && mounted && token == _request) await widget.save('importBookPath', folder.toString());
    } catch (e) {
      if (token == _request) {
        _message(e);
        if (!scan && !remember && _path.length == 1 && e is FileSystemException) {
          _path.clear();
          pickAgain = true;
        }
      }
    } finally {
      if (mounted && token == _request) setState(() => _loading = false);
    }
    if (pickAgain && mounted && token == _request) await _action(_Action.folder);
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_path.length < 2) {
      Navigator.pop(context);
    } else {
      _path.removeLast();
      await _load();
    }
  }

  Future<void> _action(_Action action) async {
    if (_busy || _loading && action == _Action.files) return;
    try {
      switch (action) {
        case _Action.name || _Action.size || _Action.time:
          await widget.save('localBookImportSort', action.index);
          if (mounted) {
            setState(() {
              _sort = action.index;
              _revision++;
            });
          }
        case _Action.folder:
          final selection = await pickExportDirectory(context, widget.colors, pickFiles: () => _action(_Action.files));
          if (mounted && selection != null) await _root(selection.$1, remember: true);
        case _Action.scan:
          if (_path.isEmpty) {
            await _action(_Action.folder);
          } else {
            await _load(scan: true);
          }
        case _Action.rule:
          final rule = await editBookImportRule(context, widget.colors, widget.db.bookImportFileName);
          if (rule != null && mounted) await widget.save('bookImportFileName', rule);
        case _Action.charset:
          final next = await showDialog<String>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: Text(context.label('set_charset', '设置编码')),
              children: [
                for (final value in const ['', ...exportCharsets, 'UTF-16BE'])
                  ListTile(
                    title: Text(value.isEmpty ? '自动识别' : value),
                    trailing: value == (_charset ?? '') ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(dialog, value),
                  ),
              ],
            ),
          );
          if (mounted && next != null) setState(() => _charset = next.isEmpty ? null : next);
        case _Action.group:
          final groups = await widget.pickGroups(_groups.keys.fold(0, (a, b) => a | b));
          if (mounted && groups != null) setState(() => _groups = groups);
        case _Action.files:
          final files = await openFiles(
            acceptedTypeGroups: [
              const XTypeGroup(label: '电子书', extensions: [...bookExtensions, ...archiveExtensions]),
            ],
          );
          if (mounted && files.isNotEmpty) await _add([for (final file in files) (file.name, file.saveTo)]);
      }
    } catch (e) {
      _message(e);
    }
  }

  Future<void> _add(List<(String, Future<void> Function(String))> files) async {
    if (_busy || files.isEmpty) return;
    setState(() => _busy = true);
    var added = 0;
    final failures = <String>[];
    try {
      for (final (name, save) in files) {
        if (!mounted) return;
        final archive = archiveExtensions.contains(name.split('.').last.toLowerCase());
        try {
          if (archive) {
            if (!await widget.archive(name, save, _groups, _charset)) continue;
          } else {
            await importPrivateBook(widget.db, widget.directory, name, save, charset: _charset, groups: _groups);
          }
          added++;
        } catch (error) {
          failures.add(archive && error is FormatException ? '$name  压缩包导入失败，${error.message}' : '$name  $error');
        }
      }
      if (!mounted) return;
      await _readShelf();
      _selected.removeWhere((row) => _shelf.containsKey(row.name));
      if (failures.isNotEmpty) {
        _message('成功 $added，失败 ${failures.length}\n${failures.first}');
      } else if (added > 0) {
        _selected.clear();
        _message('添加书架成功');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _revision++;
        });
      }
    }
  }

  Future<void> _delete() async {
    final picked = _selected.toList();
    if (picked.isEmpty) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('delete', '删除')),
        content: Text('永久删除选中的 ${picked.length} 个原文件？\n${picked.take(4).map((file) => file.name).join('\n')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('delete', '删除'))),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => _busy = true);
    try {
      await deleteDocuments(picked);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _load();
      }
    }
  }

  Future<String?> _savedBook(List<Map> books) async {
    final Map? book = books.length == 1
        ? books.first
        : await showDialog<Map>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: Text(context.label('start_read', '开始阅读')),
              children: [
                for (final row in books)
                  ListTile(
                    title: Text(row['name']),
                    subtitle: Text(row['author']),
                    onTap: () => Navigator.pop(dialog, row),
                  ),
              ],
            ),
          );
    return book?['bookUrl'];
  }

  Future<String?> _archiveBook(StorageDocument doc, List<Map> books) async {
    final root = await Directory('${widget.directory.path}/books').create(recursive: true);
    final stage = await root.createTemp('read-');
    try {
      final path = '${stage.path}/archive';
      await copyLocalBook(doc, path);
      if (!mounted) return null;
      final List entries;
      try {
        entries = await widget.db.unpack(path);
      } on FormatException {
        // Existing private copies remain readable if the archive can no longer be decoded.
        if (!mounted) return null;
        _message('无法读取压缩包，使用书架上的副本');
        return await _savedBook(books);
      }
      if (!mounted) return null;
      if (entries.isEmpty) {
        throw FormatException(context.label('unsupport_archivefile_entry', '压缩文件内没有支持的文件'));
      }
      final index = entries.length == 1 ? 0 : await readerChoice(
        context, context.label('start_read', '开始阅读'), [for (final row in entries) row[1]], colors: widget.colors,
      );
      if (!mounted || index == null) return null;
      final String name = entries[index][1];
      await _readShelf();
      if (!mounted) return null;
      final saved = _shelf[name];
      if (saved != null) return await _savedBook(saved);
      final confirmed = await readerDialog<bool>(
        context: context,
        builder: (dialog) => readerAlert(widget.colors, context.label('draw', '提醒'),
          Text(context.label('no_book_found_bookshelf', '未在书架上找到所选书籍, 是否重新导入？')), [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
          ]),
      );
      if (!mounted || confirmed != true) return null;
      // Use the staging key, not a substring search on the displayed name.
      final file = File('${stage.path}/entries/${entries[index][0]}');
      return await importPrivateBook(widget.db, widget.directory, name, (target) async {
        await file.rename(target);
      }, charset: _charset, groups: _groups, archiveName: doc.name);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _open(StorageDocument doc, List<Map> books) async {
    setState(() => _busy = true);
    try {
      final archive = archiveExtensions.contains(doc.name.split('.').last.toLowerCase());
      final url = archive ? await _archiveBook(doc, books) : await _savedBook(books);
      if (url == null || !mounted) return;
      await widget.open(url);
      if (mounted) await _readShelf();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _revision++;
        });
      }
    }
  }

  bool _available(StorageDocument row) => !row.folder && !_shelf.containsKey(row.name);

  bool _matches(StorageDocument row) => _search.text.trim().isEmpty || row.name.contains(_search.text);

  Future<void> _dispatch(String method, Object? args, List<StorageDocument> rows) async {
    if (method == 'filter') {
      setState(() {
        _selected.removeWhere((row) => !_matches(row));
        _revision++;
      });
      return;
    }
    if (_busy) return;
    try {
      if (method == 'back' || method == 'parent') {
        await _back();
        return;
      }
      if (method == 'item') {
        await _action(_Action.values[args as int]);
        return;
      }
      if (args is! Map || args['revision'] != _revision || _loading) return;
      void toggle(StorageDocument row) {
        if (!_selected.remove(row)) _selected.add(row);
      }

      switch (method) {
        case 'tap':
          final row = rows[args['index']];
          if (row.folder) {
            _path.add((row.uri, row.name));
            await _load();
          } else if (_shelf[row.name] case final books?) {
            await _open(row, books);
          } else {
            setState(() {
              toggle(row);
              _revision++;
            });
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
          await _add([
            for (final doc in rows.where(_selected.contains)) (doc.name, (path) => copyLocalBook(doc, path)),
          ]);
        case 'delete':
          await _delete();
      }
    } catch (e) {
      _message(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows.where(_matches).toList()..sort((a, b) => compareBookFiles(a, b, _sort));
    final count = rows.where(_available).length;
    final accent = widget.colors['accent'];
    final colors = widget.colors;
    final config = {
      ...colors,
      'disabled': colors['disabled'] ?? 0xff949494,
      'secondary': colors['secondary'] ?? colors['text'],
      'bottomText': colors['bottomText'] ?? colors['text'],
      'bottom': colors['bottom'] ?? colors['background'],
      'elevation': colors['elevation'] ?? 4,
      'accent': accent,
      'hint': "${context.label('screen', '筛选')} • ${context.label('local_book', '本地书籍')}",
      'empty': _path.isEmpty ? context.label('empty_msg_import_book', '点击右上角文件夹图标，选择文件夹') : context.label('empty', '空'),
      'actionLabel': context.label('select_folder', '选择文件夹'),
      'primaryAction': _Action.folder.index,
      'local': true,
      'labels': {
        'clear': context.label('clear', '清除'),
        'sort': context.label('sort', '排序'),
        'overflow': context.label('more_options', '更多选项'),
        'parent': context.label('go_back', '上级'),
        'inverse': context.label('revert_selection', '反选'),
        'add': context.label('add_to_bookshelf', '放入书架'),
        'delete': context.label('delete', '删除'),
        'more': context.label('more', '更多'),
      },
      'sortActions': {
        _Action.name.index: context.label('sort_by_name', '名称排序'),
        _Action.size.index: context.label('sort_by_size', '大小排序'),
        _Action.time.index: context.label('sort_by_time', '时间排序'),
      },
      'actions': {
        _Action.scan.index: context.label('scan_folder', '智能扫描'),
        _Action.rule.index: context.label('import_file_name', '导入文件名'),
        _Action.files.index: context.label('sys_file_picker', '系统文件选择器'),
        _Action.charset.index: context.label('set_charset', '设置编码') + (_charset == null ? '' : '  $_charset'),
        _Action.group.index:
            context.label('change_group', '设置分组') + (_groups.isEmpty ? '' : '  ${_groups.values.join('、')}'),
      },
    };
    return PopScope(
      canPop: !_busy && _path.length < 2,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) _back();
      },
      child: Scaffold(
        body: ImportFilesView(
          config: config,
          search: _search,
          rows: [
            for (final file in rows)
              {
                'name': file.name,
                'folder': file.folder,
                'book': _shelf.containsKey(file.name),
                'type': file.name.split('.').last,
                'size': bookFileSize(file.size),
                'date': bookFileDate(file.modified),
                'checked': _selected.contains(file),
              },
          ],
          state: {
            'path': _path.isEmpty ? '' : "${_path.map((p) => p.$2).join('/')}/",
            'parent': _path.length > 1,
            'loading': _loading || (_busy && ModalRoute.isCurrentOf(context) == true),
            'sort': _sort,
            'empty': !_loading && rows.isEmpty,
          },
          selection: {
            'enabled': !_loading && !_busy && _selected.isNotEmpty,
            'all': count > 0 && rows.where(_available).every(_selected.contains),
            'count': selectionCount(context, _selected.length, count),
            'revision': _revision,
          },
          invoke: (method, [args]) => _dispatch(method, args, rows),
        ),
      ),
    );
  }
}
