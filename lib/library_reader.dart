import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'source_reader.dart';

class LibraryReader extends StatefulWidget {
  const LibraryReader({
    super.key,
    required this.library,
    required this.url,
    this.chapter,
    this.position,
    required this.recordTime,
    required this.fontSize,
    required this.onFontSize,
  });

  final Library library;
  final String url;
  final int? chapter, position;
  final bool recordTime;
  final double fontSize;
  final ValueChanged<double> onFontSize;

  @override
  State<LibraryReader> createState() => _LibraryReaderState();
}

// Keep offsets in the original string. Trimming or normalizing CRLF changes bookmark positions.
List<int> pageOffsets(String text, Size size, TextStyle style, TextScaler scaler, TextDirection direction) {
  if (text.isEmpty || size.isEmpty) return [0];
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textScaler: scaler,
    textDirection: direction,
  )..layout(maxWidth: size.width);
  try {
    final lines = painter.computeLineMetrics();
    if (lines.isEmpty) return [0];
    final starts = measuredPages(size.height.floor().clamp(1, 0x7fffffff), [
      for (final line in lines) [line.baseline - line.ascent, line.baseline + line.descent],
    ]);
    final offsets = [0];
    for (final index in starts.skip(1)) {
      final line = lines[index];
      final point = Offset(line.left + line.width / 2, line.baseline - line.ascent / 2);
      final start = painter.getLineBoundary(painter.getPositionForOffset(point)).start;
      if (start > offsets.last && start < text.length) offsets.add(start);
    }
    return offsets;
  } finally {
    painter.dispose();
  }
}

class _LibraryReaderState extends State<LibraryReader> with WidgetsBindingObserver {
  late final Library db = widget.library;
  late double _font = widget.fontSize;
  late Map _book;
  Map? _source;
  List<Map> _chapters = [];
  int _index = 0, _position = 0, _request = 0;
  Map get _chapter => _chapters[_index];
  String? _text, _error;
  bool _loading = false, _menu = false, _lastPage = false;
  (Size, TextStyle, TextScaler, TextDirection)? _layout;
  List<int> _starts = [0];
  int _page = 0;
  int? _started;
  Future<void> _writes = Future.value();
  bool _active = true;
  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _request++;
    _stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      _start();
    } else {
      _stop();
    }
  }

  void _start() {
    if (widget.recordTime && _active && _text != null) _started ??= _now;
  }

  void _stop() {
    final start = _started;
    if (start == null) return;
    _started = null;
    final end = _now;
    _queue(() => db.elapsed(_book['name'], start, end));
  }

  void _queue(Future<void> Function() operation) {
    _writes = _writes.then((_) => operation()).catchError((Object error) {
      _message('保存失败  $error');
    });
  }

  void _save() {
    final time = _now;
    final chapter = _chapter;
    final offset = _position;
    _queue(() => db.progress(_book, chapter, offset, time));
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _open() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = await db.reader('text', widget.url);
      final entries = await db.directory(widget.url);
      if (!mounted || request != _request) return;
      _book = state['book'];
      _source = state['source'];
      _chapters = entries.take(state['visible']).toList();
      if (_chapters.isEmpty) throw const FormatException('没有可阅读的章节');
      final requested = widget.chapter ?? state['index'] as int;
      final index = _chapters.indexWhere((row) => row['index'] == requested);
      if (index < 0) throw const FormatException('章节已变更');
      final same = state['chapter']?['url'] == _chapters[index]['url'];
      await _load(index, position: widget.position ?? (same ? state['position'] : 0));
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _load(int index, {int position = 0, bool last = false}) async {
    if (index < 0 || index >= _chapters.length) {
      _message(index < 0 ? '已经是第一章' : '已经是最后一章');
      return;
    }
    _stop();
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _menu = false;
      _index = index;
      _position = position;
      _lastPage = last;
      _text = null;
    });
    try {
      final String body;
      if (_book['origin'] == 'loc_book') {
        body = await db.localChapter(_chapter);
      } else if (_chapter['isVolume'] == 1) {
        body = '';
      } else {
        if (_source == null) throw const FormatException('未找到当前书源');
        final String? next = index + 1 < _chapters.length ? _chapters[index + 1]['url'] : null;
        body = await onlineChapter(_source!, _chapter, next);
      }
      if (!mounted || request != _request) return;
      setState(() {
        _text = body.isEmpty ? _chapter['title'] : body;
        _layout = null;
        _loading = false;
      });
      _start();
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  void _turn(int delta) {
    if (_text == null || _layout == null) return;
    final next = _page + delta;
    if (next < 0 || next >= _starts.length) {
      _load(_index + delta, last: delta < 0);
    } else {
      setState(() {
        _page = next;
        _position = _starts[next];
        _menu = false;
      });
      _save();
    }
  }

  String get _pageText =>
      _text!.substring(_starts[_page], _page + 1 < _starts.length ? _starts[_page + 1] : _text!.length);

  Future<void> _mark() async {
    var note = '';
    final chapter = _chapter;
    final position = _starts[_page];
    final text = _pageText.trim();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加书签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
            TextField(
              decoration: const InputDecoration(labelText: '笔记'),
              onChanged: (s) => note = s,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('保存')),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await db.bookmark(chapter, position, text, note);
      _message('书签已保存');
    } catch (error) {
      _message('$error');
    }
  }

  Future<void> _contents() async {
    try {
      final marks = await db.marks(_book);
      if (!mounted) return;
      final jump = await showModalBottomSheet<(int, int)>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _Contents(entries: _chapters, marks: marks, index: _index),
      );
      if (mounted && jump != null) await _load(jump.$1, position: jump.$2);
    } catch (error) {
      _message('$error');
    }
  }

  void _resize(double delta) {
    setState(() => _font = (_font + delta).clamp(12, 48).toDouble());
    widget.onFontSize(_font);
  }

  Widget _pageView(BuildContext context, BoxConstraints constraints) {
    final style = DefaultTextStyle.of(context).style.copyWith(fontSize: _font, height: 1.6);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final layout = (constraints.biggest, style, scaler, direction);
    if (_layout != layout) {
      final initial = _layout == null;
      _starts = pageOffsets(_text!, constraints.biggest, style, scaler, direction);
      _page = _lastPage
          ? _starts.length - 1
          : _starts.lastIndexWhere((start) => start <= _position).clamp(0, _starts.length - 1);
      if (_lastPage || _position > _text!.length) _position = _starts[_page];
      _lastPage = false;
      _layout = layout;
      if (initial) {
        final request = _request;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && request == _request) _save();
        });
      }
    }
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (event) {
            final x = event.localPosition.dx / constraints.maxWidth;
            if (_menu || (x >= .3 && x <= .7)) {
              setState(() => _menu = !_menu);
            } else {
              _turn(x < .3 ? -1 : 1);
            }
          },
          onHorizontalDragEnd: (event) {
            final speed = event.primaryVelocity ?? 0;
            if (speed.abs() > 50) _turn(speed < 0 ? 1 : -1);
          },
          onLongPress: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(_pageText, style: style),
              ),
            ),
          ),
          child: Semantics(
            onIncrease: () => _turn(1),
            onDecrease: () => _turn(-1),
            child: Text(_pageText, style: style, overflow: TextOverflow.clip),
          ),
        ),
        Positioned(bottom: -24, right: 0, child: Text('${_page + 1} / ${_starts.length}')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _error != null || _text == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('阅读')),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    TextButton(
                      onPressed: _chapters.isEmpty
                          ? _open
                          : () => _load(_index, position: _position, last: _lastPage),
                      child: const Text('重试'),
                    ),
                    if (_chapters.isNotEmpty) TextButton(onPressed: _contents, child: const Text('目录')),
                  ],
                ),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _turn(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _turn(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _turn(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _turn(1),
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: !_menu,
          onPopInvokedWithResult: (done, _) {
            if (!done) setState(() => _menu = false);
          },
          child: Scaffold(
            body: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 38, 20, 36),
                      child: LayoutBuilder(builder: _pageView),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 8,
                    child: Text(
                      _chapter['title'],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (_menu) ...[
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AppBar(
                        title: Text(_book['name']),
                        leading: BackButton(onPressed: () => Navigator.pop(context)),
                        actions: [
                          IconButton(
                            tooltip: '添加书签',
                            icon: const Icon(Icons.bookmark_add_outlined),
                            onPressed: _mark,
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Material(
                        elevation: 8,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(tooltip: '目录', onPressed: _contents, icon: const Icon(Icons.list)),
                            IconButton(
                              tooltip: '上一章',
                              onPressed: () => _load(_index - 1),
                              icon: const Icon(Icons.skip_previous),
                            ),
                            IconButton(
                              tooltip: '缩小',
                              onPressed: () => _resize(-1),
                              icon: const Icon(Icons.text_decrease),
                            ),
                            Text('${_font.toInt()}'),
                            IconButton(
                              tooltip: '放大',
                              onPressed: () => _resize(1),
                              icon: const Icon(Icons.text_increase),
                            ),
                            IconButton(
                              tooltip: '下一章',
                              onPressed: () => _load(_index + 1),
                              icon: const Icon(Icons.skip_next),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Contents extends StatefulWidget {
  const _Contents({required this.entries, required this.marks, required this.index});
  final List<Map> entries, marks;
  final int index;

  @override
  State<_Contents> createState() => _ContentsState();
}

class _ContentsState extends State<_Contents> {
  late final _scroll = ScrollController(initialScrollOffset: widget.index * 56.0);
  String _query = '';

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.entries.indexed.where((e) => e.$2['title'].toString().contains(_query)).toList();
    return FractionallySizedBox(
      heightFactor: .85,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const TabBar(
              tabs: [
                Tab(text: '目录'),
                Tab(text: '书签'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: const InputDecoration(hintText: '搜索章节'),
                      onChanged: (value) {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        setState(() => _query = value);
                      },
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: _scroll,
                      itemExtent: 56,
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final (index, row) = rows[i];
                        return ListTile(
                          title: Text(row['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                          selected: index == widget.index,
                          onTap: () => Navigator.pop(context, (index, 0)),
                        );
                      },
                    ),
                  ),
                ],
              ),
              if (widget.marks.isEmpty)
                const Center(child: Text('暂无书签'))
              else
                ListView.builder(
                  itemCount: widget.marks.length,
                  itemBuilder: (context, i) {
                    final mark = widget.marks[i];
                    final index = widget.entries.indexWhere((row) => row['index'] == mark['chapterIndex']);
                    return ListTile(
                      title: Text(mark['chapterName']),
                      enabled: index >= 0,
                      subtitle: Text([mark['bookText'], mark['content']].join('\n').trim(), maxLines: 4),
                      onTap: () => Navigator.pop(context, (index, mark['chapterPos'] as int)),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
