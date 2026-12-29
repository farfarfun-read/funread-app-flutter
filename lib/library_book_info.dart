import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart';
import 'library_contents.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'source_reader.dart';

Future<bool?> confirmRemoveBook(BuildContext context, {required bool privateCopy}) {
  var removeFile = false;
  return showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(builder: (_, update) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      title: Text(context.label('draw', '提醒')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.label('sure_del', '是否确认删除？')),
        if (privateCopy) CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(context.label('delete_book_file', '删除源文件')),
          subtitle: const Text('仅删除应用内的副本'),
          value: removeFile,
          onChanged: (value) => update(() => removeFile = value == true),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
        TextButton(onPressed: () => Navigator.pop(dialog, removeFile), child: Text(context.label('yes', '是'))),
      ],
    )),
  );
}

// Consume the reader's back action, including toolbar back, after its own menus have closed.
void attachPreviewPrompt(ModalRoute<void> route, String name, Future<void> Function() save) {
  route.addLocalHistoryEntry(LocalHistoryEntry(onRemove: () {
    scheduleMicrotask(() async {
      final context = route.subtreeContext;
      if (!route.isCurrent || context == null) return;
      final keep = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          title: Text(context.label('add_to_bookshelf', '放入书架')),
          content: SizedBox(width: 480, child: Text(context.label('check_add_bookshelf',
              '是否将《%s》放入书架？').replaceFirst('%s', name))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.label('no', '否'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
          ],
        ),
      );
      if (!route.isCurrent || !context.mounted) return;
      if (keep == false) {
        Navigator.pop(context);
      } else if (keep == true) {
        try {
          await save();
        } catch (error) {
          if (!route.isCurrent || !context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
          attachPreviewPrompt(route, name, save);
        }
      } else {
        attachPreviewPrompt(route, name, save);
      }
    });
  }));
}

class LibraryBookInfo extends StatefulWidget {
  LibraryBookInfo({
    super.key, required this.library, required this.matches, required this.colors, required this.cover,
    required this.search, required this.read, required this.savedAction, required this.editOrigin,
    required this.pickGroups, this.ink = false,
    this.saved, this.groups = const [], this.hasToc = true, this.deleteAlert = true,
  }) : assert(saved != null || matches.isNotEmpty);

  final Map? saved;
  final List<Map> groups;
  final bool hasToc, deleteAlert;
  final Library library;
  final List<(Map, Map)> matches;
  final Map colors;
  final Widget Function(Map, {bool background}) cover;
  final Future<void> Function(String) search, editOrigin;
  final Future<void> Function(String, {int? chapter, int? position, Future<void> Function()? keepPreview}) read;
  final Future<String?> Function(Map, String) savedAction;
  final Future<(List<Map>, int, bool)?> Function(int) pickGroups;
  final bool ink;

  @override
  State<LibraryBookInfo> createState() => _LibraryBookInfoState();
}

class _LibraryBookInfoState extends State<LibraryBookInfo> {
  int _index = 0, _request = 0, _mask = 0;
  List<Map> _groups = const [];
  List<Map>? _chapters;
  Map? _saved, _details;
  String? _error;
  bool _busy = false;
  late bool _deleteAlert = widget.deleteAlert;
  Library get db => widget.library;
  Map get _source => widget.matches[_index].$1;
  Map get _book => _saved ?? _details ?? widget.matches[_index].$2;

  @override
  void initState() {
    super.initState();
    _saved = widget.saved;
    _groups = widget.groups;
    _mask = _saved?['group'] ?? 0;
    if (_saved == null) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final source = _source;
    setState(() {
      _error = null;
      _chapters = null;
      _details = null;
    });
    try {
      final data = await onlineDetails(source, widget.matches[_index].$2);
      if (!mounted || request != _request) return;
      if ((data['name'] ?? '').trim().isEmpty) throw const FormatException('未识别到书名');
      setState(() => _details = data);
      final entries = await onlineDirectory(source, data);
      if (mounted && request == _request) setState(() => _chapters = entries);
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = '$error');
    }
  }

  Future<void> _origin() async {
    if (widget.matches.length == 1) {
      await widget.search(_book['name']);
      return;
    }
    final choice = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(context.label('change_origin', '换源')),
        children: [
          for (final (i, (_, row)) in widget.matches.indexed)
            ListTile(
              selected: i == _index,
              title: Text(row['originName']),
              subtitle: Text(row['latestChapterTitle'] ?? ''),
              onTap: () => Navigator.pop(dialog, i),
            ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == _index) return;
    _index = choice;
    await _load();
  }

  Future<void> _open(String action) async {
    final data = _details;
    final chapters = _chapters;
    if (data == null || chapters == null) {
      throw FormatException(_error ?? context.label('loading', '加载中…'));
    }
    (int, int)? jump;
    if (action == 'toc') {
      jump = await chooseChapter(context, db, data, [
        for (final (i, chapter) in chapters.indexed) {...chapter, 'index': i, 'isVolume': chapter['volume'] == true ? 1 : 0},
      ], 0);
      if (!mounted || jump == null) return;
    }
    final url = data['bookUrl'] as String;
    final preview = action != 'shelf';
    final existing = await db.book(url);
    if (!mounted) return;
    if (existing == null) {
      if (preview) {
        await db.previewOnline(data, chapters, _source['lastUpdateTime']);
      } else {
        await db.onlineBook(data, chapters, _source['lastUpdateTime']);
      }
    } else if (existing['origin'] != data['origin'] || existing['name'] != data['name'] || existing['author'] != data['author']) {
      throw const FormatException('书籍已变更，请重新打开');
    }
    final book = existing ?? await db.book(url);
    if (book == null) throw const FormatException('书籍已删除');
    final temporary = (book['type'] as int) & 1024 != 0;
    var kept = false;
    Future<void> save() async {
      await db.finishPreview(book, true);
      kept = true;
    }
    if (preview) {
      try {
        if (mounted) await widget.read(url, chapter: jump?.$1, position: jump?.$2, keepPreview: temporary ? save : null);
      } finally {
        if (temporary && !kept) await db.finishPreview(book, false);
      }
      if (temporary && !kept) return;
    } else if (temporary) {
      await save();
    }
    if (_mask != 0 && (existing == null || temporary)) await db.assignGroups([book], _groups, _mask, false);
    await _reloadSaved(url);
  }

  Future<void> _reloadSaved(String url) async {
    if (!mounted) return;
    final book = await db.book(url);
    if (!mounted) return;
    if (book == null) {
      Navigator.pop(context);
      return;
    }
    final groups = await db.groups(all: true);
    if (!mounted) return;
    setState(() {
      _saved = book;
      _groups = groups;
      _mask = book['group'] ?? 0;
    });
  }

  Future<void> _act(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final book = _book;
      switch (action) {
        case 'name':
        case 'author':
          if ((book[action] ?? '').isNotEmpty) await widget.search(book[action]);
        case 'origin':
          await widget.editOrigin(book['origin']);
        case 'photo':
          await showDialog<void>(
            context: context,
            builder: (_) => Dialog(child: AspectRatio(aspectRatio: 5 / 7, child: InteractiveViewer(child: widget.cover(book)))),
          );
        case '分享':
          await SharePlus.instance.share(ShareParams(text: [
            book['name'], book['author'] ?? '',
            if (book['origin'] == 'loc_book') book['customIntro'] ?? book['intro'] ?? '' else book['bookUrl'],
          ].where((v) => v != '').join('\n')));
        case '删除提醒':
          await widget.savedAction(book, action);
          if (mounted) setState(() => _deleteAlert = !_deleteAlert);
        case '日志':
          await Navigator.push<void>(context, MaterialPageRoute(
            builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
          ));
        case '拷贝书籍 URL':
        case '拷贝目录 URL':
          final value = action == '拷贝书籍 URL' ? book['bookUrl'] : book['tocUrl'];
          if (value == null || value.isEmpty) throw const FormatException('地址为空');
          await Clipboard.setData(ClipboardData(text: value));
        case '刷新':
        case '更新目录':
          if (_saved == null) {
            await _load();
          } else {
            await widget.savedAction(book, '更新目录');
            await _reloadSaved(book['bookUrl']);
          }
        default:
          if (_saved != null) {
            final next = await widget.savedAction(book, action);
            await _reloadSaved(next ?? book['bookUrl']);
          } else if (action == 'source') {
            await _origin();
          } else if (action == 'group') {
            final choice = await widget.pickGroups(_mask);
            if (choice != null && mounted) {
              setState(() { _groups = choice.$1; _mask = choice.$2; });
              if (_mask > 0) await _open('shelf');
            }
          } else {
            await _open(action);
          }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final chapters = _chapters;
    final local = book['origin'] == 'loc_book';
    final String url = book['bookUrl'];
    final int type = book['type'] ?? 0;
    final toc = _error != null ? context.label('error_load_toc', '加载目录失败')
        : chapters == null ? context.label('loading', '加载中…') : chapters.first['title'];
    return PopScope(
      canPop: !_busy || _chapters == null && _saved == null,
      child: BookInfoScreen(
        book: {
          'name': book['name'] ?? '', 'author': book['author'] ?? '', 'by': book['author'] ?? '',
          'intro': book['customIntro'] ?? book['intro'] ?? '',
          'shelf': _saved != null, 'from': book['originName'] ?? '',
          'local': local, 'hasToc': widget.hasToc,
          '允许更新': book['canUpdate'] == 1, '删除提醒': _deleteAlert,
          'latest': _saved == null ? chapters?.last['title'] ?? book['latestChapterTitle'] ?? ''
              : book['latestChapterTitle'] ?? '',
          'group': [for (final group in _groups)
            if ((group['groupId'] > 0 || group['groupId'] == -9223372036854775808) &&
                _mask & (group['groupId'] as int) != 0) group['groupName']].join(' · '),
          'toc': _saved == null ? toc : book['durChapterTitle'] ?? '',
          'kinds': bookKinds(book),
          'error': _error,
        },
        colors: widget.colors, ink: widget.ink, cover: (_) => widget.cover(book),
        backgroundCover: (_) => widget.cover(book, background: true),
        actions: [
          if (!local) '刷新',
          if (_saved != null) '置顶',
          '拷贝书籍 URL', if (!local) '拷贝目录 URL',
          if (_saved != null && !local) '允许更新',
          '删除提醒',
          if (_saved != null && !local) '清理缓存',
          '日志',
          if (_saved != null && type & 8 != 0 && !url.endsWith('.pdf')) '离线、搜索与导出',
          if (_saved != null && type & 96 != 0) '媒体离线',
        ],
        onAction: _act,
      ),
    );
  }
}
