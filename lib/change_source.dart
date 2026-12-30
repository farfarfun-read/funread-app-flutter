import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart' show bookSecondary;
import 'reader_theme.dart';
import 'reading_settings.dart' show ReadingText;
import 'search_scope.dart';
import 'source_reader.dart';
import 'wait.dart';

typedef SourcePick = ({Map source, Map book, List<Map> chapters, String? content});

int sourceBookType(Map source) => switch (source['bookSourceType']) {
  1 => 32,
  2 => 64,
  3 => 128 | 8,
  _ => 8,
};

Future<SourcePick?> _preciseSource(Library db, Map row, Map previous, bool Function() active) async {
  final author = bookAuthor(previous['author'] ?? '');
  bool matches(Map row) => row['bookUrl'] != previous['bookUrl'] && row['name'] == previous['name'] &&
      (row['author'] ?? '') == author;
  final source = await db.runtimeSource(row);
  if (!active()) return null;
  final hits = await onlineResults(source, source['searchUrl'], key: previous['name']);
  final hit = hits.where(matches).firstOrNull;
  if (hit == null || !active()) return null;
  final book = (hit['tocUrl'] ?? '').isEmpty ? await onlineDetails(source, hit) : hit;
  if (!matches(book) || !active()) return null;
  final chapters = await onlineDirectory(source, book);
  return active() && chapters.isNotEmpty ? (source: source, book: book, chapters: chapters, content: null) : null;
}

class BatchSourceChange {
  int changed = 0, skipped = 0, failed = 0;
  bool stopped = false;
  String? firstFailure;
  VoidCallback? _abort;

  void stop() {
    stopped = true;
    _abort?.call();
  }

  Future<void> run(Library db, List<Map> books, Map row, int seconds, {
    required ValueChanged<int> progress,
    required Future<bool> Function(Map, SourcePick) apply,
  }) async {
    if (!const SearchScope().accepts(row) || row['bookSourceType'] == 3 || seconds < 0 || seconds > 9999) {
      throw const FormatException('书源或换源间隔无效');
    }
    for (final (index, book) in books.indexed) {
      if (stopped) break;
      progress(index + 1);
      if (book['origin'] == 'loc_book' || book['origin'] == row['bookSourceUrl'] ||
          (book['type'] as int) & 488 != sourceBookType(row)) {
        skipped++;
        continue;
      }
      try {
        final pick = await cancellableSourceRequest(
          () => _preciseSource(db, row, book, () => !stopped),
          (close) {
            _abort = close;
            if (stopped) close();
          },
        );
        _abort = null;
        if (stopped) break;
        if (pick == null) throw const FormatException('未找到同名同作者的书籍及目录');
        if (await apply(book, pick)) {
          changed++;
        } else {
          skipped++;
        }
      } catch (error) {
        if (stopped) break;
        failed++;
        firstFailure ??= "《${book['name']}》 $error";
      } finally {
        _abort = null;
      }
      if (!stopped && seconds > 0 && index + 1 < books.length) {
        final waiting = Completer<void>();
        final timer = Timer(Duration(seconds: seconds), waiting.complete);
        _abort = () {
          if (!waiting.isCompleted) waiting.complete();
        };
        await waiting.future;
        timer.cancel();
        _abort = null;
      }
    }
  }
}

Future<SourcePick?> automaticSource(Library db, Map previous, bool Function() active) async {
  final int kind = (previous['type'] as int) & 488;
  if (kind != 8 && kind != 64 || previous['origin'] == 'loc_book') return null;
  final rows = (await db.allSources(false)).where((s) =>
      s['bookSourceUrl'] != previous['origin'] && sourceBookType(s) == kind &&
      const SearchScope().accepts(s)).toList();
  final result = Completer<SourcePick?>();
  final requests = SourceRequestGroup();
  bool running() => !result.isCompleted && active();
  var cursor = 0;
  Future<void> worker() async {
    while (running() && cursor < rows.length) {
      final row = rows[cursor++];
      try {
        final pick = await _preciseSource(db, row, previous, running);
        if (pick == null || !running()) continue;
        final (:source, :book, :chapters, content: _) = pick;
        var index = await db.sourceChapter(previous['durChapterIndex'] ?? 0, previous['totalChapterNum'] ?? 0,
            previous['durChapterTitle'] ?? '', chapters);
        if (!running()) return;
        while (index < chapters.length && chapters[index]['volume'] == true) {
          index++;
        }
        if (index == chapters.length) continue;
        final chapter = chapters[index];
        final String next = chapters[(index + 1) % chapters.length]['url'];
        if (kind == 64) {
          await onlineMedia(source, chapter, audio: false, nextChapter: next, book: book);
        } else {
          await onlineChapterPage(source, chapter, next, book: book);
        }
        if (running()) result.complete(pick);
      } on Exception {
        // One broken candidate must not cancel the other enabled sources.
        continue;
      }
    }
  }
  unawaited(Future.wait(List.generate(db.sourceWorkers(rows.length), (_) => requests.run(worker))).then<void>((_) {
    if (!result.isCompleted) result.complete(null);
  }, onError: (Object error, StackTrace stack) {
    if (!result.isCompleted) result.completeError(error, stack);
  }));
  return result.future.whenComplete(requests.cancel);
}

class ChangeSourceResults extends StatefulWidget {
  const ChangeSourceResults({
    super.key, required this.library, required this.book, required this.colors,
    required this.settings, required this.save, required this.manage, required this.edit,
    this.chapter, this.reading = false, this.style = const {},
  });
  final Library library;
  final Map book, colors, settings, style;
  final Map? chapter;
  final bool reading;
  final Future<void> Function(Map) save;
  final Future<void> Function() manage;
  final Future<String?> Function(String) edit;

  @override
  State<ChangeSourceResults> createState() => _ChangeSourceState();
}

class _ChangeSourceState extends State<ChangeSourceResults> {
  final _controller = ScrollController();
  final _toc = ScrollController();
  final _filterText = TextEditingController();
  final _filterFocus = FocusNode();
  final _searchRequests = SourceRequestGroup();
  final _selectionRequests = SourceRequestGroup();
  late final _options = {...widget.settings};
  final _sources = <String, Map>{};
  final _items = <String, Map>{};
  final _refreshing = <String>{};
  final _directories = <(String, String), SourcePick>{};
  int _selection = 0, _matched = 0, _cachedChapters = 0;
  List<Map> _rows = [];
  List<String> _groups = [];
  SourcePick? _pick;
  String? _error;
  String _query = '', _last = '';
  int _generation = 0, _done = 0, _total = 0;
  bool _filtering = false, _loading = true, _choosing = false;
  // Turning off loading leaves counts on the current Android rows until the next query.
  late bool _showWords = _words;
  Library get db => widget.library;
  String get _name => widget.book['name'];
  String get _author => bookAuthor(widget.book['author'] ?? '');
  String get _group => _options['group'] ?? '';
  bool get _words => _options['loadWords'] == true;
  bool get _single => widget.chapter != null;
  Color get _text => Color(widget.colors['text']);
  Color get _accent => Color(widget.colors['accent'] ?? widget.colors['primary']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancelSearch();
    _selectionRequests.cancel();
    _controller.dispose();
    _toc.dispose();
    _filterText.dispose();
    _filterFocus.dispose();
    super.dispose();
  }

  bool _active(int id) => mounted && id == _generation;

  int _cancelSearch() {
    _generation++;
    _searchRequests.cancel();
    return _generation;
  }

  bool _inGroup(Map source) => _group.isEmpty || sourceGroups(source).contains(_group);
  bool _matches(Map row) => row['name'] == _name &&
      (_options['checkAuthor'] != true || bookAuthor(row['author'] ?? '').contains(_author));

  Future<void> _load({String? refresh, bool searchIfEmpty = true}) async {
    final id = _cancelSearch();
    _showWords = _words;
    setState(() {
      _loading = true;
      _error = null;
      _total = 0;
    });
    try {
      final sources = await db.allSources(false);
      final cached = await db.candidates(_name);
      if (!_active(id)) return;
      _sources.clear();
      _directories.clear();
      _refreshing.clear();
      _cachedChapters = 0;
      for (final source in sources.where((row) => row['enabled'] == 1)) {
        // An unsaved detail can change to a file source. Replacing a shelf book needs a directory.
        if (source['bookSourceType'] == 3 && (widget.reading || widget.book['lastCheckTime'] != null)) continue;
        if (!_single || (source['bookSourceType'] ?? 0) == 0) _sources[source['bookSourceUrl']] = source;
      }
      _groups = orderedSourceGroups(_sources.values);
      if (_group.isNotEmpty && !_groups.contains(_group)) {
        _options.remove('group');
        await widget.save(_options);
        if (!_active(id)) return;
      }
      _items.clear();
      for (final row in cached) {
        if (_sources[row['origin']] case final Map source) {
          _items[row['bookUrl']] = {...row, 'originName': source['bookSourceName']};
        }
      }
      _update();
      if (refresh != null && _sources.containsKey(refresh)) {
        await _search(only: _single ? null : refresh);
      } else if (searchIfEmpty && _rows.isEmpty && _query.isEmpty && _sources.isNotEmpty) {
        await _search();
      }
    } catch (error) {
      if (_active(id)) _error = '$error';
    } finally {
      if (_active(id)) setState(() => _loading = false);
    }
  }

  Map _scores(String origin) => _options['scores']?[origin] ?? const {};
  String _key(Map row) => jsonEncode([_name, row['author'] ?? '']);
  int _score(Map row) => _scores(row['origin'])[_key(row)] ?? 0;

  Future<void> _vote(Map row, int value) async {
    final scores = {...?_options['scores'] as Map?};
    final origin = row['origin'];
    final values = {..._scores(origin)};
    if (_score(row) == value) {
      values.remove(_key(row));
    } else {
      values[_key(row)] = value;
    }
    if (values.isEmpty) {
      scores.remove(origin);
    } else {
      scores[origin] = values;
    }
    if (await _saveOption('scores', scores)) _update();
  }

  Future<bool> _saveOption(String key, Object value) async {
    final previous = _options[key];
    setState(() => _options[key] = value);
    try {
      await widget.save({..._options});
      return mounted;
    } catch (error) {
      if (!mounted) return false;
      if (_options[key] == value) {
        if (previous == null) {
          _options.remove(key);
        } else {
          _options[key] = previous;
        }
        _update();
      }
      _message(error);
      return false;
    }
  }

  void _update() {
    final totals = <String, int>{};
    int weight(Map row) => totals.putIfAbsent(row['origin'],
        () => _scores(row['origin']).values.cast<int>().fold(0, (a, b) => a + b));
    int index(Map row) => int.tryParse(RegExp(r'^\[(\d+)\]').firstMatch(row['chapterWordCountText'] ?? '')?[1] ?? '') ?? 0;
    final rows = _items.values.where((row) =>
        !_refreshing.contains(row['bookUrl']) && _inGroup(_sources[row['origin']]!) && _matches(row) &&
        (_query.isEmpty || [row['originName'], row['latestChapterTitle'] ?? '']
            .any((value) => value.toLowerCase().contains(_query)))).toList();
    rows.sort((a, b) {
      final score = _score(b).compareTo(_score(a));
      if (score != 0) return score;
      final site = weight(b).compareTo(weight(a));
      if (site != 0) return site;
      if (_showWords) {
        final int first = a['chapterWordCount'] ?? -1, second = b['chapterWordCount'] ?? -1;
        if ((first > 1000) != (second > 1000)) return first > 1000 ? -1 : 1;
        final chapter = index(b).compareTo(index(a));
        if (chapter != 0) return chapter;
        if (first != second) return second.compareTo(first);
      }
      final int left = _sources[a['origin']]!['customOrder'] ?? 0;
      final int right = _sources[b['origin']]!['customOrder'] ?? 0;
      return left != right ? left.compareTo(right) : a['bookUrl'].compareTo(b['bookUrl']);
    });
    final moved = rows.isNotEmpty && _rows.isNotEmpty && rows.first['bookUrl'] != _rows.first['bookUrl'];
    setState(() => _rows = rows);
    if (moved) _scroll('top');
  }

  Future<int> _chapterIndex(List<Map> entries) async {
    if (!widget.reading && !_single) return entries.length - 1;
    final title = widget.chapter?['rawTitle'] ?? widget.chapter?['title'] ?? widget.book['durChapterTitle'];
    final int initial = widget.chapter?['index'] ?? widget.book['durChapterIndex'] ?? 0;
    return db.sourceChapter(initial, _single ? 0 : widget.book['totalChapterNum'] ?? 0, title ?? '', entries);
  }

  Map _withVariable(Map row) => {
    ...row,
    if (row['origin'] == widget.book['origin'] && widget.book['variable'] != null)
      'variable': widget.book['variable'],
  };

  void _remember(Map source, Map book, List<Map> chapters) {
    if (!_sources.containsKey(book['origin'])) return;
    final key = (book['origin'] as String, book['bookUrl'] as String);
    _cachedChapters -= _directories.remove(key)?.chapters.length ?? 0;
    if (_cachedChapters + chapters.length > 30000) return;
    _cachedChapters += chapters.length;
    _directories[key] = (source: source, book: book, chapters: chapters, content: null);
  }

  Future<Map> _enrich(bool Function() active, Map source, Map row) async {
    final book = await _bookInfo(source, row);
    if (source['bookSourceType'] == 3) return book;
    if (!active() || (!_words && _options['loadToc'] != true)) return book;
    final chapters = await onlineDirectory(source, book);
    if (!active()) return book;
    _remember(source, book, chapters);
    book['latestChapterTitle'] = chapters.last['title'];
    if (!_words || (source['bookSourceType'] ?? 0) != 0) return book;
    final i = await _chapterIndex(chapters);
    if (!active()) return book;
    final String title = chapters[i]['title'].trim();
    final heading = '[${i + 1}] ${title.length > 20 ? '${title.substring(0, 20)}…' : title}';
    final watch = Stopwatch()..start();
    try {
      final next = chapters.elementAtOrNull(i + 1)?['url'];
      final text = await onlineChapter(source, chapters[i], next, book: book);
      if (!active()) return book;
      final filtered = await db.filteredChapter(widget.book, chapters[i], text, converter: widget.style['converter'] ?? 0);
      if (!active()) return book;
      final shown = await ReadingText.fromChapter(filtered, {
        'converter': widget.style['converter'], 'indent': widget.style['indent'] ?? 2,
      });
      final count = shown.text.length;
      book['chapterWordCount'] = count;
      book['chapterWordCountText'] = '$heading\n字数：$count';
    } catch (error) {
      book['chapterWordCount'] = -1;
      book['chapterWordCountText'] = '$heading\n获取字数失败：${_reason(error)}';
    }
    book['respondTime'] = watch.elapsedMilliseconds;
    return book;
  }

  Future<void> _search({String? only, bool refreshList = false, bool missingWords = false}) async {
    final id = _cancelSearch();
    _showWords = _words;
    final previous = <String, List<Map>>{};
    if (refreshList) {
      for (final row in _rows) {
        if (missingWords && row['chapterWordCountText'] != null) continue;
        previous.putIfAbsent(row['origin'], () => []).add(row);
      }
    } else {
      _directories.clear();
      _cachedChapters = 0;
    }
    final origins = _sources.keys.where((origin) =>
        (only == null || only == origin) && _inGroup(_sources[origin]!) &&
        (refreshList ? previous.containsKey(origin) : const SearchScope().accepts(_sources[origin]!))).toList();
    final stale = <Map>[];
    _refreshing.clear();
    for (final row in _rows) {
      if ((only == null || only == row['origin']) && (!missingWords || row['chapterWordCountText'] == null)) {
        if (refreshList) {
          _refreshing.add(row['bookUrl']);
        } else {
          _items.remove(row['bookUrl']);
          stale.add(row);
        }
      }
    }
    _loading = true;
    _error = null;
    _done = 0;
    _total = origins.length;
    _last = '';
    _update();
    // A full search forgets the visible candidates even when the user stops it.
    // Refreshing details and re-searching a single edited source keep the cache.
    if (only == null && stale.isNotEmpty) {
      try {
        await db.clearCandidates(stale);
      } catch (error) {
        if (_active(id)) {
          for (final row in stale) {
            _items[row['bookUrl']] = row;
          }
          _error = '$error';
          _finish();
        }
        return;
      }
      if (!_active(id)) return;
    }
    var cursor = 0;
    Future<void> worker() async {
      while (_active(id) && cursor < origins.length) {
        final origin = origins[cursor++];
        final raw = _sources[origin];
        if (raw == null) continue;
        // A timed-out parser may finish after this worker moves to the next source.
        var searching = true;
        bool active() => searching && _active(id) && _sources.containsKey(origin);
        try {
          final started = DateTime.now().millisecondsSinceEpoch;
          final source = await db.runtimeSource(raw);
          if (!active()) continue;
          final rows = await _searchRequests.run(() async {
            final results = previous[origin] ?? await onlineResults(source, source['searchUrl'], key: _name);
            final matches = <Map>[];
            for (final row in results.where(_matches)) {
              if (!active()) break;
              final detail = refreshList || _words || _options['loadInfo'] == true || _options['loadToc'] == true;
              final data = detail ? await _enrich(active, source, row) : row;
              if (_matches(data)) matches.add(data);
            }
            return matches;
          }, timeout: const Duration(minutes: 1));
          if (!active()) continue;
          final saved = await db.updateCandidates(raw, _name, started, rows);
          if (!active()) continue;
          for (final row in saved) {
            _items[row['bookUrl']] = row;
          }
        } catch (error) {
          if (!active()) continue;
          _error = "${raw['bookSourceName']}  ${_reason(error)}";
        } finally {
          searching = false;
          if (_active(id)) {
            _refreshing.removeWhere((url) => _items[url] == null || _items[url]?['origin'] == origin);
            _last = raw['bookSourceName'];
            _done++;
            _update();
          }
        }
      }
    }
    try {
      await Future.wait(List.generate(db.sourceWorkers(origins.length), (_) => worker()));
    } catch (error) {
      if (_active(id)) _error = '$error';
    } finally {
      if (_active(id)) _finish();
    }
    if (!mounted || id != _generation || refreshList || _group.isEmpty || _query.isNotEmpty ||
        _rows.isNotEmpty || _choosing || _pick != null || only != null) {
      return;
    }
    final all = await showDialog<bool>(context: context, builder: (dialog) => readerAlert(
      widget.colors, '搜索结果为空', Text('$_group分组搜索结果为空,是否切换到全部分组'), [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_single ? context.label('no', '否') : context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_single ? context.label('yes', '是') : context.label('dialog_confirm', '确定'))),
      ],
    ));
    if (_active(id) && all == true && await _saveOption('group', '')) await _search();
  }

  void _stop() {
    _cancelSearch();
    _finish();
  }

  void _finish() {
    _loading = false;
    _refreshing.clear();
    _update();
  }

  Future<void> _option(String key, [String? group]) async {
    if (key == 'group' && group == _group) return;
    if (key == 'close') {
      Navigator.pop(context);
      return;
    }
    if (key == 'refreshList') return _search(refreshList: true);
    if (key == 'manage') {
      _stop();
      await widget.manage();
      if (mounted) await _load();
      return;
    }
    if (!await _saveOption(key, group ?? (_options[key] != true))) return;
    if (key == 'loadWords') {
      if (_words) await _search(refreshList: true, missingWords: true);
      return;
    }
    if (key == 'group' || key == 'checkAuthor') _showWords = _words;
    _update();
    if (key == 'group') {
      _stop();
      if (_rows.isEmpty) await _search();
    }
  }

  Future<void> _optionsMenu({bool groups = false}) async {
    final labels = {
      'manage': context.label('book_source_manage', '书源管理'),
      'refreshList': context.label('refresh_list', '刷新列表'),
      'checkAuthor': context.label('checkAuthor', '校验作者'),
      'loadWords': context.label('load_word_count', '加载字数'),
      'loadInfo': context.label('load_info', '加载详情页'),
      'loadToc': context.label('load_toc', '加载目录'),
      'group': context.label('group', '分组') + (_group.isEmpty || _single ? '' : '($_group)'),
      'close': context.label('close', '关闭'),
    };
    final box = context.findRenderObject() as RenderBox;
    PopupMenuItem<String> toggle(String key, String title, bool checked, {bool radio = false}) =>
        readerMenuOption(_text, key, title, checked: checked, radio: radio,
          checkColor: checked && !radio ? _accent : null);
    final choice = await readerToolbarMenu<String>(
      context: context,
      anchor: Offset(groups ? MediaQuery.sizeOf(context).width : box.localToGlobal(Offset(box.size.width, 0)).dx,
          box.localToGlobal(const Offset(0, kToolbarHeight / 2)).dy),
      items: groups ? [
        PopupMenuItem(enabled: false, child: Text(context.label('group', '分组'),
            style: TextStyle(fontSize: 14, color: bookSecondary(widget.colors)))),
        for (final name in ['', ..._groups])
          toggle(name, name.isEmpty ? context.label('all_source', '全部书源') : name, _group == name, radio: true),
      ] : [
        for (final entry in labels.entries)
          if (entry.key == 'group')
            PopupMenuItem(value: entry.key, child: Row(children: [
              Expanded(child: Text(entry.value, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Icon(Icons.arrow_right, color: _text.withValues(alpha: .65)),
            ]))
          else if (const {'checkAuthor', 'loadWords', 'loadInfo', 'loadToc'}.contains(entry.key))
            toggle(entry.key, entry.value, _options[entry.key] == true)
          else readerMenuOption(_text, entry.key, entry.value),
      ],
    );
    if (!mounted || choice == null) return;
    if (groups) {
      await _option('group', choice);
    } else if (choice == 'group') {
      await _optionsMenu(groups: true);
    } else {
      await _option(choice);
    }
  }

  Future<void> _menu(BuildContext tile, Map row) async {
    final raw = _sources[row['origin']]!;
    final box = tile.findRenderObject() as RenderBox;
    final action = await readerToolbarMenu<String>(
      context: tile,
      anchor: box.localToGlobal(Offset(0, box.size.height)),
      rowHeight: box.size.height,
      items: [
        for (final entry in {
          '置顶': context.label('to_top', '置顶'), '置底': context.label('to_bottom', '置底'),
          '编辑': context.label('edit_source', '编辑源'), '禁用': context.label('disable_source', '禁用源'),
          '删除': context.label('delete_source', '删除源'),
        }.entries) readerMenuOption(_text, entry.key, entry.value),
      ],
    );
    if (!mounted || action == null) return;
    try {
      final removedCurrent = action == '删除' && row['bookUrl'] == widget.book['bookUrl'];
      if (action == '删除') {
        final ok = await showDialog<bool>(context: context, barrierColor: const Color(0x99000000), builder: (dialog) => readerAlert(
          widget.colors, context.label('draw', '提醒'),
          Text("${context.label('sure_del', '是否确认删除？')}\n${row['originName']}"), [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
          ],
        ));
        if (!mounted || ok != true) return;
      }
      if (action == '置顶' || action == '置底') {
        await db.changeSources(false, [raw], action);
        final origin = row['origin'];
        final moved = await db.source(false, origin);
        if (!mounted || !identical(_sources[origin], raw)) return;
        _sources[origin] = {...raw, 'customOrder': moved['customOrder']};
        _update();
        return;
      }
      final String origin = row['origin'];
      if (action == '编辑') {
        final saved = await widget.edit(origin);
        if (!mounted) return;
        if (!_single && saved == null) {
          final edited = await db.findSource(false, origin);
          if (edited != null && edited['lastUpdateTime'] == raw['lastUpdateTime']) return;
        }
        if (mounted) await _load(refresh: saved ?? origin, searchIfEmpty: false);
        return;
      }
      await db.changeSources(false, [raw], action);
      if (!mounted) return;
      _sources.remove(origin);
      _items.removeWhere((_, book) => book['origin'] == origin);
      _directories.removeWhere((key, _) => key.$1 == origin);
      _cachedChapters = _directories.values.fold(0, (total, pick) => total + pick.chapters.length);
      _groups = orderedSourceGroups(_sources.values);
      _update();
      if (_group.isNotEmpty && !_groups.contains(_group)) {
        if (await _saveOption('group', '')) _update();
      }
      if (action == '删除' && mounted && _scores(origin).isNotEmpty) {
        final scores = {..._options['scores'] as Map}..remove(origin);
        await _saveOption('scores', scores);
      }
      if (removedCurrent && mounted && ModalRoute.isCurrentOf(context) == true) {
        await _select(null, deletedType: sourceBookType(raw));
      }
    } catch (error) {
      if (mounted) _message(error);
    }
  }

  String _reason(Object error) => switch (error) {
    HttpException() => '书源请求失败（${error.message}）',
    TimeoutException() => '书源请求超时',
    SocketException() => '无法连接书源，请检查网络',
    HandshakeException() => '无法建立安全连接',
    FormatException() => error.message,
    _ => '$error',
  };

  void _message(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_reason(error))));
  }

  Future<Map> _bookInfo(Map source, Map row) async {
    final book = _withVariable(row);
    if ((book['tocUrl'] ?? '').isNotEmpty && source['bookSourceType'] != 3) return book;
    return onlineDetails(source, book);
  }

  Future<SourcePick?> _directory(Map row, bool Function() active) async {
    final cached = _directories[(row['origin'], row['bookUrl'])];
    if (cached != null) return cached;
    final source = await db.runtimeSource(_sources[row['origin']]!);
    if (!active()) return null;
    final book = await _bookInfo(source, row);
    if (!active()) return null;
    if (!_matches(book)) throw const FormatException('书籍信息已变更，请刷新换源列表');
    final entries = source['bookSourceType'] == 3 ? <Map>[] : await onlineDirectory(source, book);
    return (source: source, book: book, chapters: entries, content: null);
  }

  Future<void> _select(Map? row, {int? deletedType}) async {
    if (_choosing) return;
    final id = ++_selection;
    bool active() => mounted && id == _selection && ModalRoute.isCurrentOf(context) == true;
    try {
      final int current = widget.book['type'] ?? deletedType ?? sourceBookType(_sources[widget.book['origin']] ?? const {});
      if (row != null && !_single && (current & 488) != sourceBookType(_sources[row['origin']]!)) {
        final change = await showDialog<bool>(
          context: context, barrierColor: const Color(0x99000000),
          builder: (dialog) => readerAlert(widget.colors, context.label('book_type_different', '书籍类型不一样'),
            Text(context.label('soure_change_source', '是否确认换源')), [
              TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
            ]),
        );
        if (!active() || change != true) return;
      }
      setState(() => _choosing = true);
      for (final candidate in row == null ? _rows : [row]) {
        if (row == null && ((current & 488) != sourceBookType(_sources[candidate['origin']]!) ||
            candidate['bookUrl'] == widget.book['bookUrl'])) {
          continue;
        }
        final SourcePick? selection;
        try {
          selection = await _selectionRequests.run(() => _directory(candidate, active));
        } on Exception {
          if (row != null) rethrow;
          if (!active()) return;
          continue;
        }
        if (!active() || selection == null) return;
        if (!_single || row == null) {
          if (!mounted) return;
          Navigator.pop(context, selection);
          return;
        }
        _remember(selection.source, selection.book, selection.chapters);
        final index = await _chapterIndex(selection.chapters);
        if (!active()) return;
        setState(() {
          _matched = index;
          _pick = selection;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (active() && _toc.hasClients) {
            _toc.jumpTo(((index - 5) * _chapterHeight).clamp(0.0, _toc.position.maxScrollExtent));
          }
        });
        return;
      }
      if (active()) _message('自动换源失败\n没有有效源');
    } catch (error) {
      if (active()) _message(error);
    } finally {
      if (mounted && id == _selection) setState(() => _choosing = false);
    }
  }

  void _cancelSelection() {
    ++_selection;
    _selectionRequests.cancel();
    setState(() {
      _choosing = false;
      _pick = null;
    });
  }

  Future<void> _readChapter(SourcePick choice, int index) async {
    if (_choosing) return;
    final id = ++_selection;
    setState(() => _choosing = true);
    try {
      final entries = choice.chapters;
      final String next = entries[(index + 1) % entries.length]['url'];
      final text = await _selectionRequests.run(
        () => onlineChapter(choice.source, entries[index], next, book: choice.book),
      );
      if (!mounted || id != _selection) return;
      if (text.trim().isEmpty) throw const FormatException('未找到正文');
      Navigator.pop<SourcePick>(context, (
        source: choice.source, book: choice.book, chapters: entries, content: text,
      ));
    } catch (error) {
      if (mounted && id == _selection) {
        _cancelSelection();
        _message(error);
      }
    }
  }

  double get _chapterHeight => 24 + math.max(24.0, MediaQuery.textScalerOf(context).scale(14) * 1.4);

  Widget _chapterList(SourcePick choice) => ListView.builder(
    padding: EdgeInsets.zero, controller: _toc, itemExtent: _chapterHeight, itemCount: choice.chapters.length,
    itemBuilder: (context, i) {
      final entry = choice.chapters[i];
      final current = i == _matched;
      return Material(
        color: entry['volume'] == true ? Theme.of(context).highlightColor : Colors.transparent,
        child: InkWell(onTap: () => _readChapter(choice, i), child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Expanded(child: Text(entry['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: current ? _accent : _text))),
            SizedBox.square(dimension: 24, child: current ? Icon(Icons.check, size: 16,
              color: Color(widget.colors['secondary'] ?? widget.colors['summary']),
              semanticLabel: context.label('success', '成功')) : null),
          ]),
        )),
      );
    },
  );

  double _height(Map row) {
    final lines = 2 + (_showWords && (row['respondTime'] ?? -1) >= 0 ? 1 : 0)
        + (_showWords && (row['chapterWordCountText'] ?? '').isNotEmpty ? 2 : 0);
    final line = (MediaQuery.textScalerOf(context).scale(14) * 20 / 14).roundToDouble();
    return (lines > 2 ? 26 : 20) + math.max(40.0, lines * line) + 1 / MediaQuery.devicePixelRatioOf(context);
  }

  void _scroll(String where) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final end = _controller.position.maxScrollExtent;
      double offset = where == 'bottom' ? end : 0;
      if (where == 'current') {
        final index = _rows.indexWhere((row) => row['bookUrl'] == widget.book['bookUrl']);
        if (index < 0) return;
        offset = -60;
        for (final row in _rows.take(index)) {
          offset += _height(row);
        }
      }
      _controller.jumpTo(offset.clamp(0.0, end));
    });
  }

  void _filter(String text) {
    _showWords = _words;
    _query = text.trim().toLowerCase();
    _update();
  }

  void _clearFilter() {
    if (_filterText.text.isEmpty) {
      setState(() => _filtering = false);
    } else {
      _filterText.clear();
      _filter('');
      _filterFocus.requestFocus();
    }
  }

  Widget _toolbar() {
    final primary = Color(widget.colors['primary']);
    final color = readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white;
    final secondary = color.withValues(alpha: .7);
    final search = context.label('search', '搜索');
    final subtitle = !_single && _author.isNotEmpty;
    Widget title(String text, double size) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: size == 20 ? color : secondary, fontSize: size, letterSpacing: 0,
        height: 1.5, fontWeight: size == 20 ? FontWeight.w500 : FontWeight.normal));
    return Material(color: primary, elevation: 5, shadowColor: Colors.black26,
      child: SizedBox(height: kToolbarHeight, child: Row(children: [
        if (_filtering) ...[
          const SizedBox(width: 24),
          Expanded(child: Container(height: 48,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: color.withValues(alpha: .12)))),
            child: Row(children: [
              const SizedBox(width: 8),
              Expanded(child: TextField(
                controller: _filterText, focusNode: _filterFocus, autofocus: true, textInputAction: TextInputAction.search,
                cursorColor: color, style: TextStyle(color: color, fontSize: 18, height: 1.5, letterSpacing: 0),
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none,
                  hint: Align(alignment: AlignmentDirectional.centerStart, heightFactor: 1,
                    child: Padding(padding: const EdgeInsetsDirectional.only(start: 4),
                      child: Icon(Icons.search, size: 22, color: color.withValues(alpha: .25))))),
                onChanged: _filter,
              )),
              SizedBox(width: 40, child: IconButton(tooltip: context.label('abc_searchview_description_clear', '清除查询'),
                icon: Icon(Icons.close, color: color.withValues(alpha: _filterText.text.isEmpty ? .25 : 1)),
                onPressed: _clearFilter)),
            ]))),
          const SizedBox(width: 8),
        ] else ...[
          if (!_single) ...[
            SizedBox(width: 56, child: BackButton(color: color, onPressed: () => Navigator.pop(context))),
            const SizedBox(width: 4),
          ] else const SizedBox(width: 16),
          Expanded(child: Transform.translate(
            // AppCompat's stacked title starts 4 dp below the toolbar's edge.
            offset: Offset(0, subtitle ? 3 : 0),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Flexible(flex: 5, child: title(widget.chapter?['title'] ?? _name, 20)),
              if (subtitle) Flexible(flex: 4, child: title(_author, 16)),
            ]))),
          IconButton(tooltip: search, icon: Icon(Icons.search, color: secondary),
              onPressed: () => setState(() => _filtering = true)),
          IconButton(tooltip: _loading ? context.label('stop', '停止') : context.label('refresh', '刷新'),
              icon: _loading ? Icon(Icons.stop, color: color)
                  : ImageIcon(const AssetImage('assets/navigation/refresh_black_24dp.png'), color: color),
              onPressed: _loading ? _stop : () => _search()),
          SizedBox(width: 40, child: Padding(padding: const EdgeInsets.only(right: 4),
            child: IconButton(tooltip: context.label('more_options', '更多'),
                icon: Icon(Icons.more_vert, color: secondary), onPressed: () => _optionsMenu()))),
        ],
      ])));
  }

  @override
  Widget build(BuildContext context) {
    final background = Color(widget.colors['background']);
    final String progress = _total == 0 || _single ? widget.book['originName'] ?? ''
        : context.label('change_source_progress', r'结果 %1$d, 当前进度 %2$d / %3$d: %4$s')
            .replaceFirst(r'%1$d', '${_rows.length}').replaceFirst(r'%2$d', '$_done')
            .replaceFirst(r'%3$d', '$_total').replaceFirst(r'%4$s', _last);
    final caption = TextStyle(color: _text, fontSize: 12, letterSpacing: 0);
    Widget arrow(String label, IconData icon, String target) => SizedBox.square(dimension: 36,
      child: IconButton(padding: EdgeInsets.zero, tooltip: label,
        icon: Icon(icon, color: _text, size: 36), onPressed: () => _scroll(target)));
    return PopScope<SourcePick>(
      canPop: !_choosing && _pick == null,
      onPopInvokedWithResult: (done, _) {
        if (!done) _cancelSelection();
      },
      child: Scaffold(
        backgroundColor: background,
        body: Stack(children: [
          Column(children: [
            _toolbar(),
            SizedBox(height: 2, child: _loading ? const LinearProgressIndicator() : null),
            Expanded(child: _rows.isEmpty && !_loading && _query.isEmpty
                ? Center(child: SingleChildScrollView(child: TextButton(
                    onPressed: () => _sources.isEmpty ? _option('manage') : _search(),
                    child: Text(_sources.isEmpty ? _error ?? '书源管理' : _error ?? '搜索结果为空'),
                  )))
                : Scrollbar(controller: _controller, interactive: true, child: ListView.builder(
                    padding: EdgeInsets.zero, controller: _controller, itemCount: _rows.length,
                    itemExtentBuilder: (i, _) => _height(_rows[i]),
                    itemBuilder: (_, i) => Builder(builder: (tile) => _item(tile, _rows[i])),
                  ))),
            SizedBox(height: 36, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                Expanded(child: InkWell(onTap: () => _scroll('current'), child: Container(
                  alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: _single ? middleEllipsis(progress, caption) :
                      Text(progress, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption)))),
                arrow(context.label('go_to_top', '滚动到顶部'), Icons.arrow_drop_up, 'top'),
                arrow(context.label('go_to_bottom', '滚动到底部'), Icons.arrow_drop_down, 'bottom'),
              ]))),
          ]),
          if (_single && (_pick != null || _choosing))
            Positioned.fill(top: kToolbarHeight, child: Material(color: background,
              child: Column(children: [
                Material(color: background, elevation: 4, shadowColor: Colors.black54, child: InkWell(
                  onTap: _cancelSelection,
                  child: SizedBox(height: 36, width: double.infinity,
                    child: ImageIcon(const AssetImage('assets/navigation/arrow_down.png'),
                      size: 36, color: _text, semanticLabel: '收起目录')))),
                Expanded(child: Stack(fit: StackFit.expand, children: [
                  if (_pick case final SourcePick choice) _chapterList(choice),
                  if (_choosing) Center(child: RotatingArcs(_accent)),
                ])),
              ]))),
          if (!_single && _choosing) Positioned.fill(child: AbsorbPointer(child: ColoredBox(
            color: const Color(0x99000000), child: Center(child: Material(color: background, elevation: 8,
              child: waitMessage(context, context.label('load_toc', '加载目录'), _text, _accent)))))),
        ]),
      ),
    );
  }

  Widget _item(BuildContext context, Map row) {
    final score = _score(row);
    final current = row['bookUrl'] == widget.book['bookUrl'];
    final secondary = bookSecondary(widget.colors);
    Widget line(String text, {bool primary = false, int lines = 1}) => Text(text,
      maxLines: lines, softWrap: false, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: primary ? _text : secondary, fontSize: 14, height: 20 / 14, letterSpacing: 0));
    Widget rate(int value, String label, int light, int active) => Expanded(child: Semantics(
      key: ValueKey((row['bookUrl'], value)), container: true, button: true, selected: score == value, label: label,
      child: InkWell(onTap: () => _vote(row, value),
        child: Padding(padding: const EdgeInsets.all(5), child: Center(
          child: Transform.flip(flipY: value < 0, child: Image.asset('assets/navigation/praise.png',
            color: Color(score == 0 ? light : active), width: 20, height: 20, fit: BoxFit.contain))))),
    ));
    final String latest = row['latestChapterTitle'] ?? '';
    return InkWell(
      onTap: current && !_single ? null : () => _select(row),
      onLongPress: () => _menu(context, row),
      child: Column(children: [
        Expanded(child: Row(children: [
          SizedBox(width: 30, child: Padding(padding: EdgeInsets.only(top: score >= 0 ? 5 : 0, bottom: score <= 0 ? 5 : 0),
            child: Column(children: [
              if (score >= 0) rate(1, context.label('like_source', '赞'), 0xffffcdd2, 0xffff5252),
              if (score <= 0) rate(-1, context.label('not_like_source', '踩'), 0xffbbdefb, 0xff448aff),
            ]))),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 11),
              Row(children: [
                Expanded(child: line(row['originName'], primary: true)),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: line(bookAuthor(row['author'] ?? ''))),
              ]),
              const SizedBox(height: 2),
              line(latest.isEmpty ? '无最新章节' : latest),
              if (_showWords) const SizedBox(height: 2),
              if (_showWords && (row['chapterWordCountText'] ?? '').isNotEmpty) line(row['chapterWordCountText'], lines: 2),
              if (_showWords && (row['respondTime'] ?? -1) >= 0) line("响应时间：${row['respondTime']} ms"),
            ])),
          SizedBox(width: 40, child: current ? Center(child: Icon(Icons.check, size: 24, color: _text)) : null),
        ])),
        ReaderDivider(color: widget.colors['divider'] == 0xffe3e3e3 ? const Color(0x8fe0e0e0) : null),
      ]),
    );
  }
}
