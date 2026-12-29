import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'app_labels.dart';
import 'chapter_bar.dart';
import 'library_contents.dart';
import 'library_offline.dart';
import 'manga_footer.dart';
import 'manga_settings.dart';
import 'manga_pages.dart';
import 'photo.dart';
import 'source_reader.dart';

class LibraryManga extends StatefulWidget {
  const LibraryManga({
    super.key,
    required this.library,
    required this.url,
    required this.flags,
    required this.settings,
    required this.save,
    required this.onFlags,
    this.onInfo,
    this.onBookSource,
    this.onMissingSource,
    this.chapter,
    this.position,
  });
  final Library library;
  final String url;
  final int flags;
  final Map settings;
  final void Function(String, Object) save;
  final ValueChanged<int> onFlags;
  final ReaderDetails? onInfo;
  final Future<String?> Function(Map)? onBookSource;
  final Future<String?> Function(Map)? onMissingSource;
  final int? chapter, position;
  @override
  State<LibraryManga> createState() => _LibraryMangaState();
}

class _LibraryMangaState extends State<LibraryManga> with WidgetsBindingObserver {
  late final db = widget.library;
  late String _url = widget.url;
  final _pages = GlobalKey<MangaPagesState>();
  final _downloads = <int, VoidCallback>{};
  final _sections = <int, Map>{};
  final _pending = <int>{};
  final _failed = <int>{};
  Map<int, MediaFiles> _cache = {};
  Map _source = const {}, _book = const {};
  bool _switching = false;
  late bool _external = widget.settings['readingStyle']?['readUrlInBrowser'] == true;
  List<Map> _chapters = [];
  int _index = 0, _page = 0, _current = 0, _jump = 0, _nextId = 1;
  int _generation = 0;
  late String _footer = widget.settings['mangaFooter'] ?? '';
  late String _color = widget.settings['mangaColor'] ?? '';
  late int _speed = widget.settings['mangaSpeed'] ?? 10;
  late int _threshold = widget.settings['mangaThreshold'] ?? 128;

  void _adjust() {
    final colors = mangaColors(_color);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          Widget slider(String name, int current, int min, int max, ValueChanged<int> change, VoidCallback save) =>
              Row(
                children: [
                  Text(name),
                  Expanded(
                    child: Slider(
                      min: min.toDouble(),
                      max: max.toDouble(),
                      value: current.toDouble(),
                      divisions: max - min,
                      onChanged: (value) {
                        setState(() => change(value.round()));
                        update(() {});
                      },
                      onChangeEnd: (_) => save(),
                    ),
                  ),
                  Text('$current'),
                ],
              );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  slider('自动翻页间隔', _speed, 1, 120, (v) => _speed = v, () => widget.save('mangaSpeed', _speed)),
                  slider(
                    '墨水屏阈值',
                    _threshold,
                    0,
                    255,
                    (v) => _threshold = v,
                    () => widget.save('mangaThreshold', _threshold),
                  ),
                  for (final (i, name) in ['红', '绿', '蓝', '透明度'].indexed)
                    slider(name, colors[i + 1], 0, 255, (v) {
                      colors[i + 1] = v;
                      _color = mangaColorJson(colors);
                    }, () => widget.save('mangaColor', _color)),
                  TextButton(
                    onPressed: () {
                      colors.fillRange(0, colors.length, 0);
                      setState(() => _color = '');
                      update(() {});
                      widget.save('mangaColor', _color);
                    },
                    child: const Text('重置滤镜'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  late int _flags = widget.flags;
  bool _menu = false, _visible = true;
  String? _error;
  Future<void> _writes = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _cancelDownloads();
    super.dispose();
  }

  void _cancelDownloads() {
    for (final cancel in _downloads.values) {
      cancel();
    }
    _downloads.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _visible = state == AppLifecycleState.resumed);

  Future<void> _open({bool resume = false, (int, int)? jump}) async {
    try {
      final state = await openReader(db, 'manga', _url, recover: widget.onMissingSource);
      _url = state['book']['bookUrl'];
      _cache = await savedMedia(db, _url);
      final chapters = await db.directory(_url);
      if (!mounted) return;
      if (chapters.isEmpty) throw const FormatException('漫画目录为空');
      _book = state['book'];
      _source = state['source'] ?? const {};
      _chapters = chapters;
      final int requested = jump?.$1 ?? (resume ? null : widget.chapter) ?? state['index'];
      final at = _chapters.indexWhere((entry) => entry['index'] == requested);
      if (at < 0) throw const FormatException('章节已变更');
      _go(at, jump?.$2 ?? (resume ? null : widget.position) ?? (requested == _book['durChapterIndex'] ? state['position'] : 0));
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  void _go(int index, int position) {
    _generation++;
    _cancelDownloads();
    _pending.clear();
    _failed.clear();
    _sections.clear();
    setState(() {
      _menu = false;
      _error = null;
      _index = index.clamp(0, _chapters.length - 1);
      _page = position;
    });
    _fetch(_index, initial: true);
  }

  Future<void> _fetch(int index, {bool initial = false}) async {
    if (index < 0 || index >= _chapters.length || _sections.containsKey(index) || !_pending.add(index)) return;
    final generation = _generation;
    final chapter = _chapters[index];
    _failed.remove(index);
    try {
      final cached = _cache[chapter['index']];
      final offline = cached != null && !cached.audio && cached.chapter == chapter['url'];
      final volume = chapter['isVolume'] == 1;
      if (!volume && !offline && _source.isEmpty) throw const FormatException('本章未离线，漫画来源已删除');
      final links = volume
          ? <String>[]
          : offline
          ? [for (int i = 0; i < cached.count; i++) cached.file(i).path]
          : await onlineMedia(
              _source,
              chapter,
              audio: false, book: _book,
              nextChapter: index + 1 < _chapters.length ? _chapters[index + 1]['url'] : null,
            );
      if (!mounted || generation != _generation || (index - _index).abs() > 1) return;
      final result = mangaChapter(links, volume, false, initial ? _page : 0);
      final images = [for (final int i in result[3]) links[i]];
      final first = _nextId;
      final size = images.isEmpty ? 1 : images.length + 2;
      _nextId += size;
      setState(() {
        _sections[index] = {
          'kind': result[0],
          'first': first,
          'title': chapter['title'],
          'count': images.length,
          'offline': offline,
          'images': images,
          'end': first + size,
        };
        if (initial) {
          _page = result[1];
          _current = first + (result[2] as int);
          _jump++;
        }
      });
      if (initial) {
        _save();
        _nearby();
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed.add(index);
        if (initial) _error = '$error';
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _pending.remove(index));
    }
  }

  void _nearby() {
    _sections.removeWhere((key, _) => (key - _index).abs() > 1);
    _fetch(_index - 1);
    _fetch(_index + 1);
  }

  MapEntry<int, Map>? _section(int id) =>
      _sections.entries.where((entry) => entry.value['first'] <= id && id < entry.value['end']).firstOrNull;

  Future<Uint8List?> _image(int id, int token) async {
    final item = _section(id)?.value;
    if (item == null) return null;
    final String link = item['images'][id - (item['first'] as int) - 1];
    final generation = _generation;
    try {
      if (item['offline'] == true) return await File(link).readAsBytes();
      return await sourceImage(
        link,
        _source,
        progress: (value) {
          if (generation == _generation) _pages.currentState?.progress(token, value);
        },
        cancel: (callback) => _downloads[token] = callback,
      );
    } finally {
      if (generation == _generation) _downloads.remove(token);
    }
  }

  void _center(int id, int jump) {
    if (jump != _jump || id == _current) return;
    final entry = _section(id);
    if (entry == null) return;
    final section = entry.value;
    final int count = section['count'];
    final changed = _index != entry.key;
    setState(() {
      _index = entry.key;
      _current = id;
      _page = count == 0 ? 0 : (id - (section['first'] as int) - 1).clamp(0, count - 1);
    });
    _save();
    if (changed) _nearby();
  }

  void _save() {
    final chapter = _chapters[_index], position = _page;
    final time = DateTime.now().millisecondsSinceEpoch;
    _writes = _writes.then((_) => db.progress(_book, chapter, position, time)).catchError((Object error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败  $error')));
    });
  }

  Future<void> _contents() async {
    await _writes;
    if (!mounted) return;
    final choice = await chooseChapter(context, db, _book, _chapters, _index,
        onReordered: (jump) => _open(resume: true, jump: jump));
    if (mounted && choice != null) _go(choice.$1, choice.$2);
  }

  Future<void> _switchBook() async {
    if (_switching) return;
    _switching = true;
    try {
      await _writes;
      if (!mounted) return;
      final next = await widget.onBookSource!(_book);
      if (!mounted || next == null) return;
      _url = next;
      await _open(resume: true);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      _switching = false;
    }
  }

  Future<void> _bookInfo() async {
    if (!_menu) return;
    final generation = _generation;
    try {
      await _writes;
      if (!mounted || generation != _generation || !_menu) return;
      final next = await widget.onInfo!();
      if (!mounted || generation != _generation) return;
      if (next == null) {
        Navigator.pop(context);
        return;
      }
      _url = next.url;
      await _open(resume: true, jump: next.jump);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _bookmark() async {
    final chapter = _chapters[_index];
    final page = _page;
    try {
      await db.bookmark(chapter, page, '第 ${page + 1} 页', '');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('书签已保存')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  void _option(int option) {
    setState(() {
      if (option < 3) {
        _flags = (_flags & ~3) | option;
      } else if (option == 4 || option == 8) {
        _flags = (_flags & ~12) | (_flags & option == 0 ? option : 0);
      } else {
        _flags ^= option;
      }
    });
    widget.onFlags(_flags);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null || _sections.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('漫画')),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    TextButton(
                      onPressed: _chapters.isEmpty ? _open : () => _go(_index, _page),
                      child: const Text('重试'),
                    ),
                    if (widget.onBookSource != null)
                      TextButton(onPressed: _switchBook, child: Text(context.label('change_origin', '换源'))),
                    if (_chapters.isNotEmpty) TextButton(onPressed: _contents, child: const Text('目录')),
                  ],
                ),
        ),
      );
    }
    final keys = _sections.keys.toList()..sort();
    final rows = MangaRows([for (final index in keys) _sections[index]!]);
    final int count = _sections[_index]!['count'];
    final footer = mangaFlags(_footer);
    final addition = !_menu || widget.settings['readingStyle']?['showReadTitleAddition'] == false
        ? null : chapterBar(context, db, _book, _chapters[_index], _source,
      external: _external,
      onBrowser: (value) {
        setState(() => _external = value);
        widget.save('readingStyle', {...?widget.settings['readingStyle'] as Map?, 'readUrlInBrowser': value});
      },
    );
    if (count == 0) footer['page'] = true;
    final ratio = ((_index + (count == 0 ? 0 : (_page + 1) / count)) * 100 / _chapters.length).clamp(0, 100);
    final state = {
      'flags': _flags,
      'visible': _visible,
      'menu': _menu,
      'loading': false,
      'speed': _speed,
      'threshold': _threshold,
      'color': _color,
      'jump': _jump,
      'current': _current,
      'tail': keys.last == _chapters.length - 1
          ? 'end'
          : _failed.contains(keys.last + 1)
          ? 'retry'
          : _pending.contains(keys.last + 1)
          ? 'loading'
          : '',
    };
    return PopScope(
      canPop: !_menu,
      onPopInvokedWithResult: (done, _) {
        if (!done) setState(() => _menu = false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Focus(
                autofocus: true,
                onKeyEvent: (_, event) {
                  if (_menu) return KeyEventResult.ignored;
                  final step = switch (event.logicalKey) {
                    LogicalKeyboardKey.audioVolumeUp => -1,
                    LogicalKeyboardKey.audioVolumeDown => 1,
                    _ => 0,
                  };
                  if (step == 0) return KeyEventResult.ignored;
                  if (event is! KeyUpEvent) _pages.currentState?.scroll(step);
                  return KeyEventResult.handled;
                },
                child: MangaPages(
                  key: _pages,
                  rows: rows,
                  state: {...state, ...mangaPresentation(state)},
                  load: _image,
                  cancel: (token) => _downloads.remove(token)?.call(),
                  onCenter: _center,
                  onMenu: () => setState(() => _menu = true),
                  onMore: () => _fetch(keys.last + 1),
                ),
              ),
              if (!_menu && !footer['hidden']!)
                Positioned(
                  left: 12,
                  bottom: 4,
                  right: 12,
                  child: IgnorePointer(
                    child: Text(
                      mangaLabel(
                        footer,
                        const {'page': '页', 'chapter': '章', 'progress': '进度'},
                        {
                          'name': _chapters[_index]['title'],
                          'numbers': [_page, count, _index, _chapters.length],
                          'ratio': '${ratio.toStringAsFixed(1)}%',
                        },
                      ),
                      textAlign: footer['center']! ? TextAlign.center : TextAlign.start,
                      maxLines: 1,
                      style: const TextStyle(color: Colors.white, backgroundColor: Colors.black54),
                    ),
                  ),
                ),
              if (_menu) ...[
                GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _menu = false)),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: kToolbarHeight + (addition?.preferredSize.height ?? 0),
                  child: AppBar(
                    primary: false,
                    title: InkWell(onTap: widget.onInfo == null ? null : _bookInfo,
                      child: Text(_book['name'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                    bottom: addition,
                    actions: [
                      if (widget.onBookSource != null)
                        IconButton(tooltip: context.label('change_origin', '换源'),
                          icon: const ImageIcon(AssetImage('assets/navigation/exchange.png')), onPressed: _switchBook),
                      if (count > 0)
                        IconButton(
                          tooltip: '查看原图',
                          icon: const Icon(Icons.fullscreen),
                          onPressed: () {
                            final section = _sections[_index]!;
                            showPhotos(
                              context,
                              count: count,
                              initial: _page,
                              load: (i) {
                                final String link = section['images'][i];
                                return section['offline'] == true
                                    ? File(link).readAsBytes()
                                    : sourceImage(link, _source);
                              },
                            );
                          },
                        ),
                      IconButton(tooltip: '速度与滤镜', onPressed: _adjust, icon: const Icon(Icons.tune)),
                      IconButton(
                        tooltip: '漫画页脚',
                        icon: const Icon(Icons.subtitles_outlined),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          useSafeArea: true,
                          builder: (_) => MangaFooterPanel(
                            saved: _footer,
                            changed: (value) {
                              setState(() => _footer = value);
                              widget.save('mangaFooter', value);
                            },
                          ),
                        ),
                      ),
                      PopupMenuButton<int>(
                        onSelected: _option,
                        itemBuilder: (_) => [
                          for (final entry in const {
                            0: '手动翻页',
                            1: '定时翻页',
                            2: '自动滚动',
                            4: '墨水屏',
                            8: '灰度',
                            16: '横向翻页',
                            32: '关闭动画',
                            64: '取消吸附',
                            128: '禁用缩放',
                            256: '禁用点击翻页',
                          }.entries)
                            CheckedPopupMenuItem(
                              value: entry.key,
                              checked: entry.key < 3 ? _flags & 3 == entry.key : _flags & entry.key != 0,
                              child: Text(entry.value),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Material(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (count > 1)
                          Slider(
                            value: _page.toDouble(),
                            max: (count - 1).toDouble(),
                            divisions: count - 1,
                            label: '${_page + 1}/$count',
                            onChanged: (value) {
                              setState(() {
                                _page = value.round();
                                _current = (_sections[_index]!['first'] as int) + 1 + _page;
                                _jump++;
                              });
                            },
                            onChangeEnd: (_) => _save(),
                          ),
                        Row(
                          children: [
                            IconButton(tooltip: '目录', onPressed: _contents, icon: const Icon(Icons.list)),
                            if (count > 0)
                              IconButton(
                                tooltip: '添加书签',
                                onPressed: _bookmark,
                                icon: const Icon(Icons.bookmark_add_outlined),
                              ),
                            IconButton(
                              tooltip: '上一章',
                              onPressed: _index > 0 ? () => _go(_index - 1, 0) : null,
                              icon: const Icon(Icons.skip_previous),
                            ),
                            Expanded(
                              child: Text(
                                _chapters[_index]['title'],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              tooltip: '下一章',
                              onPressed: _index + 1 < _chapters.length ? () => _go(_index + 1, 0) : null,
                              icon: const Icon(Icons.skip_next),
                            ),
                          ],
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
    );
  }
}
