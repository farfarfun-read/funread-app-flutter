import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart';
import 'library_contents.dart';
import 'source_reader.dart';

class OnlineBookInfo extends StatefulWidget {
  const OnlineBookInfo({
    super.key, required this.library, required this.matches, required this.colors, required this.cover,
    required this.search, required this.read, required this.savedAction, required this.editOrigin,
    required this.pickGroups, required this.prompt, this.ink = false,
  });

  final Library library;
  final List<(Map, Map)> matches;
  final Map colors;
  final Widget Function(Map) cover;
  final Future<void> Function(String) search, editOrigin;
  final Future<void> Function(String, {int? chapter, int? position, bool preview}) read;
  final Future<void> Function(Map, String) savedAction;
  final Future<(List<Map>, int, bool)?> Function(int) pickGroups;
  final bool ink, prompt;

  @override
  State<OnlineBookInfo> createState() => _OnlineBookInfoState();
}

class _OnlineBookInfoState extends State<OnlineBookInfo> {
  int _index = 0, _request = 0, _mask = 0;
  List<Map> _groups = const [];
  List<Map>? _chapters;
  Map? _saved, _details;
  String? _error;
  bool _busy = false;
  Library get db => widget.library;
  Map get _source => widget.matches[_index].$1;
  Map get _book => _saved ?? _details ?? widget.matches[_index].$2;

  @override
  void initState() {
    super.initState();
    _load();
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

  Future<bool> _keep(Map book) async {
    if (!widget.prompt || !mounted) return false;
    return await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        title: Text(context.label('add_to_bookshelf', '放入书架')),
        content: Text(context.label('check_add_bookshelf', '是否将《%s》放入书架？').replaceFirst('%s', book['name'])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.label('no', '否'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
        ],
      ),
    ) ?? false;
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
    bool keep = !preview;
    final temporary = book['type'] & 1024 != 0;
    try {
      if (preview && mounted) {
        await widget.read(url, chapter: jump?.$1, position: jump?.$2, preview: temporary);
        if (temporary) keep = await _keep(book);
      }
    } finally {
      if (temporary) await db.finishPreview(book, keep);
    }
    if (temporary && !keep) return;
    if (_mask != 0 && (existing == null || temporary)) await db.assignGroups([book], _groups, _mask, false);
    await _reloadSaved(url);
  }

  Future<void> _reloadSaved(String url) async {
    final book = await db.book(url);
    final groups = await db.groups(all: true);
    if (!mounted) return;
    setState(() {
      _saved = book;
      _groups = groups;
      _mask = book?['group'] ?? 0;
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
          await SharePlus.instance.share(ShareParams(text: "${book['name']} ${book['author'] ?? ''}\n${book['bookUrl']}"));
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
            await widget.savedAction(book, action);
            await _reloadSaved(book['bookUrl']);
          } else if (action == 'source') {
            await _origin();
          } else if (action == 'group') {
            final choice = await widget.pickGroups(_mask);
            if (choice != null && mounted) setState(() { _groups = choice.$1; _mask = choice.$2; });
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
    final toc = _error != null ? context.label('error_load_toc', '加载目录失败')
        : chapters == null ? context.label('loading', '加载中…') : chapters.first['title'];
    return PopScope(
      canPop: !_busy,
      child: BookInfoScreen(
        book: {
          'name': book['name'] ?? '', 'author': book['author'] ?? '', 'by': book['author'] ?? '',
          'intro': book['customIntro'] ?? book['intro'] ?? '',
          'shelf': _saved != null, 'from': book['originName'] ?? '',
          'latest': chapters?.last['title'] ?? book['latestChapterTitle'] ?? '',
          'group': [for (final group in _groups)
            if ((group['groupId'] > 0 || group['groupId'] == -9223372036854775808) &&
                _mask & (group['groupId'] as int) != 0) group['groupName']].join(' · '),
          'toc': book['durChapterTitle'] ?? toc,
          'kinds': bookKinds(book),
          'error': _error,
        },
        colors: widget.colors, ink: widget.ink, cover: (_) => widget.cover(book),
        actions: const ['刷新', '拷贝书籍 URL', '拷贝目录 URL'],
        onAction: _act,
      ),
    );
  }
}
