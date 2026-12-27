import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'source_reader.dart';

const bookExtensions = ['txt', 'md', 'epub', 'umd', 'mobi', 'azw', 'azw3', 'pdf'];
const archiveExtensions = ['zip', 'rar', '7z'];

Future<String> importPrivateBook(
  Library db,
  Directory directory,
  String name,
  Future<void> Function(String) save,
) async {
  final ext = name.split('.').last.toLowerCase();
  if (!name.contains('.') ||
      name.contains(RegExp(r'[/\\\x00]')) ||
      name.length > 512 ||
      !bookExtensions.contains(ext)) {
    throw const FormatException('文件名或电子书类型无效');
  }
  final parent = await Directory('${directory.path}/books').create(recursive: true);
  final stage = await parent.createTemp();
  final path = '${stage.path}/book.$ext';
  try {
    await save(path);
    int? pages;
    if (ext == 'pdf') {
      final document = await PdfDocument.openFile(path);
      try {
        pages = document.pagesCount;
      } finally {
        await document.close();
      }
    }
    return await db.importLocal(path, name, pages: pages);
  } catch (_) {
    // A lost reply may follow a successful commit. Never discard a published private copy.
    if (await db.book(path) == null) await stage.delete(recursive: true);
    rethrow;
  }
}

Future<String> chapterText(
  Library db,
  Map book,
  Map? source,
  List<Map> chapters,
  int index, {
  bool refresh = false,
}) async {
  final text = await _chapterSource(db, book, source, chapters, index, refresh);
  return (await db.filtered(book, [text])).single;
}

Future<String> _chapterSource(
  Library db,
  Map book,
  Map? source,
  List<Map> chapters,
  int index,
  bool refresh,
) async {
  final row = chapters[index];
  if (book['origin'] == 'loc_book') return db.localChapter(row);
  if (row['isVolume'] == 1) return '';
  if (!refresh) {
    final cached = await db.cachedText(row);
    if (cached != null) return cached;
  }
  if (source == null) throw const FormatException('未找到当前书源');
  final String? next = index + 1 < chapters.length ? chapters[index + 1]['url'] : null;
  final body = await onlineChapter(source, row, next);
  await db.cacheText(source, row, body);
  return body;
}

String _uuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return [
    for (var i = 0; i < 16; i++)
      '${[4, 6, 8, 10].contains(i) ? '-' : ''}${bytes[i].toRadixString(16).padLeft(2, '0')}',
  ].join();
}

class OfflineBook extends StatefulWidget {
  const OfflineBook({super.key, required this.library, required this.book});
  final Library library;
  final Map book;
  @override
  State<OfflineBook> createState() => _OfflineBookState();
}

class _OfflineBookState extends State<OfflineBook> {
  Library get db => widget.library;
  String get url => widget.book['bookUrl'];
  bool get local => widget.book['origin'] == 'loc_book';
  List<Map> _chapters = [];
  Set<int> _cached = {};
  String? _error;
  bool _busy = false;
  int _request = 0, _first = 0, _last = 0, _at = 0;
  final _matches = <(int, int, String)>[];
  final _failed = <int, String>{};
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final entries = await db.directory(url);
      final cached = local ? <int>{} : await db.cachedPages(url);
      if (!mounted) return;
      if (entries.isEmpty) throw const FormatException('目录为空');
      setState(() {
        _chapters = entries;
        _last = entries.length - 1;
        _cached = cached;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  bool _available(int i) => local || _chapters[i]['isVolume'] == 1 || _cached.contains(_chapters[i]['index']);

  void _cancel() {
    _request++;
    setState(() => _busy = false);
  }

  Future<void> _run(String action) async {
    if (_busy) return;
    final keyword = _search.text.trim();
    if (action == '搜索' && keyword.isEmpty) return;
    final generation = ++_request;
    setState(() {
      _busy = true;
      _failed.clear();
      _matches.clear();
      _at = _first;
    });
    try {
      if (action == '清空缓存') {
        final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清空本书的全部正文缓存？'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
            ],
          ),
        );
        if (yes != true || !mounted) return;
        await db.clearText(url);
        _cached.clear();
        return;
      }
      Map? source;
      for (var i = _first; i <= _last; i++) {
        if (!mounted || generation != _request) return;
        if (_available(i) && action != '搜索' && action != '重新下载') continue;
        if (!_available(i) && action == '搜索') continue;
        try {
          if (!local && (!_available(i) || action == '重新下载')) {
            source ??= await db.source(false, widget.book['origin']);
          }
          final text = await chapterText(db, widget.book, source, _chapters, i, refresh: action == '重新下载');
          if (!mounted || generation != _request) return;
          if (!local) _cached.add(_chapters[i]['index']);
          if (action == '搜索') {
            for (final hit in keyword.allMatches(text)) {
              final start = max(0, hit.start - 18), end = min(text.length, hit.end + 38);
              _matches.add((i, hit.start, text.substring(start, end).replaceAll('\n', ' ')));
              if (_matches.length >= 1000) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('只显示前 1000 条，请缩小章节范围')));
                return;
              }
            }
          }
        } catch (e) {
          if (!mounted || generation != _request) return;
          _failed[i] = '$e';
        }
        setState(() => _at = i + 1);
      }
      if (!mounted || generation != _request || _failed.isNotEmpty) return;
      if (action == 'TXT' || action == 'EPUB') {
        final path = await db.exportText(
          widget.book,
          _chapters.sublist(_first, _last + 1),
          action == 'EPUB',
          _uuid(),
        );
        if (!mounted || generation != _request) return;
        await SharePlus.instance.share(ShareParams(files: [XFile(path)], title: widget.book['name']));
      } else if (action == '搜索' && _matches.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('所选章节中没有匹配内容')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted && generation == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _chapters.length;
    final missing = List.generate(count, (i) => i).where((i) => !_available(i)).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.book['name']),
        actions: [
          if (!local)
            IconButton(
              tooltip: '清空缓存',
              onPressed: _busy ? null : () => _run('清空缓存'),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!))
          : count == 0
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Text('已离线 ${count - missing}/$count    范围 ${_first + 1} – ${_last + 1}'),
                    if (count > 1)
                      RangeSlider(
                        max: (count - 1).toDouble(),
                        divisions: count - 1,
                        values: RangeValues(_first.toDouble(), _last.toDouble()),
                        onChanged: _busy
                            ? null
                            : (range) => setState(() {
                                _first = range.start.round();
                                _last = range.end.round();
                              }),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final label in [
                          if (!local) ...['下载缺失', '重新下载'],
                          'TXT',
                          'EPUB',
                        ])
                          TextButton(
                            onPressed: _busy ? null : () => _run(label),
                            child: Text(['TXT', 'EPUB'].contains(label) ? '导出 $label' : label),
                          ),
                      ],
                    ),
                    if (missing > 0) const Text('导出会下载缺失的章节，搜索只查已离线内容。'),
                    TextField(
                      controller: _search,
                      enabled: !_busy,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _run('搜索'),
                      decoration: InputDecoration(
                        hintText: '搜索正文',
                        suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => _run('搜索')),
                      ),
                    ),
                    if (_busy)
                      Row(
                        children: [
                          Expanded(child: LinearProgressIndicator(value: (_at - _first) / (_last - _first + 1))),
                          TextButton(onPressed: _cancel, child: const Text('停止')),
                        ],
                      ),
                    if (_failed.isNotEmpty)
                      ListTile(
                        title: Text('${_failed.length} 章失败'),
                        subtitle: Text(_failed.values.first, maxLines: 2),
                      ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: _matches.isEmpty ? count : _matches.length,
                        itemBuilder: (context, i) {
                          final (index, offset, excerpt) = _matches.isEmpty ? (i, 0, '') : _matches[i];
                          final row = _chapters[index];
                          return ListTile(
                            title: Text(row['title']),
                            subtitle: excerpt.isEmpty ? null : Text(excerpt),
                            leading: Icon(
                              _failed.containsKey(index)
                                  ? Icons.error_outline
                                  : _available(index)
                                  ? Icons.offline_pin
                                  : Icons.cloud_outlined,
                            ),
                            onTap: _busy ? null : () => Navigator.pop(context, (row['index'] as int, offset)),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
