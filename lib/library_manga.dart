import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';

import 'android_components.dart' show focusReaderWindow;
import 'api.dart';
import 'app_labels.dart';
import 'chapter_bar.dart';
import 'library_backup.dart' show onReaderReconnect, pauseReadingProgress, resumeReadingProgress;
import 'library_contents.dart';
import 'library_offline.dart';
import 'manga_cache.dart';
import 'manga_footer.dart';
import 'manga_settings.dart';
import 'manga_pages.dart';
import 'number_picker.dart';
import 'photo.dart';
import 'read_style.dart' show readingSlider;
import 'reader_menu_overlay.dart' show readerMenuTransition;
import 'reader_theme.dart';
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
    this.inBookshelf = true,
    this.colors,
    this.onInfo,
    this.onBookSource,
    this.onMissingSource,
    this.chapter,
    this.position,
  });
  final Library library;
  final String url;
  final int flags;
  final bool inBookshelf;
  final Map settings;
  final Map? colors;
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
  late final _prefetch = MangaPreloader(_image, (token) => _downloads.remove(token)?.call(),
      PaintingBinding.instance.imageCache.maximumSizeBytes);
  int _previous = -1;
  final _sections = <int, Map>{};
  final _pending = <int>{};
  final _failed = <int>{};
  var _resolvedMedia = <String>{};
  Map<int, MediaFiles> _cache = {};
  Map _source = const {}, _book = const {};
  bool _switching = false;
  late bool _external = widget.settings['readingStyle']?['readUrlInBrowser'] == true;
  List<Map> _chapters = [];
  int _index = 0, _page = 0, _current = 0, _jump = 0, _nextId = 1;
  int _generation = 0;
  late String _footer = widget.settings['mangaFooter'] ?? '';
  late String _color = widget.settings['mangaColor'] ?? '';
  late int _speed = widget.settings['mangaSpeed'] ?? 3;
  late int _preload = widget.settings['mangaPreDownloadNum'] ?? 10;
  late int _threshold = widget.settings['mangaThreshold'] ?? 150;
  late int _flags = widget.flags & savedMangaFlags;
  bool get _hideTitle => _flags & (1 << 9) != 0;
  int? _sessionBrightness;
  Timer? _clock;
  StreamSubscription<bool>? _connection;
  bool _checkingProgress = false;

  void _brightness(int? value) {
    if (!Platform.isAndroid) return;
    final screen = ScreenBrightness.instance;
    unawaited((value == null
        ? screen.resetApplicationScreenBrightness()
        : screen.setApplicationScreenBrightness(value / 255)).catchError((Object error) {
      _message('$error');
    }));
  }

  Future<void> _number(bool speed) async {
    final palette = Theme.of(context).colorScheme;
    final result = await showNumberPicker(context, widget.colors ?? {
      'primary': palette.primary.toARGB32(),
      'accent': palette.primary.toARGB32(),
      'background': palette.surface.toARGB32(),
      'text': palette.onSurface.toARGB32(),
      'secondary': palette.onSurfaceVariant.toARGB32(),
    }, {
      'title': speed ? context.label('setting_manga_auto_page_speed', '设置自动翻页速度') : context.label('pre_download', '预下载'),
      'min': speed ? 1 : 0, 'max': 9999, 'value': speed ? _speed : _preload,
      'ink': widget.settings['themeMode'] == '3',
      'labels': {'ok': context.label('ok', '确认'), 'cancel': context.label('cancel', '取消')},
    });
    if (!mounted || result is! int) return;
    setState(() {
      if (speed) {
        _speed = result;
      } else {
        _preload = result;
      }
    });
    widget.save(speed ? 'mangaSpeed' : 'mangaPreDownloadNum', result);
    if (!speed) _warmImages();
  }

  Future<void> _panel(Widget child, {bool dim = false}) => readerDialog<void>(
    context: context,
    barrierColor: dim ? const Color(0x99000000) : Colors.transparent,
    builder: (_) => Dialog(
      backgroundColor: widget.colors == null ? null : Color(widget.colors!['background']),
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
      clipBehavior: Clip.antiAlias,
      elevation: 20,
      child: child,
    ),
  );

  Future<void> _adjust(bool ink) async {
    final scheme = Theme.of(context).colorScheme;
    final controls = {
      'accent': widget.colors?['accent'] ?? scheme.primary.toARGB32(),
      'text': widget.colors?['text'] ?? scheme.onSurface.toARGB32(),
      'labels': {'minus': context.label('reduce', '减'), 'plus': context.label('plus', '加')},
    };
    final names = ink ? [context.label('manga_epaper_value', '阈值')] : [context.label('brightness', '亮度'), 'R', 'G', 'B', 'A'];
    final values = ink ? [_threshold] : mangaColors(_color);
    final title = ink ? context.label('manga_epaper_stting', '墨水屏设置') : context.label('manga_color_filter', '滤镜');
    await _panel(StatefulBuilder(builder: (dialog, update) {
      void commit(int index, int value) {
        if (!mounted) return;
        values[index] = value;
        setState(() {
          if (ink) {
            _threshold = value;
          } else {
            _color = mangaColorJson(values);
            if (index == 0) {
              _sessionBrightness = value;
              if (_visible) _brightness(value);
            }
          }
        });
        update(() {});
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
            Expanded(child: Text(title, style: TextStyle(
              color: Color(controls['accent'] as int), fontSize: 18, height: 1.5, letterSpacing: 0,
            ))),
            if (!ink && (_color.isNotEmpty || _sessionBrightness != null))
              TextButton(
                style: TextButton.styleFrom(minimumSize: Size.zero, padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () {
                  values.fillRange(0, values.length, 0);
                  setState(() => _color = '');
                  if (_sessionBrightness != null) _brightness(null);
                  _sessionBrightness = null;
                  update(() {});
                },
                child: Text(dialog.label('reset', '重置')),
              ),
          ])),
          for (final (i, name) in names.indexed)
            readingSlider(controls, name, values[i], 255, (value) => commit(i, value),
              drag: (value) => update(() => values[i] = value)),
        ]),
      );
    }));
    if (mounted) widget.save(ink ? 'mangaThreshold' : 'mangaColor', ink ? _threshold : _color);
  }

  bool _menu = false, _closing = false, _visible = true;
  bool get _animateMenu => widget.settings['themeMode'] != '3' && !MediaQuery.disableAnimationsOf(context);

  void _closeMenu() {
    if (!_menu || _closing) return;
    setState(() {
      if (_animateMenu) {
        _closing = true;
      } else {
        _menu = false;
      }
    });
  }

  bool _immersive = false;
  String? _error;
  Future<void> _writes = Future.value();
  int? _started;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.inBookshelf) _connection = onReaderReconnect(_checkProgressOnResume, _message);
    _tick();
    _open();
  }

  void _tick() {
    final now = DateTime.now();
    _clock = Timer(Duration(seconds: 60 - now.second, milliseconds: -now.millisecond), () {
      if (_visible && !_menu) setState(() {});
      _tick();
    });
  }

  @override
  void dispose() {
    _systemBars(false);
    _recordTime(reading: false);
    _generation++;
    _connection?.cancel();
    _clock?.cancel();
    if (_sessionBrightness != null && _visible) _brightness(null);
    WidgetsBinding.instance.removeObserver(this);
    _cancelDownloads();
    super.dispose();
  }

  void _systemBars(bool immersive) {
    if (defaultTargetPlatform != TargetPlatform.android || _immersive == immersive) return;
    _immersive = immersive;
    unawaited(SystemChrome.setEnabledSystemUIMode(immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge)
        .catchError((Object error) => _message('$error')));
  }

  void _cancelDownloads() {
    _prefetch.plan(const []);
    _previous = -1;
    for (final cancel in _downloads.values) {
      cancel();
    }
    _downloads.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!kDebugMode && state == AppLifecycleState.paused && widget.inBookshelf &&
        !_checkingProgress && !_switching && _sections.containsKey(_index)) {
      final generation = _generation;
      unawaited(pauseReadingProgress(db, _url, _writes, () => mounted && !_visible && generation == _generation));
    }
    final visible = state == AppLifecycleState.resumed;
    if (_visible == visible) return;
    setState(() => _visible = visible);
    _recordTime(reading: visible);
    if (_sessionBrightness != null) _brightness(visible ? _sessionBrightness : null);
    _warmImages();
    if (_visible) _checkProgressOnResume();
  }

  void _message(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkProgressOnResume() async {
    final generation = _generation, image = _current;
    bool current() => mounted && _visible && !_switching && !_menu && _flags & 3 == 0 &&
        _sections.containsKey(_index) && generation == _generation && image == _current &&
        ModalRoute.isCurrentOf(context) == true;
    if (!widget.inBookshelf || _checkingProgress || !current()) return;
    _checkingProgress = true;
    try {
      await _writes;
      if (!mounted || !current()) return;
      if (await resumeReadingProgress(context, db, _url, current)) await _open(resume: true);
    } catch (error) {
      if (current()) _message('同步失败，继续使用本地进度  $error');
    } finally {
      _checkingProgress = false;
    }
  }

  Future<void> _open({bool resume = false, (int, int)? jump}) async {
    _resetPages();
    final generation = _generation;
    setState(() {
      _error = null;
      _chapters = [];
    });
    try {
      final state = await openReader(db, 'manga', _url, recover: widget.onMissingSource);
      if (!mounted || generation != _generation) return;
      _url = state['book']['bookUrl'];
      final cache = await savedMedia(db, _url);
      if (!mounted || generation != _generation) return;
      final chapters = await db.directory(_url);
      if (!mounted || generation != _generation) return;
      if (chapters.isEmpty) throw const FormatException('漫画目录为空');
      _cache = cache;
      if (_book['bookUrl'] != _url || _source['bookSourceUrl'] != state['source']?['bookSourceUrl'] ||
          _source['lastUpdateTime'] != state['source']?['lastUpdateTime']) {
        _resolvedMedia = {};
      }
      _book = state['book'];
      _source = state['source'] ?? const {};
      _chapters = chapters.take(state['visible']).toList();
      if (_chapters.isEmpty) throw const FormatException('模拟追读暂未解锁章节');
      final int requested = jump?.$1 ?? (resume ? null : widget.chapter) ?? state['index'];
      final at = _chapters.indexWhere((entry) => entry['index'] == requested);
      if (at < 0) throw const FormatException('章节已变更');
      _go(at, jump?.$2 ?? (resume ? null : widget.position) ?? (requested == _book['durChapterIndex'] ? state['position'] : 0));
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = '$error');
    }
  }

  void _resetPages() {
    _recordTime(reading: false);
    _generation++;
    _cancelDownloads();
    _pending.clear();
    _failed.clear();
    _sections.clear();
  }

  void _go(int index, int position, {bool refresh = false}) {
    final section = _sections[index];
    if (!refresh && section != null) {
      final int count = section['count'];
      final page = count == 0 ? 0 : position.clamp(0, count - 1);
      _center(_firstImage(section) + page, _jump, seek: true);
      return;
    }
    _resetPages();
    setState(() {
      _error = null;
      _index = index.clamp(0, _chapters.length - 1);
      _page = position;
    });
    _fetch(_index, initial: true, refresh: refresh);
  }

  Future<void> _fetch(int index, {bool initial = false, bool refresh = false}) async {
    if (index < 0 || index >= _chapters.length || _sections.containsKey(index) || !_pending.add(index)) return;
    final generation = _generation;
    final chapter = _chapters[index];
    _failed.remove(index);
    try {
      if (refresh) _resolvedMedia.remove(chapter['url']);
      final cached = refresh ? null : _cache[chapter['index']];
      final offline = cached != null && !cached.audio && cached.chapter == chapter['url'];
      final heading = chapter['isVolume'] == 1;
      final volume = heading && (virtualVolume(chapter) || _source.isEmpty && !offline);
      if (!volume && !offline && _source.isEmpty) throw const FormatException('本章未离线，漫画来源已删除');
      final links = volume
          ? <String>[]
          : offline
          ? [for (int i = 0; i < cached.count; i++) cached.file(i).path]
          : await chapterMedia(
              db, _book, _source, chapter,
              audio: false,
              live: () => mounted && generation == _generation && (index - _index).abs() <= 1,
              background: index != _index,
              resolvedMedia: _resolvedMedia,
              nextChapter: _chapters[(index + 1) % _chapters.length]['url'],
            );
      if (!mounted || generation != _generation || (index - _index).abs() > 1) return;
      final result = mangaChapter(links, heading && links.isEmpty, _hideTitle, initial ? _page : 0);
      final images = [for (final int i in result[3]) links[i]];
      // Reserve both boundary IDs so toggling titles never changes an image ID.
      final int kind = result[0];
      final first = _nextId + (kind == 0 ? 1 : 0);
      _nextId += kind == 2 ? 1 : images.length + 2;
      setState(() {
        _sections[index] = {
          'kind': kind,
          'first': first,
          'title': chapter['title'],
          'count': images.length,
          'offline': offline,
          'chapter': chapter['url'],
          'refresh': <int>{if (refresh) for (int i = 0; i < images.length; i++) i},
          'images': images,
          'end': _nextId - (kind == 0 ? 1 : 0),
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
      _warmImages();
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

  int _firstImage(Map item) => (item['first'] as int) + (item['kind'] == 1 ? 1 : 0);

  int get _currentImage => _firstImage(_sections[_index]!) + _page;

  void _warmImages() {
    if (!_visible || _preload == 0 || _source.isEmpty || !_sections.containsKey(_index)) {
      _prefetch.plan(const []);
      return;
    }
    final keys = _sections.keys.toList()..sort();
    final ranges = <List<int>>[
      for (final key in keys)
        [_firstImage(_sections[key]!), _sections[key]!['count'] == 0 ? 1 : _sections[key]!['count']],
    ];
    final next = mangaPreload(_currentImage, _previous, ranges, _preload);
    _prefetch.plan(next.where((id) {
      final section = _section(id)?.value;
      return section != null && section['offline'] != true && section['count'] != 0;
    }));
  }

  Future<Uint8List?> _image(int id, int token) async {
    final item = _section(id)?.value;
    if (item == null) return null;
    final String link = item['images'][id - _firstImage(item)];
    final generation = _generation;
    try {
      if (item['offline'] == true) return await File(link).readAsBytes();
      if (token > 0) {
        final warm = _prefetch.take(id, (temporary) {
          final cancel = _downloads.remove(temporary);
          if (cancel != null) _downloads[token] = cancel;
        });
        if (warm != null) return await warm;
      }
      final position = id - _firstImage(item);
      final refresh = item['refresh'] as Set<int>;
      final data = await mangaImage(
        db, _url, item['chapter'], link, _source,
        refresh: refresh.contains(position),
        progress: (value) {
          if (generation == _generation) _pages.currentState?.progress(token, value);
        },
        cancel: (callback) => _downloads[token] = callback,
      );
      refresh.remove(position);
      return data;
    } finally {
      if (generation == _generation) _downloads.remove(token);
    }
  }

  void _center(int id, int jump, {bool seek = false}) {
    if (jump != _jump || !seek && id == _current) return;
    final entry = _section(id);
    if (entry == null) return;
    final section = entry.value;
    final int count = section['count'];
    final changed = _index != entry.key;
    setState(() {
      _previous = _currentImage;
      _index = entry.key;
      _current = id;
      if (seek) _jump++;
      _page = count == 0 ? 0 : (id - _firstImage(section)).clamp(0, count - 1);
    });
    _save();
    if (changed) _nearby();
    _warmImages();
  }

  void _queue(Future<void> Function() operation) {
    _writes = _writes.then((_) => operation()).catchError((Object error) {
      _message('保存失败  $error');
    });
  }

  void _recordTime({required bool reading}) {
    final start = _started, end = DateTime.now().millisecondsSinceEpoch;
    _started = reading && _visible && _sections.containsKey(_index) && widget.settings['record'] != false
        ? end : null;
    if (start == null || end <= start) return;
    final String name = _book['name'];
    _queue(() => db.elapsed(name, start, end));
  }

  void _save() {
    final book = _book, chapter = _chapters[_index], position = _page;
    final time = DateTime.now().millisecondsSinceEpoch;
    _queue(() => db.progress(book, chapter, position, time));
    _recordTime(reading: true);
  }

  Future<void> _contents() async {
    final generation = _generation;
    await _writes;
    if (!mounted || generation != _generation) return;
    final choice = await chooseChapter(context, db, _book, _chapters, _index,
        persistOrder: _chapters.length == _book['totalChapterNum'],
        resolvedMedia: _resolvedMedia,
        onBookmark: (_sections[_index]?['count'] ?? 0) == 0 ? null : _bookmark,
        onReordered: (jump) async {
          if (mounted && generation == _generation) await _open(resume: true, jump: jump);
        });
    if (mounted && generation == _generation && choice != null) _go(choice.$1, choice.$2);
  }

  Future<void> _switchBook() async {
    if (_switching) return;
    _closeMenu();
    _switching = true;
    try {
      await _writes;
      if (!mounted) return;
      final next = await widget.onBookSource!(_book);
      if (!mounted || next == null) return;
      _url = next;
      await _open(resume: true);
    } catch (error) {
      _message('$error');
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
      _message('$error');
    }
  }

  Future<void> _bookmark() async {
    final chapter = _chapters[_index];
    final page = _page;
    // The directory can reverse the stored order while it is open.
    final saved = await db.directory(_url);
    final row = saved.where((entry) => entry['url'] == chapter['url']).firstOrNull;
    if (row == null) throw const FormatException('书签所在章节已变更');
    await db.bookmark(row, page, '第 ${page + 1} 页', '');
  }

  void _original(int id) {
    final section = _section(id)?.value;
    if (section == null) return;
    showPhotos(
      context,
      count: section['count'],
      initial: id - _firstImage(section),
      load: (i) {
        final String link = section['images'][i];
        return section['offline'] == true
            ? File(link).readAsBytes()
            : mangaImage(db, _url, section['chapter'], link, _source);
      },
    );
  }

  void _option(int option) {
    switch (option) {
      case -1:
        _number(false);
        return;
      case -2:
        _number(true);
        return;
      case -3:
        _panel(MangaFooterPanel(
          saved: _footer,
          colors: widget.colors,
          changed: (value) {
            setState(() => _footer = value);
            widget.save('mangaFooter', value);
          },
        ), dim: true);
        return;
      case -4:
      case -5:
        if (option == -4) _closeMenu();
        _adjust(option == -5);
        return;
    }
    setState(() {
      _flags = mangaToggle(_flags, option);
      if (option == 9) {
        for (final item in _sections.values) {
          if (item['count'] == 0) continue;
          final first = _firstImage(item);
          item['kind'] = _hideTitle ? 0 : 1;
          item['first'] = first - item['kind'];
          item['end'] = first + item['count'] + item['kind'];
        }
        _current = _currentImage;
        _jump++;
      }
    });
    if (option >= 2) widget.onFlags(_flags & savedMangaFlags);
  }

  List<PopupMenuEntry<int>> _options(BuildContext context) {
    final color = widget.colors == null ? Theme.of(context).colorScheme.onSurface : Color(widget.colors!['text']);
    PopupMenuEntry<int> item(int option, String key, String label, [int? value]) {
      var title = context.label(key, label);
      if (value != null) title = title.replaceAll(RegExp(r'%(?:1\$)?[sd]'), '$value');
      return readerMenuOption(color, option, title, checked: option < 0 ? null : _flags & (1 << option) != 0);
    }
    return [
      item(-1, 'pre_download_m', '预下载%s页', _preload),
      item(7, 'disable_manga_scale', '禁用漫画缩放'),
      item(8, 'disable_manga_click_scroll', '禁用点击翻页'),
      item(0, 'enable_auto_page_scroll', '开启自动翻页'),
      item(1, 'enable_auto_scroll', '开启滚动'),
      if (_flags & 3 != 0) item(-2, 'manga_auto_page_speed', '翻页速度 %s', _speed),
      item(4, 'enable_manga_horizontal_scroll', '水平滚动'),
      if (_flags & 48 == 16) item(6, 'disable_horizontal_page_snap', '禁用水平翻页效果'),
      item(5, 'disable_manga_page_anim', '禁用翻页动画'),
      item(-3, 'manga_footer_config', '页脚配置'),
      item(-4, 'manga_color_filter', '滤镜'),
      item(9, 'hide_manga_title', '隐藏漫画列表标题'),
      item(2, 'manga_epaper', '墨水屏'),
      if (_flags & 4 != 0) item(-5, 'manga_epaper_stting', '墨水屏设置'),
      item(3, 'enable_manga_gray', '开启图片灰色'),
    ];
  }

  Widget _progress(int count) {
    final theme = Theme.of(context);
    final text = theme.brightness == Brightness.dark ? Colors.white : Colors.black87;
    final accent = widget.colors == null ? theme.colorScheme.primary : Color(widget.colors!['accent']);
    Widget chapter(String label, int delta) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .32),
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: text, disabledForegroundColor: text, padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 42), tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 14, height: 22 / 14, fontWeight: FontWeight.normal, letterSpacing: 0),
        ),
        onPressed: _index + delta < 0 || _index + delta >= _chapters.length ? null : () => _go(_index + delta, 0),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
    return Material(
      color: widget.colors?['bottom'] == null ? theme.scaffoldBackgroundColor : Color(widget.colors!['bottom']),
      child: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(children: [
          chapter(context.label('previous_chapter', '上一章'), -1),
          Expanded(child: readerSeekBar(Slider(
            activeColor: accent, inactiveColor: text.withValues(alpha: .2),
            value: count == 0 ? 0 : _page.toDouble(),
            max: count > 1 ? count - 1.0 : 0,
            semanticFormatterCallback: (v) => count > 0 ? '${v.round() + 1} / $count' : _chapters[_index]['title'],
            onChanged: count <= 1 ? null : (value) {
              if (value.round() == _page) return;
              setState(() {
                _previous = _currentImage;
                _page = value.round();
                _current = _currentImage;
                _jump++;
              });
            },
            onChangeEnd: (_) {
              _save();
              _warmImages();
            },
          ))),
          chapter(context.label('next_chapter', '下一章'), 1),
        ]),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    // An Android system overlay can take focus without covering the page.
    // Toggling immersive mode on focus loss can dismiss and reopen that overlay.
    if (_visible) _systemBars(!_menu && _error == null && _sections.isNotEmpty && ModalRoute.isCurrentOf(context) == true);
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
    final addition = !_menu || widget.settings['readingStyle']?['showReadTitleAddition'] != true
        ? null : chapterBar(context, db, _book, _chapters[_index], _source,
      external: _external,
      onBrowser: (value) {
        setState(() => _external = value);
        widget.save('readingStyle', {...?widget.settings['readingStyle'] as Map?, 'readUrlInBrowser': value});
      },
    );
    if (count == 0) footer['page'] = true;
    final ratio = count == 0
        ? _index == 0 ? '0.0%' : '${((_index + 1) * 100 / _chapters.length).toStringAsFixed(1)}%'
        : pageTips(_index, _chapters.length, _page, count)[2];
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
        if (!done) _closeMenu();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          top: false, bottom: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Focus(
                autofocus: true,
                onFocusChange: focusReaderWindow,
                onKeyEvent: (_, event) {
                  if (event.logicalKey == LogicalKeyboardKey.contextMenu) {
                    if (event is KeyDownEvent && !_menu) setState(() => _menu = true);
                    return KeyEventResult.handled;
                  }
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
                  onRetry: (id) {
                    final item = _section(id)?.value;
                    if (item != null) (item['refresh'] as Set<int>).add(id - _firstImage(item));
                  },
                  cancel: (token) => _downloads.remove(token)?.call(),
                  onCenter: _center,
                  onImage: _original,
                  onMenu: () => setState(() => _menu = true),
                  onMore: () => _fetch(keys.last + 1),
                ),
              ),
              if (!_menu && !footer['hidden']!)
                Positioned(
                  left: 0, bottom: 0, right: 0, height: 30,
                  child: MangaFooter(
                    TimeOfDay.now().format(context), footer['center']!,
                    mangaLabel(footer, {
                      'page': context.label('manga_check_page_number', '页数'),
                      'chapter': context.label('manga_check_chapter', '章节'),
                      'progress': context.label('manga_check_progress', '总进度'),
                    }, {
                      'name': _chapters[_index]['title'],
                      'numbers': [_page, count, _index, _chapters.length],
                      'ratio': ratio,
                    }),
                  ),
                ),
              if (_menu) readerMenuTransition(
                closing: _closing, animate: _animateMenu,
                content: context.label('content', '内容'), dismiss: _closeMenu,
                onEnd: _closing ? () => setState(() => _menu = _closing = false) : null,
                top: SizedBox(
                  height: MediaQuery.paddingOf(context).top + kToolbarHeight + (addition?.preferredSize.height ?? 0),
                  child: AppBar(
                    leading: BackButton(color: Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7),
                        onPressed: () => Navigator.pop(context)),
                    title: InkWell(onTap: widget.onInfo == null ? null : _bookInfo,
                      child: Text(_book['name'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                    bottom: addition,
                    actions: [
                      if (widget.onBookSource != null)
                        IconButton(tooltip: context.label('change_origin', '换源'),
                          icon: const ImageIcon(AssetImage('assets/navigation/exchange.png')), onPressed: _switchBook),
                      if (_source.isNotEmpty)
                        IconButton(
                          tooltip: context.label('refresh', '刷新'),
                          icon: const ImageIcon(AssetImage('assets/navigation/refresh_black_24dp.png')),
                          onPressed: () => _go(_index, _page, refresh: true),
                        ),
                      IconButton(
                        tooltip: context.label('chapter_list', '目录'), onPressed: _contents,
                        icon: const ImageIcon(AssetImage('assets/navigation/toc.png')),
                      ),
                      SizedBox(width: 40, child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: readerMenuButton<int>(
                          tooltip: context.label('more_options', '更多选项'),
                          onSelected: _option, itemBuilder: _options,
                        ),
                      )),
                    ],
                  ),
                ),
                bottom: _progress(count),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
