import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'library_backup.dart' show Dav, savedExportDav;
import 'source_reader.dart';
import 'transfers.dart';

part 'cache.dart';

const bookExtensions = ['txt', 'md', 'epub', 'umd', 'mobi', 'azw', 'azw3', 'pdf'];
const archiveExtensions = ['zip', 'rar', '7z'];

Future<void> updateOnlineDirectory(Library db, Map book) async {
  final source = await db.runtimeSource(await db.source(false, book['origin']));
  final details = (book['tocUrl'] ?? '').isEmpty ? await onlineDetails(source, book) : book;
  final chapters = await onlineDirectory(source, details);
  await db.onlineBook(details, chapters, source['lastUpdateTime'], previous: book['lastCheckTime']);
}

// A restored book may have no directory yet. Keep failures inside the reader so it can offer 换源.
Future<Map> openReader(Library db, String mode, String url, {int? active, Future<String?> Function(Map)? recover}) async {
  final state = await db.reader(mode, url, active: active);
  if (state['book']['origin'] == 'loc_book') return state;
  if (state['source'] == null && recover != null) {
    final next = await recover(state['book']);
    if (next != null) return db.reader(mode, next);
  }
  if (state['count'] != 0) return state;
  await updateOnlineDirectory(db, state['book']);
  return db.reader(mode, url, active: active);
}

// A restored shelf can refer to files outside this installation.
Future<File?> privateBookFile(Directory directory, String path) async {
  final file = File(path);
  if (file.parent.parent.path != '${directory.path}/books' ||
      !bookExtensions.any((ext) => path.endsWith('/book.$ext')) ||
      !await file.exists() || await file.resolveSymbolicLinks() != path) {
    return null;
  }
  return file;
}

Future<String> importPrivateBook(
  Library db,
  Directory directory,
  String name,
  Future<void> Function(String) save, {
  Map? previous,
}) async {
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
    return await db.importLocal(path, name, pages: pages, previous: previous);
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
  int index,
) async {
  final text = (await chapterSource(db, book, source, chapters, index)).text;
  final row = chapters[index];
  return (await db.filtered(book, [text], chapter: row['rawTitle'] ?? row['title'])).single;
}

Future<ChapterContent> chapterSource(
  Library db,
  Map book,
  Map? source,
  List<Map> chapters,
  int index, {
  ChapterRefresh? refresh,
  bool Function()? live,
}) async {
  final row = chapters[index];
  if (book['origin'] == 'loc_book') return ChapterContent(await db.localChapter(row));
  if (row['isVolume'] == 1) return const ChapterContent('');
  if (refresh == null) {
    final cached = await db.cachedChapter(row);
    if (cached != null) return cached;
  }
  if (source == null) throw const FormatException('未找到当前书源');
  final range = refresh == ChapterRefresh.after || refresh == ChapterRefresh.all;
  if (range && _Download.active.containsKey((db, book['bookUrl']))) throw const FormatException('本书正在下载');
  final String? next = index + 1 < chapters.length ? chapters[index + 1]['url'] : null;
  if (live != null && !live()) return const ChapterContent('');
  final body = await onlineChapterPage(source, row, next, book: book);
  if (live != null && !live()) return const ChapterContent('');
  if (range && _Download.active.containsKey((db, book['bookUrl']))) throw const FormatException('本书正在下载');
  await db.cacheText(source, row, body, refresh: refresh);
  return body;
}

Future<void> prefetchChapters(
  Library db, Map book, Map? source, List<Map> chapters, int current, int count, bool Function() live,
) async {
  if (source == null || book['origin'] == 'loc_book' || count <= 0) return;
  bool ready() => live() && !_Download.active.containsKey((db, book['bookUrl']));
  var failures = 0;
  for (final step in [1, -1]) {
    final limit = step == 1 ? count : min(count, 5);
    for (var distance = 1; distance <= limit; distance++) {
      final i = current + step * distance;
      if (i < 0 || i >= chapters.length) break;
      if (!ready()) return;
      final row = chapters[i];
      if (row['isVolume'] == 1 || row['isVip'] == 1 || row['isPay'] == 1) continue;
      try {
        await chapterSource(db, book, source, chapters, i, live: ready);
      } catch (_) {
        // A failed speculative read must not interrupt the open chapter.
        if (++failures >= 3) return;
      }
    }
  }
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

typedef BookMatches = ({String query, List<(int, int)> hits, int selected});

class _Download extends ChangeNotifier {
  _Download(this.db, this.book, this.chapters, this.cached, this.first, this.last) : at = first;

  static final active = <(Library, String), _Download>{};
  final Library db;
  final Map book;
  final List<Map> chapters;
  final Set<int> cached;
  final int first, last;
  final failed = <int, String>{};
  int at;
  bool foregroundOnly = false, timedOut = false, completed = false;
  void Function()? abort;
  (Library, String) get key => (db, book['bookUrl'] as String);
  bool get live => active[key] == this;

  void stop() {
    if (!live) return;
    active.remove(key);
    unawaited(setTransfer(this, null).catchError((Object error) => debugPrint('停止下载通知失败  $error')));
    abort?.call();
    notifyListeners();
  }

  Future<void> run(bool refresh) async {
    active[key] = this;
    final media = (book['type'] as int) & 96 != 0;
    var hasMedia = media;
    Map? source;
    try {
      try {
        await setTransfer(this, '离线下载', onTimeout: () {
          if (!live) return;
          timedOut = true;
          failed[at.clamp(first, last)] = '后台传输已超时，请重新开始下载';
          stop();
        });
      } catch (_) {
        // Foreground-only downloads still work when notifications are denied.
        foregroundOnly = true;
        if (live) notifyListeners();
      }
      if (!live) return;
      await db.saveDownloadRange(key.$2, chapters[first]['url'], chapters[last]['url']);
      if (!media && !refresh) {
        final pictures = await db.pictureChapters(key.$2);
        if (pictures.isNotEmpty) {
          pictures.removeAll((await savedMedia(db, key.$2)).keys);
          cached.removeAll(pictures);
        }
      }
      for (var i = first; live && i <= last; i++) {
        final row = chapters[i];
        if (row['isVolume'] == 1 || (!refresh && cached.contains(row['index']))) continue;
        try {
          source ??= await db.runtimeSource(await db.source(false, book['origin']));
          if (!live) return;
          if (media) {
            await cacheMediaChapter(
              db,
              source,
              row,
              book: book,
              nextChapter: i + 1 < chapters.length ? chapters[i + 1]['url'] : null,
              audio: (book['type'] as int) & 32 != 0,
              live: () => live,
              cancel: (f) => abort = f,
            );
          } else {
            final page = await chapterSource(db, book, source, chapters, i,
                refresh: refresh ? ChapterRefresh.current : null, live: () => live);
            if (page.images.isNotEmpty && live) {
              hasMedia = true;
              await cacheMediaChapter(db, source, row, book: book, audio: false, page: page,
                  live: () => live, cancel: (f) => abort = f);
            }
          }
          if (!live) return;
          cached.add(row['index']);
        } catch (error) {
          if (!live) return;
          failed[i] = '$error';
        } finally {
          abort = null;
        }
        at = i + 1;
        notifyListeners();
      }
      if (hasMedia && live) await cleanMedia(db);
      completed = live;
    } catch (error) {
      if (live) failed[last] = '$error';
    } finally {
      stop();
    }
  }
}

Future<void> downloadChapters(Library db, Map book, List<Map> chapters, int first, int last,
    ValueChanged<String> report) async {
  if (first < 1 || last < first || last > chapters.length) throw const FormatException('请选择有效的章节范围');
  final cached = await db.cachedPages(book['bookUrl']);
  final task = _Download(db, book, chapters, cached, first - 1, last - 1);
  if (_Download.active.containsKey(task.key)) throw const FormatException('本书正在下载');
  unawaited(task.run(false).then((_) {
    if (task.failed.isNotEmpty) {
      report('下载失败 ${task.failed.length} 章，${task.failed.values.first}');
    } else if (task.completed) {
      report('离线缓存完成');
    }
  }));
}

void stopDownloads(Library db) {
  for (final task in _Download.active.values.where((task) => task.db == db).toList()) {
    task.stop();
  }
}

Future<Dav?> _confirmUpload(BuildContext context, int count, String format) async {
  final dav = await savedExportDav();
  try {
    if (context.mounted && await showDialog<bool>(
      context: context, builder: (dialog) => AlertDialog(
        title: Text('上传 $count 本 $format 到 WebDAV？'),
        content: Text('将下载缺失的章节并上传到 ${dav.root.resolve("books/")}。同名文件不会覆盖。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('上传')),
        ],
      ),
    ) == true && context.mounted) {
      return dav;
    }
  } catch (_) {
    dav.close();
    rethrow;
  }
  dav.close();
  return null;
}

class OfflineBook extends StatefulWidget {
  const OfflineBook({super.key, required this.library, required this.book, this.onMatches, this.query = ''});
  final ValueChanged<BookMatches>? onMatches;
  final String query;
  final Library library;
  final Map book;
  @override
  State<OfflineBook> createState() => _OfflineBookState();
}

class _OfflineBookState extends State<OfflineBook> {
  Library get db => widget.library;
  String get url => widget.book['bookUrl'];
  bool get media => (widget.book['type'] as int) & 96 != 0;
  _Download? _task;
  Dav? _upload;
  bool get local => widget.book['origin'] == 'loc_book';
  List<Map> _chapters = [];
  Set<int> _cached = {};
  String? _error;
  bool _busy = false, _resume = false;
  int _request = 0, _first = 0, _last = 0, _at = 0;
  final _matches = <(int, int, String, String)>[];
  final _scroll = ScrollController();
  String _query = '';
  Map<int, String> _failed = {};
  late final _search = TextEditingController(text: widget.query);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request++;
    _upload?.close();
    _task?.removeListener(_changed);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _attach(_Download task) {
    _task = task;
    _chapters = task.chapters;
    _cached = task.cached;
    _failed = task.failed;
    _first = task.first;
    _last = task.last;
    _at = task.at;
    _busy = true;
    task.addListener(_changed);
  }

  void _changed() {
    final task = _task!;
    setState(() {
      _at = task.at;
      if (!task.live) {
        task.removeListener(_changed);
        _task = null;
        _busy = false;
      }
    });
  }

  Future<void> _load() async {
    final task = _Download.active[(db, url)];
    if (task != null) {
      _attach(task);
      return;
    }
    try {
      final entries = await db.directory(url);
      final cached = local
          ? <int>{}
          : media
          ? (await savedMedia(db, url)).keys.toSet()
          : await db.cachedPages(url);
      final range = local ? null : await db.downloadRange(url);
      if (!mounted) return;
      if (entries.isEmpty) throw const FormatException('目录为空');
      setState(() {
        _chapters = entries;
        _last = entries.length - 1;
        _cached = cached;
        if (range case [String start, String end]) {
          final first = entries.indexWhere((row) => row['url'] == start);
          final last = entries.indexWhere((row) => row['url'] == end);
          if (first >= 0 && last >= first && Iterable.generate(last - first + 1, (i) => i + first).any((i) => !_available(i))) {
            _first = first;
            _last = last;
            _resume = true;
          }
        }
      });
      if (!media && widget.query.isNotEmpty) await _run('搜索');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  bool _available(int i) => local || _chapters[i]['isVolume'] == 1 || _cached.contains(_chapters[i]['index']);

  void _cancel() {
    _request++;
    _upload?.close();
    _task?.stop();
    setState(() => _busy = false);
  }

  void _select(int result, Map row, int offset) {
    if (_matches.isNotEmpty && widget.onMatches != null) {
      widget.onMatches!((
        query: _query,
        hits: [for (final hit in _matches) (_chapters[hit.$1]['index'] as int, hit.$2)],
        selected: result,
      ));
    }
    Navigator.pop(context, (row['index'] as int, offset));
  }

  Future<void> _splitEpub() async {
    var scope = '${_first + 1}-${_last + 1}', size = '1';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('EPUB 分卷导出'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              initialValue: scope,
              decoration: const InputDecoration(labelText: '章节范围', helperText: '例如 1-5,8,10-18，重复章节只导出一次'),
              onChanged: (value) => scope = value.trim(),
            ),
            TextFormField(
              initialValue: size,
              decoration: const InputDecoration(labelText: '每卷章节数'),
              keyboardType: TextInputType.number,
              onChanged: (value) => size = value.trim(),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('生成并分享')),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run('EPUB', split: (scope, int.tryParse(size) ?? 0));
  }

  Future<void> _run(String action, {bool upload = false, (String, int)? split}) async {
    if (_busy) return;
    final keyword = _search.text.trim();
    if (action == '搜索' && keyword.isEmpty) return;
    final generation = ++_request;
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _query = action == '搜索' ? keyword : '';
      _busy = true;
      _failed.clear();
      _matches.clear();
      _at = _first;
    });
    Dav? dav;
    try {
      if (upload) {
        dav = await _confirmUpload(context, 1, action);
        if (dav == null || !mounted || generation != _request) return;
        _upload = dav;
      }
      if (action == '下载缺失' || action == '重新下载') {
        _resume = false;
        final task = _Download(db, widget.book, _chapters, _cached, _first, _last);
        _attach(task);
        unawaited(task.run(action == '重新下载'));
        return;
      }
      if (action == '清空缓存') {
        final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清空本书的全部缓存？'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
            ],
          ),
        );
        if (yes != true || !mounted) return;
        await db.clearText(url);
        _resume = false;
        await cleanMedia(db);
        if (!mounted || generation != _request) return;
        _cached = media ? <int>{} : await db.cachedPages(url);
        return;
      }
      Map? source;
      final volumes = split == null ? null : await db.epubPlan(split.$1, _chapters.length, split.$2);
      final selected = volumes?.expand((part) => part) ??
          Iterable<int>.generate(_last - _first + 1, (i) => _first + i);
      for (final i in selected) {
        if (!mounted || generation != _request) return;
        if (_available(i) != (action == '搜索')) continue;
        try {
          if (!local && !_available(i)) {
            source ??= await db.runtimeSource(await db.source(false, widget.book['origin']));
          }
          final text = await chapterText(db, widget.book, source, _chapters, i);
          if (!mounted || generation != _request) return;
          if (!local) _cached.add(_chapters[i]['index']);
          if (action == '搜索') {
            for (final hit in keyword.allMatches(text)) {
              var start = max(0, hit.start - 18), end = min(text.length, hit.end + 38);
              if (start > 0 && text.codeUnitAt(start) & 0xfc00 == 0xdc00) start--;
              if (end < text.length && text.codeUnitAt(end) & 0xfc00 == 0xdc00) end++;
              _matches.add((i, hit.start, text.substring(start, hit.start), text.substring(hit.end, end)));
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
        if (volumes == null) setState(() => _at = i + 1);
      }
      if (!mounted || generation != _request || _failed.isNotEmpty) return;
      if (action == 'TXT' || action == 'EPUB') {
        final files = <XFile>[];
        final names = <String>{};
        for (var i = 0; i < (volumes?.length ?? 1); i++) {
          final entries = volumes == null
              ? _chapters.sublist(_first, _last + 1)
              : [for (final index in volumes[i]) _chapters[index]];
          final file = XFile(await db.exportText(widget.book, entries, action == 'EPUB', _uuid(),
              volume: volumes == null ? null : i + 1));
          if (!mounted || generation != _request) return;
          if (!names.add(file.name)) throw const FormatException('分卷文件重名，请在文件名中加入 epubIndex');
          files.add(file);
          if (volumes != null) {
            final fraction = files.length / volumes.length;
            setState(() => _at = _first + (fraction * (_last - _first + 1)).round());
          }
        }
        if (dav == null) {
          await SharePlus.instance.share(ShareParams(files: files, title: widget.book['name']));
        } else {
          await dav.uploadBook(files.single);
          if (mounted && generation == _request) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已上传到 WebDAV')));
          }
        }
      } else if (action == '搜索' && _matches.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('所选章节中没有匹配内容')));
      }
    } catch (error) {
      if (mounted && generation == _request) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      dav?.close();
      if (_upload == dav) _upload = null;
      if (mounted && generation == _request && _task == null) setState(() => _busy = false);
    }
  }

  Widget _controls(int count, int missing) => SingleChildScrollView(
    primary: false,
    child: Column(
      children: [
        Text('已离线 ${count - missing}/$count    范围 ${_first + 1} – ${_last + 1}'),
        if (_resume) const Text('已恢复上次范围，点击“下载缺失”继续'),
        if (count > 1)
          RangeSlider(
            max: (count - 1).toDouble(),
            divisions: count - 1,
            values: RangeValues(_first.toDouble(), _last.toDouble()),
            onChanged: _busy
                ? null
                : (range) => setState(() {
                    _matches.clear();
                    _resume = false;
                    _first = range.start.round();
                    _last = range.end.round();
                  }),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final label in [
              if (!local) ...['下载缺失', '重新下载'],
              if (!media) ...['TXT', 'EPUB'],
            ])
              TextButton(
                onPressed: _busy ? null : () => _run(label),
                child: Text(['TXT', 'EPUB'].contains(label) ? '导出 $label' : label),
              ),
            if (!media)
              TextButton(onPressed: _busy ? null : _splitEpub, child: const Text('EPUB 分卷')),
            if (!media)
              PopupMenuButton<String>(
                tooltip: '上传到 WebDAV', enabled: !_busy, icon: const Icon(Icons.cloud_upload_outlined),
                onSelected: (format) => _run(format, upload: true),
                itemBuilder: (_) => [
                  for (final format in ['TXT', 'EPUB']) PopupMenuItem(value: format, child: Text('上传 $format 到 WebDAV')),
                ],
              ),
          ],
        ),
        if (!media && missing > 0) const Text('导出会下载缺失的章节，搜索只查已离线内容。'),
        if (!media)
          TextField(
            controller: _search,
            enabled: !_busy,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              if (_matches.isNotEmpty) setState(_matches.clear);
            },
            onSubmitted: (_) => _run('搜索'),
            decoration: InputDecoration(
              hintText: '搜索正文',
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => _run('搜索')),
            ),
          ),
        if (_task != null)
          Text(_task!.foregroundOnly ? '无法启用后台通知，请保持应用在前台' : '返回后继续下载，可重新打开本页停止'),
        if (_busy)
          Row(
            children: [
              Expanded(child: LinearProgressIndicator(value: (_at - _first) / (_last - _first + 1))),
              TextButton(onPressed: _cancel, child: const Text('停止')),
            ],
          ),
        if (_failed.isNotEmpty)
          ListTile(title: Text('${_failed.length} 章失败'), subtitle: Text(_failed.values.first, maxLines: 2)),
        if (_matches.isNotEmpty)
          Row(
            children: [
              Expanded(child: Text('找到 ${_matches.length} 处')),
              IconButton(
                tooltip: '首条结果',
                onPressed: () => _scroll.jumpTo(0),
                icon: const Icon(Icons.vertical_align_top),
              ),
              IconButton(
                tooltip: '末条结果',
                onPressed: () => _scroll.jumpTo(_scroll.position.maxScrollExtent),
                icon: const Icon(Icons.vertical_align_bottom),
              ),
            ],
          ),
      ],
    ),
  );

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
                child: LayoutBuilder(
                  builder: (context, bounds) => Column(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: bounds.maxHeight * .8),
                        child: _controls(count, missing),
                      ),
                      Expanded(
                        child: ListView.builder(
                          controller: _scroll,
                          itemCount: _matches.isEmpty ? count : _matches.length,
                          itemBuilder: (context, i) {
                            final (index, offset, before, after) = _matches.isEmpty ? (i, 0, '', '') : _matches[i];
                            final row = _chapters[index];
                            return ListTile(
                              title: Text(row['title']),
                              subtitle: _matches.isEmpty
                                  ? null
                                  : Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(text: before.replaceAll('\n', ' ')),
                                          TextSpan(
                                            text: _query,
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.primary,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          TextSpan(text: after.replaceAll('\n', ' ')),
                                        ],
                                      ),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              leading: Icon(
                                _failed.containsKey(index)
                                    ? Icons.error_outline
                                    : _available(index)
                                    ? Icons.offline_pin
                                    : Icons.cloud_outlined,
                              ),
                              onTap: _busy ? null : () => _select(i, row, offset),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

final _staging = <String>{};
final _folderName = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

class MediaFiles {
  MediaFiles(this.directory, this.chapter, this.count, this.audio);
  final String directory, chapter;
  final int count;
  final bool audio;
  File file(int i) => File('$directory/$i');
}

Future<Map<int, MediaFiles>> savedMedia(Library db, String url, {int? index}) async {
  final result = <int, MediaFiles>{};
  for (final entry in await db.mediaList(url)) {
    if (index != null && entry[0] != index) continue;
    final List info = jsonDecode(entry[2]);
    final String id = info[0];
    if (!_folderName.hasMatch(id) || info[1] < 1 || info[1] > 4000) continue;
    final files = MediaFiles('${db.directoryPath}/media/$id', entry[1], info[1], info[2]);
    if (await files.file(0).exists()) result[entry[0]] = files;
  }
  return result;
}

Future<void> cleanMedia(Library db) async {
  final root = Directory('${db.directoryPath}/media');
  if (!await root.exists()) return;
  final folders = await root.list(followLinks: false).where((dir) => dir is Directory).toList();
  final live = {..._staging, for (final row in await db.liveMedia()) jsonDecode(row)[0]};
  for (final dir in folders) {
    final id = dir.uri.pathSegments.where((v) => v.isNotEmpty).last;
    if (_folderName.hasMatch(id) && !live.contains(id) && !_staging.contains(id) && await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

Future<void> cacheMediaChapter(
  Library db,
  Map source,
  Map chapter, {
  required Map book,
  required bool audio,
  ChapterContent? page,
  String? nextChapter,
  required bool Function() live,
  required void Function(void Function()) cancel,
}) async {
  final links = page?.images ?? await onlineMedia(source, chapter, audio: audio, nextChapter: nextChapter, book: book);
  final targets = page != null ? links
      : audio ? [links.first] : [for (final int i in mangaChapter(links, false, false, 0)[3]) links[i]];
  if (targets.isEmpty || targets.length > 4000) throw const FormatException('媒体数量超出范围');
  final id = _uuid();
  final stage = Directory('${db.directoryPath}/media/$id');
  _staging.add(id);
  var published = false;
  try {
    await stage.create(recursive: true);
    for (final (i, target) in targets.indexed) {
      if (!live()) return;
      await downloadMedia(target, source, File('${stage.path}/$i'), audio, cancel);
    }
    if (!live()) return;
    await db.cacheMedia(source, chapter, jsonEncode([id, targets.length, audio]), page: page);
    published = true;
  } finally {
    _staging.remove(id);
    if (!published && await stage.exists()) await stage.delete(recursive: true);
  }
}
