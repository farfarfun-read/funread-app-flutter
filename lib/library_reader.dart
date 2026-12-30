import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:mime/mime.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;
import 'screen_awake.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kDebugMode;
import 'package:flutter/gestures.dart' show DeviceGestureSettings, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'aloud_config.dart' show AloudPreferences;
import 'android_components.dart' show focusReaderWindow;
import 'app_labels.dart';
import 'package:flutter/services.dart';

import 'package:just_audio/just_audio.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:pdfx/pdfx.dart' show PdfDocument;

import 'chapter_bar.dart';
import 'chapter_editor.dart';
import 'chapter_options.dart';
import 'diagnostics.dart';
import 'dict.dart';
import 'logs.dart' show DiagnosticLog;
import 'effective_rules.dart';
import 'file_manager.dart';
import 'library_rules.dart' show editReplacement;
import 'library_sources.dart' show editLibrarySource, openWeb;
import 'library_backup.dart';
import 'open_android_file.dart';
import 'page_keys.dart';
import 'pdf_chapters.dart';
import 'photo.dart';
import 'reader_actions.dart';
import 'reader_choice.dart';
import 'reader_menu_overlay.dart' show readerMenuTransition;
import 'reader_theme.dart';
import 'reading_pages.dart';
import 'reading_settings.dart';
import 'reading_tips.dart';
import 'tap_grid.dart';
import 'api.dart';
import 'bookmarks.dart';
import 'library_audio.dart';
import 'library_contents.dart';
import 'narration_panel.dart';
import 'source_reader.dart';
import 'speech_picker.dart';
import 'speech_stream.dart';
import 'source_login.dart';
import 'library_offline.dart';
import 'manga_cache.dart';

Iterable<(int, String)> narrationSegments(String text, int position, {List<int> pages = const []}) sync* {
  var cursor = position.clamp(0, text.length);
  if (cursor > 0 && cursor < text.length && text.codeUnitAt(cursor) & 0xfc00 == 0xdc00) cursor--;
  for (final end in [...pages, text.length]) {
    if (end <= cursor) continue;
    for (final part in utterances(text.substring(cursor, end))) {
      final start = text.indexOf(part, cursor);
      if (start < 0 || start + part.length > end) throw const FormatException('朗读位置已变更');
      cursor = start + part.length;
      yield (start, part);
    }
    cursor = end;
  }
}

// A speech engine may split a long paragraph into several requests. Media
// buttons still navigate by paragraph, including an optional page boundary.
Iterable<int> narrationParagraphs(String text, {List<int> pages = const []}) sync* {
  final readable = RegExp(r'[^\s\p{C}\p{P}\p{Z}\p{S}]', unicode: true);
  final lines = RegExp(r'[^\n]+');
  var cursor = 0;
  for (final end in [...pages, text.length]) {
    if (end <= cursor || end > text.length) continue;
    for (final match in lines.allMatches(text.substring(cursor, end))) {
      if (readable.hasMatch(match[0]!)) yield cursor + match.start;
    }
    cursor = end;
  }
}

typedef ChapterSourceChange = Future<({String url, String? content})?> Function(Map, Map);

/// Keeps the active speech cursor, engine and media session alive while the
/// user browses the shelf. The detached reader builds no controls or shortcuts.
class ReaderPlayback {
  final _visible = ValueNotifier(true);
  GlobalKey _key = GlobalKey();
  _LibraryReaderState? _hidden;
  OverlayEntry? _entry;
  int _generation = 0;

  String? get backgroundUrl => _hidden?._url;

  Widget view(LibraryReader reader) => ValueListenableBuilder<bool>(
    valueListenable: _visible, child: KeyedSubtree(key: _key, child: reader),
    builder: (_, visible, child) => visible ? child! : const SizedBox.shrink(),
  );

  void _hide(_LibraryReaderState state) {
    final overlay = Overlay.of(state.context);
    final page = KeyedSubtree(key: _key, child: state.widget);
    _hidden = state;
    _visible.value = false;
    overlay.insert(_entry = OverlayEntry(builder: (_) => page, maintainState: true));
    Navigator.pop(state.context);
  }

  void _detach() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _hidden = null;
  }

  // Move the global key back into a route within the same frame.
  void show() {
    _generation++;
    final state = _hidden;
    _detach();
    _visible.value = true;
    state?._returnToReader();
  }

  void _finished(_LibraryReaderState state) {
    if (_hidden != state) return;
    _detach();
    _key = GlobalKey();
  }

  Future<void> stop() async {
    final state = _hidden;
    if (state == null) return;
    state._endSpeech();
    await state._writes;
  }

  void dispose() {
    _generation++;
    _detach();
    _visible.dispose();
  }
}

class LibraryReader extends StatefulWidget {
  const LibraryReader({
    super.key,
    required this.library,
    required this.url,
    this.openPdf = PdfDocument.openFile,
    this.inBookshelf = true,
    this.chapter,
    this.position,
    required this.recordTime,
    this.antiAlias = false,
    this.saveAudio,
    this.onImportSpeech,
    this.mediaButtons,
    this.playback,
    this.cachedCover,
    this.startReading = false,
    this.replaceEnableDefault = true,
    required this.fontSize,
    required this.style,
    required this.onStyle,
    required this.dark,
    this.ink = false,
    this.onDark,
    this.onRules,
    this.onInfo,
    this.onBookSource,
    this.onMissingSource,
    this.onChapterSource,
    this.onUpdateDirectory,
    this.onHelp,
    this.onTocRule,
    this.onGridHelp,
    this.onMenuHelp,
    this.onIdleBackup,
    required this.onFontSize,
  });

  final Library library;
  final Future<PdfDocument> Function(String) openPdf;
  final String url;
  final int? chapter, position;
  final bool recordTime, antiAlias, replaceEnableDefault;
  final bool inBookshelf;
  final Future<void> Function(String, bool)? saveAudio;
  final Future<void> Function(String)? onImportSpeech;
  final ReaderMediaButtons? mediaButtons;
  final ReaderPlayback? playback;
  final Future<Uint8List>? Function(Map)? cachedCover;
  final bool startReading;
  final double fontSize;
  final Map style;
  final bool dark, ink;
  final ValueChanged<bool>? onDark;
  final VoidCallback? onGridHelp, onMenuHelp;
  final Future<void> Function()? onIdleBackup;
  final Future<void> Function()? onRules;
  final ReaderDetails? onInfo;
  final Future<String?> Function(Map)? onBookSource;
  final Future<String?> Function(Map)? onMissingSource;
  final ChapterSourceChange? onChapterSource;
  final Future<void> Function(Map)? onUpdateDirectory;
  final VoidCallback? onHelp;
  final Future<String?> Function(String rule)? onTocRule;
  final ValueChanged<Map> onStyle;
  final ValueChanged<double> onFontSize;

  @override
  State<LibraryReader> createState() => _LibraryReaderState();
}

double? columnGap(Map style, Size size, bool tablet) {
  final landscape = size.width > size.height;
  final enabled = switch (style['doubleHorizontalPage']) {
    '1' => true,
    '2' => landscape && style['animation'] != 4,
    '3' => (landscape || tablet) && style['animation'] != 4,
    _ => false,
  };
  final gap = (readingInset(style, 'padding', 'Left') + readingInset(style, 'padding', 'Right')).toDouble();
  return enabled && size.width > gap + 96 ? gap : null;
}

List<int> spreadOffsets(List<int> offsets, bool doublePage) =>
    doublePage ? [for (var i = 0; i < offsets.length; i += 2) offsets[i]] : offsets;

// Keep offsets in the original string. Trimming or normalizing CRLF changes bookmark positions.
List<int> pageOffsets(String text, Size size, TextStyle style, TextScaler scaler, TextDirection direction, {
  double header = 0, double spacing = 0, Map<int, double>? leading, int base = 0,
  double? glyphHeight, bool heading = false, bool useZhLayout = false,
}) {
  if (text.isEmpty || size.isEmpty) return [0];
  final lines = measureReadingLines(text, style, direction, scaler, size.width, useZhLayout: useZhLayout);
  if (lines.isEmpty) return [0];
  final em = scaler.scale(style.fontSize ?? 14);
  final advance = em * (style.height ?? 1);
  final height = glyphHeight ?? advance;
  final boxes = <List<double>>[];
  double top = 0;
  for (final (i, line) in lines.indexed) {
    boxes.add([i == 0 ? 0 : top + header, top + height + header]);
    top += advance + (line.hardBreak ? em * spacing / 10 : 0);
  }
  final starts = measuredPages(size.height.floor().clamp(1, 0x7fffffff), boxes);
  final offsets = [for (final index in starts) lines[index].start];
  // TextPage.upLinesPosition distributes the remaining space only on near-full pages.
  if (leading != null && em > 0) {
    for (final (page, first) in starts.indexed) {
      final last = (page + 1 < starts.length ? starts[page + 1] : boxes.length) - 1;
      final gaps = last - first + (first == 0 && heading ? 1 : 0);
      if (gaps <= 0) continue;
      final free = size.height - (boxes[last][1] - boxes[first][0]);
      if (free > 0 && free < advance + height) {
        leading[base + offsets[page]] = free / gaps / em;
      }
    }
  }
  return offsets;
}

List<int> illustratedPages(
  String text, Size size, TextStyle style, TextScaler scaler, TextDirection direction,
  Map<int, List<int>> images, double Function(int) height, {
  required Map<int, (int, double)> figures, bool single = false, bool useZhLayout = false,
  double heading = 0, double spacing = 0, Map<int, double>? leading, double? glyphHeight,
}) {
  final breaks = {0, ...images.keys, text.length}.toList()..sort();
  final pages = <int>[if (single && heading > 0) 0];
  // Adjacent illustrations can have the same text offset, but each has its own column.
  for (var i = 0; i < breaks.length; i++) {
    final start = breaks[i];
    final part = i + 1 < breaks.length ? text.substring(start, breaks[i + 1]) : '';
    var header = pages.isEmpty ? heading : 0.0;
    final files = images[start] ?? const <int>[];
    for (final index in files) {
      final h = height(index).clamp(0.0, size.height);
      if (header > 0 && h + header > size.height) {
        pages.add(start);
        header = 0;
      }
      figures[pages.length] = (index, h);
      header += h;
      if (single || index != files.last || part.isEmpty ||
          header + (glyphHeight ?? scaler.scale(style.fontSize ?? 14)) > size.height) {
        pages.add(start);
        header = 0;
      }
    }
    if (part.isEmpty) continue;
    final offsets = pageOffsets(part, size, style, scaler, direction, header: header, spacing: spacing,
        leading: leading, base: start, heading: pages.isEmpty && heading > 0, glyphHeight: glyphHeight,
        useZhLayout: useZhLayout);
    pages.addAll(offsets.map((offset) => start + offset));
  }
  return pages.isEmpty ? [0] : pages;
}

typedef _ReaderLayout = (Size, TextStyle, TextScaler, TextDirection, double?, double, double, double);

class _LibraryReaderState extends State<LibraryReader> with WidgetsBindingObserver {
  late final Library db = widget.library;
  late bool _dark = widget.dark;
  late double _font = widget.fontSize;
  late Map _style = readingSettings(widget.style);
  late List<int> _taps = List<int>.from(_style['taps'] ?? defaultTaps());
  ReadingText _display = ReadingText('', [], []);
  FilteredChapter _filtered = (
    text: '', titleOffset: null, effective: [], anchors: [], prefix: 0, onlineSpaces: false, conversion: [],
  );
  int? get _titleOffset => _filtered.titleOffset;
  BookMatches? _matches, _previousSearch;
  TextRange? _searchRange, _headingRange, _spoken;
  bool _rawSearch = false;
  Timer? _auto, _wheel;
  bool _confirmedSeek = false;
  bool? _restoreProgress;
  (int, int)? _beforeJump;
  String? _fontFamily;
  Map get _paper => readingPaper(_style, _dark);
  Map _book = const {};
  Map? _source;
  Map _config = const {};
  int? _bookAnimation;
  bool _reflow = false;
  bool _splitLong = true;
  List<Map> _chapters = [];
  // Navigation uses Android chapter groups. The database keeps its original page rows.
  List<Map>? _pdfPages;
  PdfChapters? get _pdf => _pdfPages == null ? null : PdfChapters(_pdfPages!.length);
  Map get _savedChapter => _pdfPages?[_index * PdfChapters.pagesPerChapter + _position] ?? _chapter;
  int get _savedOffset => _pdfPages == null ? _position : 0;
  int _index = 0, _position = 0, _request = 0;
  Map get _chapter => _chapters[_index];
  List<String> _images = const [];
  late Future<Uint8List> Function(int, {bool refresh}) _loadImage;
  SaveDocument? _saveImage;
  bool _imagesOnly = false;
  List<int> get _anchors => _filtered.anchors;
  String get _imageStyle => _config['imageStyle']?.toString().toUpperCase() ?? (_pdfPages == null ? 'DEFAULT' : 'FULL');
  final _imageSizes = <int, Size>{};
  final _figures = <int, (int, double)>{};
  final _inline = <int, int>{};
  Widget? _heading;
  String? _text, _error;
  bool _loading = false, _menu = false, _closingMenu = false, _lastPage = false;
  _ReaderLayout? _layout;
  List<int>? _columns;
  Map<int, double> _leading = {};
  List<int> _starts = [0];
  int _page = 0;
  int? _started;
  late String _url = widget.url;
  Future<void> _writes = Future.value();
  AudioPlayer? _voice;
  StreamSubscription<Duration>? _voiceProgress;
  (int, int, int)? _onlineSegment;
  void Function()? _cancelVoice;
  Map? _engine;
  String? _bookSpeech, _systemPackage;
  bool _voiceReady = false;
  (String, Completer<bool>)? _consent;
  FlutterTts? _tts;
  int _speech = 0;
  Narration? _narration;
  bool _speaking = false, _speechPanel = false;
  int? _pendingTimer;
  bool get _followSystem => _style['ttsFollowSys'] != false;
  int get _rate => _followSystem ? 10 : (_style['ttsSpeechRate'] as int? ?? 5) + 5;
  Map<String, String>? _selectedVoice;
  bool _active = true, _backgrounded = false;
  bool _checkingProgress = false;
  bool _showCloudProgress = false;
  StreamSubscription<bool>? _connection;
  int get _now => DateTime.now().millisecondsSinceEpoch;

  Timer? _screenTimer;
  Timer? _backupTimer;
  bool _awake = false;
  (bool, bool)? _barsHidden;

  void _setAwake(bool value) {
    if (_awake == value) return;
    _awake = value;
    unawaited(ScreenAwake.device.set(this, value).catchError((Object error) => _message('$error')));
  }

  void _keepLight() {
    if (!Platform.isAndroid) return;
    _screenTimer?.cancel();
    final seconds = int.parse(_style['keepLight'] ?? '0');
    _setAwake(_active && seconds != 0);
    if (_active && seconds > 0) {
      _screenTimer = Timer(Duration(seconds: seconds), () => _setAwake(false));
    }
  }

  void _bars(bool hide) {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final top = hide && _style['hideStatusBar'] == true;
    final bottom = hide && _style['hideNavigationBar'] == true;
    if (_barsHidden == (top, bottom)) return;
    _barsHidden = (top, bottom);
    unawaited(SystemChrome.setEnabledSystemUIMode(
      top && bottom ? SystemUiMode.immersiveSticky : top || bottom ? SystemUiMode.manual : SystemUiMode.edgeToEdge,
      overlays: [if (!top) SystemUiOverlay.top, if (!bottom) SystemUiOverlay.bottom],
    ).catchError((Object error) => _message('$error')));
  }

  void _screen({bool reset = false}) {
    if (reset || _active) _bars(!reset && !_menu);
    if (!Platform.isAndroid) return;
    _keepLight();
    final direction = reset ? '0' : _style['screenOrientation'];
    unawaited(SystemChrome.setPreferredOrientations(readerDirections[direction] ?? const [])
        .catchError((Object error) => _message('$error')));
    _brightness(reset: reset);
  }

  String get _brightnessKey => _dark ? 'nightBrightness' : 'brightness';

  void _brightness({bool reset = false}) {
    if (!Platform.isAndroid) return;
    final brightness = reset ? null : readerScreenBrightness(_style, _dark);
    final screen = ScreenBrightness.instance;
    unawaited((brightness == null
        ? screen.resetApplicationScreenBrightness()
        : screen.setApplicationScreenBrightness(brightness))
        .catchError((Object error) => _message('$error')));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.mediaButtons?.reader = _startFromMedia;
    if (Platform.isAndroid) _active = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (widget.inBookshelf) {
      _connection = onReaderReconnect(_checkProgressOnResume, _message);
      Dav.hasReaderAccount().then((available) {
        if (mounted && available) setState(() => _showCloudProgress = true);
      });
    }
    if (_active) _screen();
    _open();
  }

  void _startFromMedia() {
    if (mounted && !_loading && !_speaking && _text != null && ModalRoute.isCurrentOf(context) == true) {
      unawaited(_speak());
    }
  }

  @override
  void dispose() {
    if (widget.mediaButtons?.reader == _startFromMedia) widget.mediaButtons?.reader = null;
    _connection?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _active = false;
    if (!_backgrounded) _screen(reset: true);
    _auto?.cancel();
    _wheel?.cancel();
    _backupTimer?.cancel();
    _request++;
    _consent?.$2.complete(false);
    // A normal route exit is synced by LibraryHome. A detached session
    // already scheduled its final update before removing its overlay.
    _endSpeech(upload: false);
    _voiceProgress?.cancel();
    _voice?.dispose();
    _stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_backgrounded) return;
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      _screen();
      _start();
      _checkProgressOnResume();
    } else {
      // A system prompt takes focus without closing the reader or its immersive window.
      _keepLight();
      _stop();
      if (!kDebugMode && state == AppLifecycleState.paused && widget.inBookshelf &&
          !_checkingProgress && !_loading && _text != null) {
        final request = _request;
        unawaited(pauseReadingProgress(db, _url, _writes,
            () => mounted && !_active && !_backgrounded && request == _request));
      }
    }
  }

  Future<void> _checkProgressOnResume() async {
    final request = _request, offset = _position;
    bool current() => mounted && _active && !_loading && !_speaking && _auto == null &&
        _text != null && request == _request && offset == _position && ModalRoute.isCurrentOf(context) == true;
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

  Future<void> _cloudProgress(ProgressDirection direction) async {
    if (_checkingProgress || !widget.inBookshelf) return;
    if (_auto != null) _automatic();
    if (_narration != null) setState(_endSpeech);
    final request = _request, offset = _position, url = _url;
    bool current() => mounted && _active && !_loading && request == _request && offset == _position &&
        url == _url && ModalRoute.isCurrentOf(context) == true;
    _checkingProgress = true;
    try {
      await _writes;
      if (!mounted || !current()) return;
      final result = await Dav.savedReaderProgress(db, url, direction, current: current, confirm: (chapter, position) async {
        if (!mounted || !current()) return false;
        final title = direction == ProgressDirection.overwrite
            ? context.label('cover_book_progress', '覆盖云端进度') : context.label('get_book_progress', '拉取云端进度');
        final message = switch (direction) {
          ProgressDirection.pull => context.label('current_progress_exceeds_cloud', '当前进度超过云端进度，是否同步？'),
          ProgressDirection.overwrite => '使用当前阅读进度覆盖云端进度？',
          ProgressDirection.sync => context.label('cloud_progress_exceeds_current', '云端进度超过当前进度，是否同步？'),
        };
        final choice = await readerDialog<bool>(context: context, builder: (dialog) => readerAlert(
          _dialogColors, title, Text('$message\n$chapter  ·  $position'), [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('no', '否'))),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('dialog_confirm', '确定'))),
          ],
        ));
        return choice == true && current();
      });
      if (!mounted || !current()) return;
      switch (result) {
        case 'download':
          _message('已同步最新阅读进度');
          await _open(resume: true);
        case 'upload':
          _message(context.label('upload_book_success', '上传成功'));
        case 'equal':
          _message(context.label('sync_book_progress_success', '进度同步成功'));
        case 'missing':
          _message('未找到云端阅读进度');
        case 'hidden':
          _message('云端章节尚未解锁');
      }
    } catch (error) {
      if (current()) _message('同步失败  $error');
    } finally {
      _checkingProgress = false;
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
    final time = readerProgressTime(_book);
    final book = _book, chapter = _savedChapter;
    final offset = _savedOffset;
    _queue(() => db.progress(book, chapter, offset, time));
    if (widget.onIdleBackup != null) {
      _backupTimer?.cancel();
      _backupTimer = Timer(const Duration(minutes: 5), () async {
        await _writes;
        if (mounted) await widget.onIdleBackup?.call();
      });
    }
  }

  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _open({bool resume = false, (int, int)? jump, bool keepMenu = false}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      try {
        _fontFamily = await readingFont(db.directoryPath, _style);
      } catch (error) {
        _style.remove('font');
        _fontFamily = systemFamilies[systemTypeface(_style)];
        _message('字体载入失败，使用系统字体  $error');
      }
      final state = await openReader(db, 'text', _url, recover: widget.onMissingSource, openPdf: widget.openPdf);
      final isPdf = PdfChapters.isPdf(state['book']);
      final entries = isPdf ? await db.directory(state['book']['bookUrl'])
          : await db.readingDirectory(state['book'], converter: _style['converter'] ?? 0);
      if (!mounted || request != _request) return;
      _beforeJump = null;
      _previousSearch = null;
      _book = state['book'];
      _url = _book['bookUrl'];
      _source = state['source'];
      _bookAnimation = null;
      _reflow = false;
      _splitLong = true;
      _bookSpeech = null;
      _config = const {};
      try {
        final config = jsonDecode(_book['readConfig'] ?? 'null');
        if (config is Map) _config = config;
        _reflow = config is Map && config['reSegment'] == true;
        _splitLong = config is! Map || config['splitLongChapter'] != false;
        if (config is Map) _bookSpeech = speechChoice(config['ttsEngine']);
        final mode = config is Map ? config['pageAnim'] : null;
        if (mode is int && mode >= 0 && mode < androidAnimations.length) _bookAnimation = mode;
      } on FormatException {
        // Invalid legacy options should not block opening the book.
      }
      final visible = entries.take(state['visible']).toList();
      _pdfPages = isPdf ? visible : null;
      _chapters = _pdf?.directory(visible) ?? visible;
      if (_chapters.isEmpty && _config['readSimulating'] == true) {
        throw const FormatException('模拟追读暂未解锁章节');
      }
      if (_chapters.isEmpty) throw const FormatException('没有可阅读的章节');
      final int requested = jump?.$1 ?? (resume ? null : widget.chapter) ?? state['index'];
      final index = visible.indexWhere((row) => row['index'] == requested);
      if (index < 0) throw const FormatException('章节已变更');
      final same = state['chapter']?['url'] == visible[index]['url'];
      final int position = jump?.$2 ?? (resume ? null : widget.position) ?? (same ? state['position'] : 0);
      await _loadRow(index, position, keepMenu: keepMenu);
      if (!resume && mounted && _text != null && widget.startReading) {
        _startFromMedia();
      } else if (!resume && mounted && _text != null && widget.onGridHelp != null) {
        await _grid();
        if (mounted) widget.onGridHelp!();
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _dictionary(String word) async {
    final request = _request;
    final rules = (await db.rules('dictRules')).where((rule) => rule['enabled'] == true).toList();
    if (!mounted || request != _request) return;
    final colors = _dialogColors;
    await readerDialog<void>(context: context,
        builder: (_) => DictPanel(colors: colors, rules: rules, word: word));
  }

  Future<void> _loadRow(int index, int position, {bool keepMenu = false}) {
    final pdf = _pdf;
    return _load(pdf?.chapterOf(index) ?? index, keepMenu: keepMenu,
        position: pdf == null ? position : index % PdfChapters.pagesPerChapter);
  }

  Future<void> _load(
    int index, {
    int position = 0,
    bool last = false,
    bool speaking = false,
    bool keepMenu = false,
    BookMatches? matches,
  }) async {
    if (!speaking && _narration != null) _endSpeech();
    if (index < 0 || index >= _chapters.length) {
      _message(index < 0 ? '已经是第一章' : '已经是最后一章');
      return;
    }
    _stop();
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      if (!keepMenu) _menu = false;
      _index = index;
      _position = position;
      _lastPage = last;
      _matches = matches;
      _spoken = null;
      _text = null;
    });
    try {
      final row = _chapters[index], book = _book;
      final epub = _epub, source = _source, url = _url, pdf = _pdf;
      final sizes = <int, Size>{};
      final ChapterContent page;
      if (pdf != null) {
        final images = pdf.images(index);
        // Lay out the chapter before painting. An unknown first image can incorrectly push the title onto its own page.
        await readPdf(db, url, (doc) async {
          for (final (i, src) in images.indexed) {
            if (!mounted || request != _request) return;
            sizes[i] = await readPdfPage(doc, int.parse(src), (page) => Size(page.width, page.height));
          }
        }, openPdf: widget.openPdf);
        page = ChapterContent('', images, List.filled(images.length, 0));
      } else {
        page = epub ? await db.chapterPage(row) : await chapterSource(
            db, book, source, _chapters, index, live: () => mounted && request == _request);
      }
      if (!mounted || request != _request) return;
      final images = page.images;
      final viewWidth = View.of(context).physicalSize.width.round();
      final files = epub || pdf != null || images.isEmpty ? null : (await savedMedia(db, url, index: row['index']))[row['index']];
      Future<Uint8List> image(int i, {bool refresh = false}) async {
        if (pdf != null) return pdfPageImage(db, url, int.parse(images[i]), viewWidth, openPdf: widget.openPdf);
        if (epub) return db.epubImage(url, images[i]);
        if (!refresh && files != null && files.chapter == row['url'] && !files.audio && files.count == images.length) {
          final file = files.file(i);
          if (await file.exists()) return file.readAsBytes();
        }
        final current = _source;
        if (current == null || current['bookSourceUrl'] != source?['bookSourceUrl']) {
          throw const FormatException('未找到当前书源');
        }
        if ((book['type'] as int) & 64 != 0) {
          return mangaImage(db, url, row['url'], images[i], current, refresh: refresh);
        }
        return sourceImage(images[i], current);
      }
      final int converter = _style['converter'] ?? 0;
      FilteredChapter filtered = pdf == null
          ? await db.filteredChapter(book, row, page.text, anchors: page.anchors, converter: converter)
          : (text: '', titleOffset: null, effective: [], anchors: page.anchors, prefix: 0,
              onlineSpaces: false, conversion: []);
      if (!mounted || request != _request) return;
      TextRange? range, heading;
      var rawSearch = false;
      if (matches != null) {
        final hit = matches.current;
        final hidden = filtered.titleOffset ?? 0;
        if (hit.heading) {
          if (hidden > 0) {
            final prefix = await ReadingText.create(filtered.text.substring(0, hidden), _style);
            range = matches.locate(prefix);
          }
          if (range == null) heading = matches.locate(ReadingText(hit.title, [], []));
        } else {
          final visible = await ReadingText.fromChapter(filtered, _style);
          range = matches.locate(visible);
          if (range == null && !matches.useReplace && mounted && request == _request) {
            final original = await db.filteredChapter(book, row, page.text,
                anchors: page.anchors, useReplace: false, converter: converter);
            range = matches.locate(await ReadingText.fromChapter(original, _style));
            if (range != null) {
              rawSearch = true;
              filtered = original;
            }
          }
        }
        if (!mounted || request != _request) return;
        if (range == null && heading == null) {
          _matches = _previousSearch = null;
          _message('正文已变更，请重新搜索');
        } else {
          _previousSearch = matches;
          _position = position = range?.start ?? 0;
        }
      }
      final offset = filtered.titleOffset ?? 0;
      // A search hit in the hidden title still needs a visible highlight.
      final display = await _render(filtered, _style, reveal: range != null && position < offset);
      if (!mounted || request != _request) return;
      final previousLayout = speaking && _narration != null ? _layout : null;
      setState(() {
        _images = images;
        _loadImage = image;
        _imagesOnly = filtered.anchors.isNotEmpty && display.text.length == display.images.length;
        _filtered = filtered;
        _imageSizes..clear()..addAll(sizes);
        _figures.clear();
        _rawSearch = rawSearch;
        _headingRange = heading;
        _searchRange = range;
        _display = display;
        _text = display.text;
        _layout = null;
        _loading = false;
      });
      if (previousLayout != null) _paginate(previousLayout, saveOnFrame: false);
      _start();
      _prefetch();
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<ReadingText> _render(FilteredChapter chapter, Map style, {bool reveal = false}) async {
    final display = await ReadingText.fromChapter(chapter, style, reveal: reveal);
    if (display.text.isEmpty && chapter.anchors.isEmpty) return ReadingText(_chapter['title'], [], []);
    return _imageStyle == 'TEXT' ? display.withImages(chapter.anchors) : display;
  }

  Future<void> _pictures() => showPhotos(context, count: _images.length, load: _loadImage);

  Future<void> _pictureAction(int index, Offset point, PhotoState photo) async {
    final request = _request;
    final colors = _dialogColors;
    final items = [
      context.label('show', '显示'), context.label('refresh', '刷新'), context.label('action_save', '保存'),
      context.label('menu', '菜单'), context.label('select_folder', '选择文件夹'),
    ];
    final choice = await showDialog<int>(
      context: context, useSafeArea: false, barrierColor: Colors.transparent,
      builder: (dialog) => ReaderActionCard(
        anchor: point, above: true, items: items, text: Color(colors['text']),
        background: Color(colors['card'] ?? colors['background']), choose: (i) => Navigator.pop(dialog, i),
      ),
    );
    if (choice == null || !mounted || request != _request || !photo.mounted) return;
    try {
      switch (choice) {
        case 0:
          await photo.preview();
        case 1:
          await photo.refresh(() => _loadImage(index, refresh: true));
        case 3:
          _openMenu();
        case 2:
        case 4:
          final save = choice == 2 && _saveImage != null ? _saveImage : await pickExportFolder(context, colors);
          if (!mounted || request != _request || save == null) return;
          _saveImage = save;
          if (choice == 4) return;
          final bytes = await photo.bytes;
          if (!mounted || request != _request) return;
          final mime = lookupMimeType('', headerBytes: bytes);
          final extension = mime == null ? null : extensionFromMime(mime);
          if (mime == null || !mime.startsWith('image/') || extension == null) {
            throw const FormatException('图片格式无法识别');
          }
          await save('FunRead_${_now}_${index + 1}.$extension', bytes, mime);
          _message('保存成功');
      }
    } catch (_) {
      if (!mounted || request != _request) return;
      if (choice == 2) _saveImage = null;
      _message(choice == 1 ? '刷新图片失败' : '保存图片出错，请重新选择文件夹');
    }
  }

  Widget _illustration(int index) {
    final name = _images[index], url = _url;
    final request = _request;
    return PhotoPanel(
      key: ValueKey((url, name, index, request)),
      load: () => _loadImage(index),
      previewOnTap: _style['previewImageByClick'] == true,
      antiAlias: widget.antiAlias,
      onHold: (point, photo) => _pictureAction(index, point, photo),
      label: _pdfPages == null ? '本章插图 ${index + 1} / ${_images.length}' : '第 ${int.parse(name) + 1} 页',
      fill: _imageStyle != 'DEFAULT',
      onSize: _pdfPages != null || _imageStyle == 'TEXT' || _imageStyle == 'SINGLE' ? null : (size) {
        if (!mounted || _request != request || _imageSizes[index] == size) return;
        setState(() {
          _imageSizes[index] = size;
          _layout = null;
        });
      },
    );
  }

  void _publishSpeechProgress() {
    if (!widget.inBookshelf || _checkingProgress || _loading || _text == null) return;
    final request = _request, speech = _speech, offset = _position, url = _url;
    // Stopping from the shelf removes the overlay before disk I/O can
    // complete. Keep only that final upload valid until the next reader.
    final host = _backgrounded && _narration == null ? widget.playback : null;
    final generation = host?._generation;
    bool current() => host != null ? host._generation == generation :
        mounted && !_checkingProgress && request == _request && speech == _speech &&
        url == _url && offset == _position && !_speaking;
    unawaited(pauseReadingProgress(db, url, _writes, current));
  }

  void _endSpeech({bool upload = true}) {
    _speechPanel = false;
    _pendingTimer = null;
    final voice = _narration;
    voice?.close();
    _narration = null;
    _pauseVoice();
    if (voice != null && upload) _publishSpeechProgress();
    if (_backgrounded) widget.playback?._finished(this);
  }

  void _pauseVoice() {
    _speech++;
    _speaking = false;
    _spoken = null;
    _onlineSegment = null;
    _cancelVoice?.call();
    _cancelVoice = null;
    _voice?.stop();
    _tts?.stop().catchError((Object error) {
      _message('朗读停止失败  $error');
      return 0;
    });
  }

  String _speechWarning(String name) =>
      '在线朗读会将本书朗读的文字发送至「$name」配置的语音服务。确认信任此规则和服务？';

  Future<bool> _allowSpeech(Map engine, [BuildContext? settings]) async {
    if (!mounted || !_active || _consent != null) return false;
    if (settings != null) {
      if (!settings.mounted || ModalRoute.isCurrentOf(settings) != true) return false;
      final allowed = await readerDialog<bool>(context: settings, builder: (dialog) => readerAlert(
        _dialogColors, dialog.label('read_aloud', '朗读'), Text(_speechWarning(engine['name'])), [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('使用')),
        ],
      ));
      return allowed == true && mounted && _active && settings.mounted && ModalRoute.isCurrentOf(settings) == true;
    }
    if (ModalRoute.isCurrentOf(context) != true) return false;
    final choice = Completer<bool>();
    setState(() => _consent = (engine['name'].toString(), choice));
    final allowed = await choice.future;
    return allowed && mounted && _active && ModalRoute.isCurrentOf(context) == true;
  }

  Widget _speechConsent(String name, Completer<bool> choice) {
    void finish(bool value) {
      if (choice.isCompleted) return;
      setState(() => _consent = null);
      choice.complete(value);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) finish(false);
      },
      child: Scaffold(
        appBar: AppBar(automaticallyImplyLeading: false, title: Text(context.label('read_aloud', '朗读'))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(_speechWarning(name)),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => finish(false), child: Text(context.label('dialog_cancel', '取消'))),
                  FilledButton(onPressed: () => finish(true), child: const Text('使用')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _restoreSpeech() async {
    if (_voiceReady) return true;
    final String? saved = _bookSpeech ?? _style['ttsEngine'];
    if (saved == null) return true;
    if (int.tryParse(saved) != null) {
      final engine = (await db.speechEngines()).where((row) => '${row['id']}' == saved).firstOrNull;
      if (engine == null) throw const FormatException('已保存的在线语音不存在，请重新选择');
      if (!await _allowSpeech(engine)) return false;
      _engine = engine;
    } else {
      final String package = jsonDecode(saved)['value'];
      if (package.isNotEmpty) {
        final tts = _tts ??= FlutterTts();
        final engines = await tts.getEngines;
        if (engines is! List || !engines.contains(package)) {
          throw const FormatException('找不到已保存的系统语音，请重新选择');
        }
        await tts.setEngine(package);
        _systemPackage = package;
      }
    }
    _voiceReady = true;
    return true;
  }

  Future<void> _chooseEngine([BuildContext? settings]) async {
    final url = _url;
    bool current() => mounted && _active && url == _url &&
        (settings == null || settings.mounted) && ModalRoute.isCurrentOf(settings ?? context) == true;
    try {
      final tts = _tts ??= FlutterTts();
      final voices = <Map>[];
      final packages = <String, String>{};
      try {
        final available = await tts.getVoices;
        if (available is List) {
          voices.addAll(available.whereType<Map>().where((v) => v['name'] is String && v['locale'] is String));
        }
      } on PlatformException {
        // Some Android engines only expose their default voice.
      }
      try {
        final installed = await tts.getEngines;
        if (installed is List) {
          final labels = androidSpeechLabels();
          for (final package in installed.whereType<String>().where((name) => name.isNotEmpty)) {
            packages[package] = labels[package] ?? package;
          }
        }
      } on PlatformException {
        // System default and online engines are still available.
      }
      final engines = await db.speechEngines();
      if (!mounted || !current()) return;
      final saved = speechChoice(_bookSpeech ?? _style['ttsEngine']);
      final id = saved == null ? 'sys:' : int.tryParse(saved) != null ? saved : "sys:${jsonDecode(saved)['value']}";
      final result = await readerDialog<SpeechEngineSelection>(
        context: context,
        builder: (_) => SpeechEnginePicker(
          db: db, colors: _dialogColors, selected: id,
          packages: packages, voices: voices, engines: engines, importRules: widget.onImportSpeech,
          changed: (rows) {
            final active = _engine;
            if (!mounted || active == null || rows.any((row) => row['id'] == active['id'] &&
                row['lastUpdateTime'] == active['lastUpdateTime'])) {
              return;
            }
            // An edit or import invalidates the previous permission to send text.
            setState(() {
              if (_narration != null) _endSpeech();
              _engine = null;
              _voiceReady = false;
            });
          },
        ),
      );
      if (!mounted || result == null || !current()) return;
      final selected = result.value, onlyBook = result.onlyBook;
      final engine = selected is Map ? selected : null;
      if (engine != null) {
        if (settings != null && !settings.mounted) return;
        if (!await _allowSpeech(engine, settings) || !current()) return;
        final rows = await db.speechEngines();
        if (!current()) return;
        if (!rows.any((row) => row['id'] == engine['id'] && row['lastUpdateTime'] == engine['lastUpdateTime'])) {
          throw const FormatException('语音服务已变更，请重新选择');
        }
      }
      if (_narration != null) setState(_endSpeech);
      if (selected is int) {
        final voice = voices[selected];
        final selectedVoice = <String, String>{'name': voice['name'], 'locale': voice['locale']};
        await tts.setVoice(selectedVoice);
        _selectedVoice = selectedVoice;
      } else {
        if (selected is String) {
          await tts.setEngine(selected.isEmpty ? await tts.getDefaultEngine : selected);
          _systemPackage = selected.isEmpty ? null : selected;
          await tts.clearVoice();
          _selectedVoice = null;
        }
        final choice = engine != null ? '${engine['id']}' : jsonEncode({
          'title': result.title, 'value': selected,
        });
        if (onlyBook || _bookSpeech != null) {
          await db.bookSpeech(_book, onlyBook ? choice : null);
          final updated = await db.book(_url);
          if (!mounted || updated == null) return;
          _book = updated;
          _bookSpeech = onlyBook ? choice : null;
        }
        if (!mounted) return;
        if (!onlyBook) {
          _style = {..._style, 'ttsEngine': choice};
          widget.onStyle(_style);
        }
      }
      if (!mounted) return;
      _voiceReady = true;
      setState(() => _engine = engine);
    } catch (error) {
      _message('$error');
    }
  }

  Future<void> _applyRate(bool system, int speed) async {
    final resume = _speaking;
    if (resume) _pauseSpeech();
    final request = _speech;
    bool current() => mounted && request == _speech;
    try {
      final tts = _tts;
      if (system && !_followSystem && tts != null) {
        // Android restores its system rate when the engine is initialized.
        final package = _systemPackage ?? await tts.getDefaultEngine;
        if (!current()) return;
        await tts.setEngine(package);
        if (!current()) return;
        if (_selectedVoice case final voice?) await tts.setVoice(voice);
      }
      if (!current()) return;
      setState(() => _style = {..._style, 'ttsSpeechRate': speed, 'ttsFollowSys': system});
      widget.onStyle(_style);
    } catch (error) {
      if (current()) _message('语速设置失败  $error');
    } finally {
      if (current() && resume && _narration != null) _speak();
    }
  }

  Future<String> _speechEngineName() async {
    final saved = speechChoice(_bookSpeech ?? _style['ttsEngine']);
    String engine = _engine?['name'] ?? _selectedVoice?['name'] ?? '';
    if (engine.isEmpty && saved != null) {
      if (int.tryParse(saved) == null) {
        final choice = jsonDecode(saved);
        engine = choice['title'].isNotEmpty ? choice['title'] : choice['value'];
      } else {
        try {
          final engines = await db.speechEngines();
          engine = engines.where((item) => '${item['id']}' == saved).firstOrNull?['name'] ?? '';
        } catch (error, stack) {
          diagnostics.record('读取朗读引擎', error, stack);
        }
        if (engine.isEmpty) engine = '已保存的语音不可用';
      }
    }
    return engine;
  }

  Future<void> _speechSettings() async {
    var engine = await _speechEngineName();
    if (!mounted) return;
    final saveAudio = widget.saveAudio;
    final colors = _dialogColors;
    final values = <String, bool>{
      if (saveAudio != null) ...{
        'ignoreAudioFocus': db.ignoreAudioFocus,
        'pauseReadAloudWhilePhoneCalls': db.pauseReadAloudWhilePhoneCalls,
        'readAloudWakeLock': db.readAloudWakeLock,
      },
      'mediaButtonPerNext': _style['mediaButtonPerNext'] == true,
      'systemMediaControlCompatibilityChange': _style['systemMediaControlCompatibilityChange'] == true,
      'readAloudByPage': _style['readAloudByPage'] == true,
      'streamReadAloudAudio': _style['streamReadAloudAudio'] == true,
    };
    var saving = false;
    await readerDialog<void>(context: context, builder: (dialog) =>
        StatefulBuilder(builder: (dialog, update) {
      String label(String key, String fallback) => dialog.label(key, fallback);
      Map row(String key, String title, String summary, {bool enabled = true}) => {
        'key': key, 'title': title, 'summary': summary, 'value': values[key], 'enabled': enabled && !saving,
      };
      Future<void> activate(Map item) async {
        if (saving || !mounted) return;
        final String key = item['key'];
        if (key == 'appTtsEngine') {
          update(() => saving = true);
          try {
            await _chooseEngine(dialog);
            if (mounted && dialog.mounted) engine = await _speechEngineName();
          } finally {
            if (dialog.mounted) update(() => saving = false);
          }
          return;
        }
        if (key == 'sysTtsConfig') {
          final failed = label('tip_cannot_jump_setting_page', '无法打开系统 TTS 设置');
          try {
            await openAndroidSpeechSettings();
          } catch (_) {
            _message(failed);
          }
          return;
        }
        final value = !values[key]!;
        if (key == 'mediaButtonPerNext' || key == 'readAloudByPage' || key == 'streamReadAloudAudio' ||
            key == 'systemMediaControlCompatibilityChange') {
          // Only segmentation and streaming require reloading the utterance.
          final restart = _speaking && (key == 'readAloudByPage' || key == 'streamReadAloudAudio');
          if (restart) _pauseSpeech();
          setState(() => _style = {..._style, key: value});
          widget.onStyle(_style);
          if (key == 'systemMediaControlCompatibilityChange') _narration?.systemControls(value);
          update(() => values[key] = value);
          if (restart) _speak();
          return;
        }
        update(() => saving = true);
        try {
          if (key == 'readAloudWakeLock') _narration?.updateLocks(value);
          await saveAudio!(key, value);
          values[key] = value;
        } catch (error) {
          if (key == 'readAloudWakeLock') _narration?.updateLocks(!value);
          _message('设置朗读失败  $error');
        } finally {
          if (dialog.mounted) update(() => saving = false);
        }
      }

      return Center(child: FractionallySizedBox(widthFactor: .9, child: AloudPreferences(
        activate: activate,
        config: {
          ...colors, 'summary': colors['summary'] ?? colors['secondary'] ?? colors['text'],
          'labels': {'title': label('aloud_config', '朗读设置')},
          'items': [
            if (saveAudio != null) ...[
              row('ignoreAudioFocus', label('ignore_audio_focus_title', '忽略音频焦点'),
                  label('ignore_audio_focus_summary', '允许与其他应用同时播放音频')),
              row('pauseReadAloudWhilePhoneCalls', label('pause_read_aloud_while_phone_calls_title', '来电期间暂停朗读'),
                  label('pause_read_aloud_while_phone_calls_summary', '忽略音频焦点时，检测到系统响铃或通话音频模式就暂停朗读。'),
                  enabled: values['ignoreAudioFocus']!),
              row('readAloudWakeLock', label('read_aloud_wake_lock', '朗读服务唤醒锁'),
                  label('read_aloud_wake_lock_summary', '开启朗读时启用唤醒锁')),
            ],
            row('systemMediaControlCompatibilityChange',
                label('system_media_control_compatibility_change', '系统媒体控件兼容性更改'),
                label('system_media_control_compatibility_change_summary', '锁屏不显示系统媒体控件时可以尝试开启')),
            row('mediaButtonPerNext', label('pref_media_button_per_next', '媒体按钮•上一首|下一首'),
                label('pref_media_button_per_next_summary', '上一段|下一段/上一章|下一章')),
            row('readAloudByPage', label('read_aloud_by_page', '按页分段朗读'),
                label('read_aloud_by_page_summary', '及时翻页，翻页时会停顿一下')),
            row('streamReadAloudAudio', label('stream_read_aloud_audio', '流式播放音频'),
                label('stream_read_aloud_audio_summary', '边下边播，仅在线语音有效')),
            row('appTtsEngine', label('speak_engine', '朗读引擎'),
                engine.isEmpty ? label('system_tts', '系统 TTS') : engine),
            if (Platform.isAndroid)
              row('sysTtsConfig', label('sys_tts_config', '系统 TTS 设置'),
                  label('sys_tts_config_summary', '打开系统 TTS 设置界面')),
          ],
        },
      )));
    }));
  }

  void _pauseSpeech() => _narration?.pause();

  Future<void> _skipSpeech(int direction, {bool? byChapter}) async {
    if (!mounted || _loading || _text == null) return;
    final chapters = byChapter ?? _style['mediaButtonPerNext'] == true;
    if (_narration == null) return;
    Iterable<int> paragraphs() => narrationParagraphs(_text!,
        pages: _style['readAloudByPage'] == true && _layout != null ? _starts : const []);
    if (!chapters) {
      final starts = paragraphs().toList();
      final current = _display.rendered(_position);
      final target = starts.lastIndexWhere((start) => start <= current) + direction;
      if (target >= 0 && target < starts.length) {
        _pauseSpeech();
        _position = _display.original(starts[target]);
        await _speak();
        return;
      }
    }
    if (_index + direction < 0) return;
    if (_index + direction >= _chapters.length) {
      setState(_endSpeech);
      return;
    }
    final voice = _narration;
    _pauseSpeech();
    await _load(_index + direction, speaking: true);
    if (!mounted || _narration != voice) return;
    if (_text == null) {
      setState(_endSpeech);
      return;
    }
    if (!chapters && direction < 0) _position = _display.original(paragraphs().lastOrNull ?? 0);
    _speak();
  }

  // The dialog's chapter and contents buttons keep a paused session paused.
  Future<void> _speechChapter(int index, int position) async {
    final voice = _narration;
    if (voice == null) return _loadRow(index, position);
    final resume = _speaking;
    if (resume) _pauseSpeech();
    final request = _speech;
    await _load(index, position: position, speaking: true);
    if (!mounted || _speech != request || _narration != voice) return;
    if (_text == null) return setState(_endSpeech);
    voice.chapter(_book, _chapter);
    if (resume) {
      _speak();
    } else {
      _save();
    }
  }

  void _sleepIn(int minutes) {
    final voice = _narration;
    if (voice == null) {
      setState(() => _pendingTimer = minutes);
    } else {
      voice.timer.set(minutes);
    }
  }

  void _toggleSpeech() {
    if (_speaking && _narration != null) {
      _pauseSpeech();
    } else {
      _speak();
    }
  }

  void _openSpeechPanel() {
    setState(() {
      _menu = _closingMenu = false;
      _speechPanel = true;
    });
  }

  void _closeSpeechPanel() => setState(() {
    _speechPanel = false;
    _pendingTimer = null;
  });

  void _backgroundSpeech() {
    final host = widget.playback;
    if (host == null || !widget.inBookshelf || _narration == null) {
      _closeSpeechPanel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) Navigator.maybePop(context);
      });
      return;
    }
    if (ModalRoute.isCurrentOf(context) != true || !Navigator.canPop(context)) return;
    _backgrounded = true;
    _speechPanel = _active = false;
    _wheel?.cancel();
    _screen(reset: true);
    _stop();
    host._hide(this);
  }

  void _returnToReader() {
    _backgrounded = false;
    _active = !Platform.isAndroid || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_active) {
      _screen();
      _start();
    }
  }

  Widget _speechControls() => NarrationPanel(
    playing: _speaking, minutes: _narration?.timer.minutes ?? _pendingTimer ?? _style['ttsTimer'] ?? 0,
    followSystem: _followSystem, speed: _style['ttsSpeechRate'] ?? 5,
    background: _panelColor, accent: _accent, colors: _dialogColors,
    onToggle: _toggleSpeech, onStop: () => setState(_endSpeech),
    onMenu: () => _openMenu(main: true), onSettings: _speechSettings, onContents: _contents,
    onBackground: _backgroundSpeech, onRate: _applyRate, onTimer: _sleepIn,
    onSaveTimer: (minutes) {
      setState(() => _style = {..._style, 'ttsTimer': minutes});
      widget.onStyle(_style);
    },
    onParagraph: (direction) => _skipSpeech(direction, byChapter: false),
    onChapter: (direction) {
      final next = _index + direction;
      if (!_loading && next >= 0 && next < _chapters.length) _speechChapter(next, 0);
    },
  );

  void _speechProgress(int request, int offset) {
    if (!mounted || request != _speech || _layout == null || _page + 1 >= _starts.length) return;
    // TTSReadAloudService advances only after the range passes the page start.
    if (offset <= _starts[_page + 1]) return;
    setState(() {
      _page = _starts.lastIndexWhere((start) => start < offset);
      _position = _display.original(_starts[_page]);
    });
    _save();
  }

  AudioPlayer _onlinePlayer() {
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    _voiceProgress = player.positionStream.listen((elapsed) {
      final segment = _onlineSegment;
      if (segment == null || !player.playing) return;
      final (request, start, length) = segment;
      final offset = onlineSpeechOffset(length, elapsed, player.duration);
      if (offset != null) _speechProgress(request, start + offset);
    });
    return player;
  }

  Future<void> _speak() async {
    if (_loading || _text == null) return;
    if (_pdfPages != null) return _message('当前 PDF 没有可朗读的文字');
    if (_speaking) {
      setState(_endSpeech);
      return;
    }
    _auto?.cancel();
    _auto = null;
    final request = ++_speech;
    try {
      if (!await _restoreSpeech() || !mounted || request != _speech) return;
      setState(() {
        _speaking = true;
        _matches = null;
        _menu = false;
      });
      final started = _narration == null;
      late final Narration voice;
      voice = _narration ??= Narration(
        library: widget.library,
        onTimer: () {
          if (mounted) setState(() {});
        },
        onPause: () {
          if (!mounted || _narration != voice || !_speaking) return;
          setState(_pauseVoice);
          _publishSpeechProgress();
        },
        play: () {
          if (mounted && _narration == voice && !_speaking) _speak();
        },
        stop: () {
          if (mounted && _narration == voice) setState(_endSpeech);
        },
        skip: _skipSpeech,
        skipChapter: (direction) => _skipSpeech(direction, byChapter: true),
        systemControls: _style['systemMediaControlCompatibilityChange'] == true,
      );
      if (started) {
        final int? minutes = _pendingTimer ?? _style['ttsTimer'];
        _pendingTimer = null;
        if (minutes != null) _sleepIn(minutes);
      }
      await voice.resume(_book, _chapter, systemVoice: _engine == null);
      if (!mounted || request != _speech) return;
      if (started && Platform.isAndroid) voice.cover(widget.cachedCover?.call(_book));
      final engine = _engine;
      final tts = engine == null ? (_tts ??= FlutterTts()) : null;
      await tts?.awaitSpeakCompletion(true);
      while (mounted && request == _speech && _text != null) {
        if (!_followSystem) await tts?.setSpeechRate(_rate / 20);
        if (!mounted || request != _speech || _text == null) return;
        final body = _display.images.isEmpty ? _text! : _text!.replaceAll('\ufffc', ' ');
        final pages = _style['readAloudByPage'] == true && _layout != null ? _starts : const <int>[];
        for (final (start, text) in narrationSegments(body, _display.rendered(_position), pages: pages)) {
          if (!mounted || request != _speech) return;
          setState(() {
            // An engine may split a paragraph into shorter utterances. Android
            // colors the entire visible paragraph, including the lines above.
            final end = body.indexOf('\n', start);
            _spoken = TextRange(start: body.lastIndexOf('\n', start) + 1, end: end < 0 ? body.length : end);
            _position = _display.original(start);
            if (_layout != null) _page = _starts.lastIndexWhere((p) => p <= start).clamp(0, _starts.length - 1);
          });
          _save();
          if (engine == null) {
            // Like Android, skip a failed utterance and continue with the next.
            await speakSystemText(tts!, text, onProgress: (offset) => _speechProgress(request, start + offset));
          } else {
            final streaming = _style['streamReadAloudAudio'] == true ? OnlineSpeechStream(engine, text, _rate) : null;
            void register(void Function() cancel) {
              if (request != _speech) {
                cancel();
              } else {
                _cancelVoice = cancel;
              }
            }
            try {
              if (streaming != null) register(streaming.cancel);
              final audio = streaming ?? AudioSource.uri(Uri.dataFromBytes(
                await onlineSpeech(engine, text, _rate, register), mimeType: engine['contentType'] ?? 'audio/mpeg',
              ));
              if (!mounted || request != _speech) return;
              final player = _voice ??= _onlinePlayer();
              await player.setAudioSource(audio);
              if (!mounted || request != _speech) return;
              _onlineSegment = (request, start, text.length);
              await player.play();
              if (mounted && request == _speech) await player.pause();
              if (streaming?.failure case final error?) throw error;
            } finally {
              streaming?.cancel();
              if (request == _speech) {
                _onlineSegment = null;
                _cancelVoice = null;
              }
            }
          }
        }
        if (!mounted || request != _speech) return;
        if (_index + 1 < _chapters.length) {
          await _load(_index + 1, speaking: true);
          if (mounted && request == _speech && _text != null) voice.chapter(_book, _chapter);
        } else {
          break;
        }
      }
    } catch (error) {
      if (mounted && request == _speech) _message('朗读失败  $error');
    } finally {
      if (mounted && request == _speech && _speaking) setState(_endSpeech);
    }
  }

  Future<void> _replaceRules() async {
    if (widget.onRules == null) return _chapterAction(26);
    final generation = _request;
    await widget.onRules!();
    if (mounted && generation == _request) await _load(_index, position: _position);
  }

  Map? get _colors => context.findAncestorWidgetOfExactType<ReaderTheme>()?.config;
  Map get _dialogColors {
    final scheme = Theme.of(context).colorScheme;
    return _colors ?? {
      'background': scheme.surface.toARGB32(), 'primary': scheme.primary.toARGB32(),
      'accent': _accent.toARGB32(), 'text': scheme.onSurface.toARGB32(),
    };
  }

  Color get _accent => Color(_colors?['accent'] ?? Theme.of(context).primaryColor.toARGB32());

  SliderThemeData get _sliderTheme => SliderTheme.of(context).copyWith(
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, disabledThumbRadius: 4, elevation: 0),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    tickMarkShape: SliderTickMarkShape.noTickMark,
    trackShape: const RectangularSliderTrackShape(),
    trackHeight: 2,
    inactiveTrackColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: .16),
  );

  Widget _brightnessBar() {
    final theme = Theme.of(context);
    final right = _style['brightnessVwPos'] == true;
    final automatic = _style['brightnessAuto'] != false;
    void toggle(String key, bool value) {
      setState(() => _style = {..._style, key: value});
      if (key == 'brightnessAuto') _brightness();
      widget.onStyle(_style);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: SizedBox(width: 44, child: Material(
          borderRadius: BorderRadius.circular(16),
          color: _menuColor.withValues(alpha: .8),
          child: Column(children: [
            IconButton(
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              tooltip: automatic ? '关闭自动亮度' : '开启自动亮度',
              icon: ImageIcon(const AssetImage('assets/navigation/brightness_auto.png'),
                  color: automatic ? _accent : theme.disabledColor),
              onPressed: () => toggle('brightnessAuto', !automatic),
            ),
            Expanded(child: SliderTheme(data: _sliderTheme.copyWith(
              thumbShape: const _BrightnessThumb(),
              disabledThumbColor: theme.colorScheme.onSurface.withValues(alpha: .26),
              disabledActiveTrackColor: theme.colorScheme.onSurface.withValues(alpha: .07),
              disabledInactiveTrackColor: theme.colorScheme.onSurface.withValues(alpha: .07),
            ), child: RotatedBox(quarterTurns: 3, child: StatefulBuilder(
              builder: (_, update) => Slider(
                max: 255, value: (_style[_brightnessKey] ?? 100).toDouble(),
                activeColor: _accent,
                onChanged: automatic ? null : (value) {
                  update(() => _style = {..._style, _brightnessKey: value.round()});
                  _brightness();
                },
                onChangeEnd: (_) => widget.onStyle(_style),
              ),
            )))),
            IconButton(
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              tooltip: right ? '亮度条移到左侧' : '亮度条移到右侧',
              icon: ImageIcon(const AssetImage('assets/navigation/swap_horiz.png'), color: _menuText),
              onPressed: () => toggle('brightnessVwPos', !right),
            ),
          ]),
        ))),
    );
  }

  bool get _followPaper => _style['readBarStyleFollowPage'] == true && _paper['image'] == null;
  Color get _menuText => _followPaper ? Color(_paper['color']) :
      Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xde000000);
  Color get _menuColor => _followPaper ? Color(_paper['background']) : _panelColor;
  Color get _panelColor => Color(_colors?['bottom'] ?? (Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).scaffoldBackgroundColor.toARGB32() : 0xffebeef7));

  Widget _bottomMenu() {
    final text = _menuText;
    Widget icon(String asset, double size) =>
        ImageIcon(AssetImage('assets/navigation/$asset.png'), size: size, color: text);
    Widget floating(String asset, String label, VoidCallback action) => FloatingActionButton.small(
      heroTag: null, tooltip: label, backgroundColor: _menuColor,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const CircleBorder(), elevation: 2, onPressed: action, child: icon(asset, 24),
    );
    Widget entry(String asset, String label, VoidCallback action, {VoidCallback? hold, String? tooltip}) =>
        Expanded(child: Center(child: Tooltip(message: tooltip ?? label, child: InkWell(
          onTap: action, onLongPress: hold,
          child: SizedBox(width: 60, height: 48, child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon(asset, 20),
              const SizedBox(height: 3),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.5, letterSpacing: 0, color: text))),
              const SizedBox(height: 7),
            ],
          )),
        ))));
    Widget chapter(String label, int delta) => Tooltip(message: label, child: TextButton(
      onPressed: _index + delta < 0 || _index + delta >= _chapters.length ? null : () => _load(_index + delta),
      style: TextButton.styleFrom(foregroundColor: text, disabledForegroundColor: text,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: const TextStyle(fontSize: 14, letterSpacing: 0, fontWeight: FontWeight.normal)),
      child: Text(label),
    ));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          floating('search', '搜索正文与离线管理', _search),
          floating('auto_page', _auto == null ? context.label('auto_next_page', '自动翻页') : '停止自动翻页', _automatic),
          floating('find_replace', context.label('replace_rule', '替换规则'), _replaceRules),
          floating(_dark ? 'daytime' : 'brightness', _dark ? '日间模式' : '夜间模式', () {
            setState(() => _dark = !_dark);
            widget.onDark?.call(_dark);
            _screen();
          }),
        ]),
      ),
      Material(color: _menuColor, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
          child: Row(children: [
            chapter(context.label('previous_chapter', '上一章'), -1),
            Expanded(child: SliderTheme(data: _sliderTheme, child: _seekBar())),
            chapter(context.label('next_chapter', '下一章'), 1),
          ]),
        ),
        Row(children: [
          entry('toc', context.label('chapter_list', '目录'), _contents),
          entry('read_aloud', context.label('read_aloud', '朗读'), () {
            if (_speaking && _narration != null) _closeMenu();
            _toggleSpeech();
          }, hold: _openSpeechPanel),
          entry('interface_setting', context.label('interface_setting', '界面'), _settings),
          entry('settings', context.label('setting', '设置'), () => _settings(appearance: false),
              tooltip: context.label('read_config', '阅读设置')),
        ]),
      ])),
    ]);
  }

  Widget _seekBar() {
    final chapter = _style['progressBarBehavior'] == 'chapter';
    final count = chapter ? _chapters.length : _starts.length;
    if (count < 2) return const SizedBox.shrink();
    final current = chapter ? _index : _page;
    final generation = _request;
    final layout = _layout;
    var value = current;
    return StatefulBuilder(
      builder: (context, update) => Slider(
        key: const ValueKey('readingProgress'),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        activeColor: _accent,
        value: value.toDouble(),
        max: count - 1.0,
        divisions: count - 1,
        label: chapter ? _chapters[value]['title'] : '第 ${value + 1} 页',
        semanticFormatterCallback: (v) => '${v.round() + 1} / $count',
        onChanged: (v) => update(() => value = v.round()),
        onChangeEnd: (v) async {
          final target = v.round();
          if (target == current || generation != _request || layout != _layout) return;
          if (!chapter) {
            _turn(target - _page);
            return;
          }
          if (!_confirmedSeek) {
            final yes = await chapterPrompt(context, '章节跳转确认', '确定要跳转章节吗？', context.label('yes', '是'));
            if (!mounted || generation != _request || layout != _layout) return;
            if (yes != true) {
              if (context.mounted) update(() => value = current);
              return;
            }
            _confirmedSeek = true;
          }
          _rememberProgress();
          await _load(target);
        },
      ),
    );
  }

  void _rememberProgress() {
    // 连续跳转时只记住首次跳转前的位置。
    if (_restoreProgress != false) _beforeJump ??= (_index, _position);
  }

  void _closeSearch() {
    if (_rawSearch || _headingRange != null || (_titleOffset ?? 0) > _display.hidden) {
      _load(_index, position: _position);
    } else {
      setState(() => _matches = null);
    }
  }

  Future<void> _back() async {
    if (_speechPanel) return _closeSpeechPanel();
    if (_matches != null || _beforeJump != null) {
      final target = _beforeJump;
      if (target != null) {
        final request = _request;
        final restore = _restoreProgress ?? await chapterPrompt(context, context.label('draw', '提醒'),
            context.label('restore_last_book_process', '是否恢复到跳转前的阅读进度？'), context.label('yes', '是'));
        if (!mounted || request != _request) return;
        _restoreProgress = restore == true;
        setState(() => _beforeJump = null);
        if (restore == true) {
          await _load(target.$1, position: target.$2);
          return;
        }
      }
      if (_matches != null) _closeSearch();
    } else if (_speaking) {
      _pauseSpeech();
      _message(context.label('read_aloud_pause', '朗读暂停'));
    } else if (_auto != null) {
      _automatic();
    }
  }

  int _imageOffset(int page) {
    if (_pdfPages == null) return page;
    if (_inline.isNotEmpty) return _starts[page].clamp(0, _images.length - 1);
    final column = page * (_columns == null ? 1 : 2);
    return _figures[column]?.$1 ?? 0;
  }

  void _turn(int delta) {
    _keepLight();
    if (_text == null || _layout == null) return;
    if (_narration != null) setState(_endSpeech);
    final next = _page + delta;
    if (next < 0 || next >= _starts.length) {
      _load(_index + delta, last: delta < 0);
    } else {
      setState(() {
        _page = next;
        _position = _imagesOnly ? _imageOffset(next) : _display.original(_starts[next]);
        _menu = false;
      });
      _save();
    }
  }

  String get _pageText =>
      _text!.substring(_starts[_page], _page + 1 < _starts.length ? _starts[_page + 1] : _text!.length);

  Future<void> _mark([int? selection, String? quote]) async {
    final chapter = _savedChapter;
    final position = _pdfPages != null ? 0 : _imagesOnly ? _page : _display.original(selection ?? _starts[_page]);
    final text = _pdfPages != null ? chapter['title'] : quote ?? _pageText.replaceAll('\ufffc', ' ').trim();
    await showDialog<void>(
      context: context,
      builder: (_) => BookmarkEditorPanel(
        item: {'chapterName': _chapter['title'], 'content': '', 'bookText': text, 'canDelete': false},
        write: (_, row) => db.bookmark(chapter, position, row['bookText'], row['content']),
      ),
    );
  }

  void _toggleSelectionSpeech() {
    final continuous = _style['contentSelectSpeakMod'] != 1;
    _style = {..._style, 'contentSelectSpeakMod': continuous ? 1 : 0};
    widget.onStyle(_style);
    _message(continuous ? '切换为从选择的地方开始一直朗读' : '切换为朗读选择内容');
  }

  Future<void> _selection(ReaderSelection action, int start, String raw) async {
    final word = raw.trim();
    if (word.isEmpty || _loading) return;
    final request = _request;
    final from = start + raw.indexOf(word);
    try {
      switch (action) {
        case ReaderSelection.replace:
          final pattern = const LineSplitter().convert(word).map((line) => line.trim()).join('\n');
          final scope = [_book['name'], if (_source != null) _book['origin']].join(';');
          final changed = await editReplacement(context, db, null, _dialogColors, pattern: pattern, scope: scope);
          if (changed && mounted && request == _request) await _load(_index, position: _position);
        case ReaderSelection.copy:
          await Clipboard.setData(ClipboardData(text: raw));
        case ReaderSelection.bookmark:
          await _mark(from, word);
        case ReaderSelection.aloud:
          if (_narration != null || _speaking) setState(_endSpeech);
          if (_style['contentSelectSpeakMod'] == 1) {
            _position = _display.original(from);
            await _speak();
          } else {
            _auto?.cancel();
            _auto = null;
            final id = ++_speech;
            final tts = _tts ??= FlutterTts();
            setState(() => _speaking = true);
            try {
              await tts.awaitSpeakCompletion(true);
              for (final part in utterances(word)) {
                if (!mounted || request != _request || id != _speech) return;
                if (!await speakSystemText(tts, part)) throw const FormatException('无法朗读，请检查系统语音引擎');
              }
            } finally {
              if (mounted && id == _speech) setState(_endSpeech);
            }
          }
        case ReaderSelection.dictionary:
          await _dictionary(word);
        case ReaderSelection.search:
          await _search(word);
        case ReaderSelection.browser:
          await searchAndroidText(word);
        case ReaderSelection.share:
          await SharePlus.instance.share(ShareParams(text: raw));
      }
    } catch (error) {
      if (mounted && request == _request) _message('处理所选文字失败  $error');
    }
  }

  Future<void> _search([String query = '']) async {
    if (_pdfPages != null) return _contents();
    if (_narration != null) setState(_endSpeech);
    if (_auto != null) _automatic();
    BookMatches? matches;
    final previous = _previousSearch;
    if (query.isEmpty && previous != null) query = previous.query;
    final result = await Navigator.push<(int, int)>(
      context,
      MaterialPageRoute(
        builder: (_) => OfflineBook(library: db, book: _book, query: query, previous: previous,
            current: _chapter['index'], style: _style, ink: widget.ink, onMatches: (selection) => matches = selection),
      ),
    );
    if (result == null || !mounted) return;
    final index = _chapters.indexWhere((item) => item['index'] == result.$1);
    if (index < 0) {
      _message('所选章节暂不可阅读');
      return;
    }
    final selection = matches;
    if (selection == null) {
      await _load(index, position: result.$2);
      return;
    }
    final visible = selection.visibleIn(_chapters);
    if (visible == null) {
      _message('目录已变更，请重新搜索');
      return;
    }
    _rememberProgress();
    await _load(index, position: result.$2, matches: visible);
  }

  TextRange? _highlight() {
    if (_spoken case final spoken?) {
      final start = _starts[_page];
      final end = _page + 1 < _starts.length ? _starts[_page + 1] : _text!.length;
      if (spoken.end <= start || end <= spoken.start) return null;
      return TextRange(start: spoken.start.clamp(start, end), end: spoken.end.clamp(start, end));
    }
    final range = _searchRange;
    if (_matches == null || range == null) return null;
    return TextRange(start: _display.rendered(range.start), end: _display.rendered(range.end));
  }

  Widget _searchControls(BookMatches matches) {
    void select(int selected) {
      final hit = matches.hits[selected];
      final index = _chapters.indexWhere((row) => row['index'] == hit.chapter && row['url'] == hit.url);
      if (index < 0) return _message('所选章节暂不可阅读');
      _load(index, position: hit.position, matches: matches.select(selected));
    }

    return SafeArea(
      top: false,
      child: Material(
        elevation: 4,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(child: Tooltip(
              message: '搜索结果',
              child: TextButton(
                onPressed: _loading ? null : () => _search(matches.query),
                child: Text(matches.query, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            )),
            Flexible(child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('${matches.selected + 1} / ${matches.hits.length}'),
            )),
            IconButton(
              tooltip: '上一处',
              onPressed: matches.selected > 0 ? () => select(matches.selected - 1) : null,
              icon: const Icon(Icons.keyboard_arrow_up),
            ),
            IconButton(
              tooltip: '下一处',
              onPressed: matches.selected + 1 < matches.hits.length ? () => select(matches.selected + 1) : null,
              icon: const Icon(Icons.keyboard_arrow_down),
            ),
            IconButton(
              tooltip: '关闭搜索',
              onPressed: () {
                _beforeJump = null;
                _closeSearch();
              },
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _contents() async {
    try {
      if (_auto != null) _automatic();
      await _writes;
      if (!mounted) return;
      final jump = await chooseChapter(
        context, db, _book, _pdfPages ?? _chapters, _pdfPages == null ? _index : _savedChapter['index'],
        persistOrder: _chapters.length == _book['totalChapterNum'],
        onReordered: (jump) => _open(resume: true, jump: jump),
        onRule: _txtTools ? _reindex : null,
        splitLong: _splitLong,
        onSplit: _txtTools ? (value) => _reindex(split: value) : null,
        useReplace: _style['tocUiUseReplace'] == true,
        onReplace: (value) {
          _style = {..._style, 'tocUiUseReplace': value};
          widget.onStyle(_style);
        },
        showWords: _style['tocCountWords'] ?? true,
        onWords: (value) {
          _style = {..._style, 'tocCountWords': value};
          widget.onStyle(_style);
        },
      );
      if (!mounted) return;
      if (jump != null) {
        await _speechChapter(jump.$1, jump.$2);
      } else if (_menu) {
        setState(() => _menu = false);
      }
    } catch (error) {
      _message('$error');
    }
  }

  Future<void> _settings({bool appearance = true}) async {
    final previous = _style;
    final previousSize = _font;
    final previousFamily = _fontFamily;
    final request = _request;
    final scheme = Theme.of(context).colorScheme;
    setState(() {
      if (_narration != null) _endSpeech();
      _menu = false;
    });
    int previewId = 0;
    void preview(Map values) async {
      if (!mounted || request != _request) return;
      final id = ++previewId;
      setState(() {
        _style = {...values};
        _font = (values['size'] as num).toDouble();
        _layout = null;
      });
      String? font;
      try {
        font = await readingFont(db.directoryPath, values);
      } on Exception {
        font = systemFamilies[systemTypeface(values)];
      }
      if (!mounted || id != previewId || request != _request || font == _fontFamily) return;
      setState(() {
        _fontFamily = font;
        _layout = null;
      });
    }
    final result = await readerSheet<Map>(
      context,
      SliderTheme(data: _sliderTheme, child: ReadingPanel(
        style: previous, dark: _dark, ink: widget.ink, size: previousSize, appearance: appearance,
        animation: _bookAnimation, preview: preview, root: db.directoryPath,
        colors: {
          'primary': scheme.primary.toARGB32(),
          'secondary': scheme.onSurfaceVariant.toARGB32(),
          ...?_colors, 'dialog': _colors?['background'] ?? scheme.surface.toARGB32(),
          'background': (appearance ? _menuColor : _panelColor).toARGB32(), 'accent': _accent.toARGB32(),
          'text': appearance && _followPaper ? _menuText.toARGB32() : _colors?['text'] ?? scheme.onSurface.toARGB32(),
        },
      )),
      panelColor: appearance ? _menuColor : _panelColor,
    );
    previewId++;
    if (!mounted) return;
    void restore() => setState(() {
      _style = previous;
      _font = previousSize;
      _fontFamily = previousFamily;
      _layout = null;
    });
    if (result == null || request != _request) {
      restore();
      return;
    }
    try {
      final action = result.remove('readerAction');
      final next = readingSettings(result);
      final changed = next['preDownloadNum'] != previous['preDownloadNum'];
      final convert = (next['converter'] ?? 0) != (previous['converter'] ?? 0);
      final display = convert ? _display : await _render(_filtered, next, reveal: _display.hidden == 0);
      final List styles = next['styles'] ?? const [];
      for (final (i, paper) in styles.indexed) {
        final int slot = paper['slot'] ?? i;
        if (paper['image'] == 'custom' && result['paper-$slot'] != null) {
          await savePaper(db.directoryPath, slot, XFile.fromData(result['paper-$slot']));
        }
      }
      final savedFonts = <String>{};
      for (final layout in customFontLayouts(next)) {
        final key = fontKey(layout);
        if (!savedFonts.add(key)) continue;
        if (result[key] case (XFile file, String family)) {
          await saveReaderFont(db.directoryPath, layout, file, family: family);
        }
      }
      final font = await readingFont(db.directoryPath, next);
      if (!mounted || request != _request) return;
      if (_bookAnimation != null && result['resetAnimation'] == true) {
        await db.bookAnimation(_book, null);
        final book = await db.book(_url);
        if (!mounted || request != _request) return;
        _bookAnimation = null;
        if (book != null) _book = book;
      }
      setState(() {
        _style = next;
        _fontFamily = font;
        _font = (result['size'] as num).toDouble();
        _display = display;
        _text = display.text;
        _layout = null;
        _menu = false;
      });
      _screen();
      if (changed && !convert) _prefetch();
      widget.onStyle(next);
      widget.onFontSize(_font);
      if (convert) await _open(resume: true, jump: (_savedChapter['index'], _savedOffset));
      if (!mounted) return;
      if (action is int) _tap(action);
    } catch (e) {
      if (mounted) restore();
      _message('$e');
    }
  }

  int _prefetchId = 0;

  void _prefetch() {
    final id = ++_prefetchId;
    final request = _request;
    unawaited(prefetchChapters(
      db, _book, _source, _chapters, _index, _style['preDownloadNum'] ?? 10,
      () => mounted && _active && id == _prefetchId && request == _request && ModalRoute.isCurrentOf(context) == true,
    ));
  }

  void _automatic() {
    if (_auto != null) {
      _auto!.cancel();
      setState(() => _auto = null);
      return;
    }
    if (_narration != null) _endSpeech();
    setState(() => _menu = false);
    _schedule();
  }

  void _schedule() {
    _auto = Timer(Duration(seconds: _style['seconds'] ?? 10), () {
      if (!mounted) return;
      if (_error != null || (_index == _chapters.length - 1 && _page == _starts.length - 1 && !_loading)) {
        setState(() => _auto = null);
        return;
      }
      if (_active && !_loading && !_menu && !_speechPanel && ModalRoute.of(context)?.isCurrent == true) _turn(1);
      _schedule();
    });
  }

  void _paragraph(int direction) {
    final body = _text!;
    final current = _display.rendered(_position);
    final starts = RegExp(r'[^\r\n]+').allMatches(body).where((m) => m[0]!.trim().isNotEmpty).map((m) => m.start);
    final start = direction > 0
        ? starts.where((n) => n > current).firstOrNull
        : starts.where((n) => n <= current).toList().reversed.skip(1).firstOrNull;
    if (start == null) return;
    final resume = _speaking;
    if (resume) _pauseSpeech();
    setState(() {
      _position = _display.original(start);
      _page = _starts.lastIndexWhere((p) => p <= start);
    });
    _save();
    if (resume) _speak();
  }

  Future<void> _chapterOptions({required bool simulation}) async {
    if (_auto != null) _automatic();
    if (_narration != null) setState(_endSpeech);
    await _writes;
    if (!mounted) return;
    final theme = Theme.of(context);
    final colors = _colors;
    final enabled = _config['readSimulating'] == true;
    final date = _config['startDate'];
    final start = enabled && date is Map && date['year'] is int && date['month'] is int && date['day'] is int
        ? DateTime(date['year'], date['month'], date['day']) : DateTime.now();
    final book = _book;
    final count = _chapters.length;
    final result = await readerDialog<bool>(
      context: context,
      builder: (_) => ChapterOptionsPanel(
        colors: colors ?? {
          'primary': theme.primaryColor.toARGB32(), 'accent': theme.colorScheme.primary.toARGB32(),
          'text': theme.colorScheme.onSurface.toARGB32(), 'background': theme.colorScheme.surface.toARGB32(),
        },
        first: simulation ? (enabled ? _config['startChapter'] ?? 0 : _index) : _index + 1,
        value: simulation ? _config['dailyChapters'] ?? 3 : count,
        enabled: simulation ? enabled : null,
        date: start,
        save: (first, value, active, day) async {
          if (simulation) {
            await db.bookSimulation(book, first, value, active, day);
          } else {
            await downloadChapters(db, book, _chapters, first ?? 1, value ?? count, _message);
          }
        },
      ),
    );
    if (mounted && result == true && simulation) await _open(resume: true);
  }

  Future<void> _updateToc() async {
    if (_auto != null) _automatic();
    if (_narration != null) setState(_endSpeech);
    final request = ++_request;
    setState(() {
      _loading = true;
      _menu = false;
    });
    try {
      await _writes;
      if (!mounted || request != _request) return;
      if (_pdfPages != null) {
        final count = await readPdf(db, _url, (doc) async => doc.pagesCount, openPdf: widget.openPdf);
        if (!mounted || request != _request) return;
        await db.refreshPdf(_book, _savedChapter, count);
      } else if (_book['origin'] == 'loc_book') {
        await db.refreshText(_book, _chapter);
      } else {
        await widget.onUpdateDirectory!(_book);
      }
      if (mounted && request == _request) await _open(resume: true);
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _loading = false);
        _message('更新目录失败  $error');
      }
    }
  }

  Future<void> _bookInfo() async {
    if (_loading || !_menu) return;
    if (_auto != null) _automatic();
    if (_narration != null) _endSpeech();
    _stop();
    _prefetchId++;
    final request = ++_request;
    setState(() => _loading = true);
    try {
      await _writes;
      if (!mounted || request != _request) return;
      await db.progress(_book, _savedChapter, _savedOffset, readerProgressTime(_book));
      if (!mounted || request != _request) return;
      final next = await widget.onInfo!();
      if (!mounted || request != _request) return;
      if (next == null) {
        Navigator.pop(context);
        return;
      }
      _url = next.url;
      await _open(resume: true, jump: next.jump);
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() => _loading = false);
      _start();
      _message('$error');
    }
  }

  bool _sourceBusy = false;

  Future<void> _sourceMenu(BuildContext button) async {
    if (_sourceBusy) return;
    final request = _request;
    final chapter = _chapter;
    final login = (_source?['loginUrl'] ?? '').trim().isNotEmpty;
    final pay = login && chapter['isVip'] == 1 && chapter['isPay'] != 1;
    final box = button.findRenderObject() as RenderBox;
    final purchase = context.label('chapter_pay', '购买');
    final color = Color(_colors?['text'] ?? Theme.of(context).colorScheme.onSurface.toARGB32());
    final action = await readerToolbarMenu<String>(
      context: button, anchor: Offset(MediaQuery.sizeOf(button).width,
          box.localToGlobal(Offset(0, box.size.height + 1 - kMinInteractiveDimension / 2)).dy),
      items: [
        if (login) readerMenuOption(color, 'login', context.label('login', '登录')),
        if (pay) readerMenuOption(color, 'pay', purchase),
        readerMenuOption(color, 'edit', context.label('edit_book_source', '编辑书源')),
        readerMenuOption(color, 'disable', context.label('disable_book_source', '禁用书源')),
      ],
    );
    if (!mounted || action == null || request != _request || _sourceBusy) return;
    _sourceBusy = true;
    try {
      final String id = _book['origin'];
      final row = await db.source(false, id);
      if (!mounted || request != _request) return;
      switch (action) {
        case 'login' || 'edit':
          if (action == 'login') {
            await showSourceLogin(context, row);
          } else {
            await editLibrarySource(context, db, false, row: row);
          }
          if (!mounted || request != _request) return;
          // A renamed source no longer owns this book or its saved chapters.
          final saved = await db.findSource(false, id);
          final updated = saved == null ? null : await db.runtimeSource(saved);
          if (mounted && request == _request) setState(() => _source = updated);
        case 'disable':
          await db.changeSources(false, [row], '禁用');
        case 'pay':
          if (!pay || row['lastUpdateTime'] != _source?['lastUpdateTime']) {
            throw const FormatException('书源已变更，请重新打开');
          }
          final selected = {...chapter};
          final yes = await chapterPrompt(context, purchase, selected['title'], context.label('yes', '是'));
          if (yes != true || !mounted || request != _request) return;
          await _writes;
          if (!mounted || request != _request) return;
          final state = await db.reader('text', _url);
          if (!mounted || request != _request) return;
          final Map? fresh = state['chapter'], source = state['source'];
          if (source == null || source['bookSourceUrl'] != id ||
              source['lastUpdateTime'] != row['lastUpdateTime'] || fresh == null ||
              fresh['index'] != selected['index'] || fresh['url'] != selected['url'] ||
              fresh['title'] != (selected['rawTitle'] ?? selected['title']) ||
              fresh['isVip'] != 1 || fresh['isPay'] == 1) {
            throw const FormatException('书源或章节购买状态已变更，请重新打开');
          }
          final link = await chapterPayment(source, state['book'], fresh);
          if (!mounted || request != _request) return;
          if (link != null) {
            await openWeb(context, db, purchase, link.toString(), source: chapterWebSource(source, link), record: false);
          } else {
            if (widget.onUpdateDirectory != null) await _updateToc();
            if (mounted && _text != null && _chapter['url'] == chapter['url']) await _chapterAction(22);
          }
      }
    } catch (error) {
      _message('$error');
    } finally {
      _sourceBusy = false;
    }
  }

  Widget _chapterButton(String label, String icon, int tap, List<(int, String)> actions) =>
      Builder(builder: (button) => Tooltip(
    message: label,
    triggerMode: TooltipTriggerMode.manual,
    child: InkWell(
      onTap: () => _chapterAction(tap),
      onLongPress: () async {
        final box = button.findRenderObject() as RenderBox;
        final color = _colors == null ? Theme.of(context).colorScheme.onSurface : Color(_colors!['text']);
        final action = await readerToolbarMenu<int>(
          context: button,
          anchor: Offset(MediaQuery.sizeOf(button).width, box.localToGlobal(box.size.center(Offset.zero)).dy),
          items: [for (final (id, title) in actions) readerMenuOption(color, id, title, asset: 'bubble_chart')],
        );
        if (mounted && action != null) await _chapterAction(action);
      },
      child: SizedBox(width: 48, child: Center(child: ImageIcon(AssetImage('assets/navigation/$icon.png')))),
    ),
  ));

  bool get _epub => _book['origin'] == 'loc_book' && _url.endsWith('.epub');
  bool get _replace => _config['useReplaceRule'] ?? defaultBookReplacement(_book, widget.replaceEnableDefault);
  int get _tags => _config['delTag'] is int ? _config['delTag'] : 0;

  Future<int?> _select(String title, List<String> items) =>
      readerChoice(context, title, items, colors: _colors);

  Future<void> _switchBook() async {
    if (_sourceBusy || widget.onBookSource == null) return;
    _sourceBusy = true;
    _prefetchId++;
    final request = _request;
    try {
      await _writes;
      if (!mounted || request != _request) return;
      final current = _text != null && _error == null;
      if (current) await db.progress(_book, _chapter, _position, readerProgressTime(_book));
      if (!mounted || request != _request) return;
      final url = await widget.onBookSource!(current ? {..._book, 'durChapterIndex': _chapter['index'],
          'durChapterTitle': _chapter['rawTitle'] ?? _chapter['title']} : _book);
      if (url == null || !mounted || request != _request) return;
      _url = url;
      await _open(resume: true);
    } catch (error) {
      _message('$error');
    } finally {
      _sourceBusy = false;
    }
  }

  Future<void> _chapterAction(int action) async {
    if (action == 17 && _pdfPages != null) return _message('PDF 图片不能编辑为正文');
    if (_auto != null) _automatic();
    if (_narration != null) setState(_endSpeech);
    final generation = _request;
    final row = _chapter;
    if (action == 23 || action == 36) setState(() => _menu = false);
    try {
      if (action == 36) return await _switchBook();
      if (action == 26) {
        final rules = {for (final rule in await db.replacements()) rule['id']: rule};
        if (!mounted || generation != _request) return;
        final rows = [for (final id in _filtered.effective) if (rules.containsKey(id)) rules[id] as Map];
        final choice = await readerSheet<int>(
          context,
          FractionallySizedBox(
            heightFactor: .75,
            child: EffectiveRulesPanel(
              rows: [
                for (final row in rows) row['name'],
                if ((_style['converter'] ?? 0) != 0) context.label('jf_convert', '简繁转换'),
              ],
              open: (index) => Navigator.pop(context, index),
            ),
          ),
        );
        if (!mounted || generation != _request || choice == null) return;
        if (choice == rows.length) return await _settings();
        final changed = await editReplacement(context, db, rows[choice], _dialogColors);
        if (!changed) return;
      } else if (action == 39) {
        final offset = _titleOffset;
        if (offset == null) {
          _message('未找到可移除的重复标题');
          return;
        }
        await db.keepTitle(row, offset > 0);
        if (mounted && generation == _request) await _load(_index, position: _position);
        return;
      } else if (action == 25) {
        await db.bookReflow(_book, !_reflow);
      } else if (action == 43 || action == 44) {
        await db.bookEpubTag(_book, action == 43 ? 4 : 2);
      } else if (action == 40) {
        const styles = ['DEFAULT', 'FULL', 'TEXT', 'SINGLE'];
        final choice = await _select(context.label('image_style', '图片样式'), styles);
        if (!mounted || generation != _request || choice == null) return;
        await db.bookImageStyle(_book, styles[choice]);
      } else if (action == 24) {
        final choice = await _select(context.label('page_anim', '翻页动画'), [
          context.label('btn_default_s', '默认'), ...animationNames(context),
        ]);
        if (!mounted || generation != _request || choice == null) return;
        await db.bookAnimation(_book, choice == 0 ? null : choice - 1);
      } else if (action == 22 || action == 41 || action == 42) {
        if (_source != null) {
          final scope = switch (action) {
            41 => ChapterRefresh.after,
            42 => ChapterRefresh.all,
            _ => ChapterRefresh.current,
          };
          final index = row['isVolume'] == 1 && scope != ChapterRefresh.current
              ? _chapters.indexWhere((entry) => entry['isVolume'] != 1, scope == ChapterRefresh.all ? 0 : _index)
              : _index;
          if (index < 0) throw const FormatException('没有可刷新的章节');
          _prefetchId++;
          final request = ++_request;
          setState(() => _menu = false);
          await chapterSource(db, _book, _source, _chapters, index, refresh: scope,
              live: () => mounted && request == _request);
          if (!mounted || request != _request) return;
          if (await db.chapterEdit(row) != null) _message('已刷新缓存，保留本章修改');
          if (!mounted || request != _request) return;
        }
        await _load(_index, position: _position);
        return;
      } else if (action == 23) {
        await _writes;
        if (!mounted || generation != _request) return;
        if (_text != null && _error == null) await db.progress(_book, row, _position, readerProgressTime(_book));
        final previous = await db.chapterEdit(row);
        if (!mounted || generation != _request) return;
        final result = await widget.onChapterSource!({..._book, 'durChapterIndex': row['index'],
            'durChapterTitle': row['rawTitle'] ?? row['title']}, row);
        if (result == null || !mounted || generation != _request) return;
        final body = result.content;
        if (body == null) {
          _url = result.url;
          return await _open(resume: true);
        }
        if (_url != result.url) return;
        if (previous != null && previous != body) {
          final colors = _colors;
          final overwrite = await showDialog<bool>(
            context: context,
            builder: (dialog) {
              const message = Text('本章已有本地修改，是否用所选章节覆盖？');
              final actions = [
                TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
                TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
              ];
              return colors == null ? AlertDialog(content: message, actions: actions)
                  : readerAlert(colors, context.label('draw', '提醒'), message, actions);
            },
          );
          if (overwrite != true || !mounted || generation != _request) return;
        }
        await db.editChapter(row, previous, row['rawTitle'] ?? row['title'], body);
      } else if (action == 17 || action == 21) {
        var previous = await db.chapterEdit(row);
        var body = previous ?? (_book['origin'] == 'loc_book'
            ? await db.localChapter(row)
            : await db.cachedText(row));
        if (body == null) throw const FormatException('未找到章节正文');
        if (action == 21) body = String.fromCharCodes(body.runes.toList().reversed);
        final int converter = _style['converter'] ?? 0;
        Future<ReadingText> editorText(String raw) async {
          if (action == 21) return ReadingText(raw, [], []);
          final filtered = await db.filteredChapter(_book, row, raw, converter: converter);
          return ReadingText.fromChapter(filtered, _style);
        }
        final display = await editorText(body);
        if (!mounted || generation != _request) return;
        final colors = _colors;
        final String original = row['rawTitle'] ?? row['title'];
        final editor = ChapterEditorPanel(
          title: original,
          displayTitle: action == 17 ? row['title'] : original,
          formatTitle: action == 21 ? null : (title) async {
            final entry = <String, dynamic>{'title': title};
            await db.displayTitles(_book, [entry], converter: converter);
            return entry['title'];
          },
          body: display,
          offset: _position,
          edited: previous != null,
          saveOnExit: action == 17,
          save: (title, text) => db.editChapter(row, previous, title, text ?? previous),
          reset: () async {
            final raw = _book['origin'] == 'loc_book'
                ? await db.originalChapter(row)
                : (await chapterSource(db, _book, _source, _chapters, _index,
                    refresh: ChapterRefresh.current, live: () => mounted && generation == _request)).text;
            if (raw.trim().isEmpty) throw const FormatException('未找到章节正文');
            final restored = await editorText(raw);
            if (!mounted || generation != _request) throw const FormatException('章节已变更');
            if (previous != null) {
              await db.editChapter(row, previous, original, null);
              previous = null;
            }
            return restored;
          },
        );
        final changed = await showDialog<bool>(
          context: context,
          barrierColor: const Color(0x99000000),
          builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(),
            clipBehavior: Clip.antiAlias,
            child: colors == null ? editor : ReaderTheme(config: colors, child: editor),
          ),
        );
        if (changed != true) return;
      } else if (action == 18) {
        final enabled = _replace;
        await db.bookReplace(_book, !enabled);
        _message(enabled ? '已关闭本书净化' : '已开启本书净化');
      } else {
        return;
      }
      if (mounted && generation == _request) await _open(resume: true, keepMenu: action == 17);
    } catch (error) {
      _message('$error');
    }
  }

  bool get _animateMenu => !widget.ink && !MediaQuery.disableAnimationsOf(context);

  void _openMenu({bool main = false}) {
    if (!main && _narration != null) return _openSpeechPanel();
    setState(() {
      _speechPanel = false;
      _pendingTimer = null;
      _menu = true;
      _closingMenu = false;
    });
    if (!_animateMenu) _menuShown();
  }

  void _menuShown() {
    if (_menu && ModalRoute.isCurrentOf(context) == true) widget.onMenuHelp?.call();
  }

  void _closeMenu() {
    if (!_menu || _closingMenu) return;
    setState(() {
      if (_animateMenu) {
        _closingMenu = true;
      } else {
        _menu = false;
      }
    });
  }

  void _tap(int action) {
    if (_menu) return _closeMenu();
    switch (action) {
      case 0:
        _openMenu();
      case 1:
        _turn(1);
      case 2:
        _turn(-1);
      case 3:
        _load(_index + 1);
      case 4:
        _load(_index - 1);
      case 5:
        _mark();
      case 6:
        _automatic();
      case 7:
        _settings();
      case 8:
        _resize(1);
      case 9:
        _resize(-1);
      case 10:
        _contents();
      case 11:
        _grid();
      case 12:
        _chooseEngine();
      case 13:
        _pauseSpeech();
      case 14:
        _speak();
      case 15:
      case 16:
        _paragraph(action == 15 ? -1 : 1);
      case 17:
      case 18:
        _chapterAction(action);
      case 20:
        _cloudProgress(ProgressDirection.sync);
      case 19:
        _search();
    }
  }

  Future<void> _grid() => readerDialog<void>(
    context: context,
    builder: (_) => Scaffold(
      backgroundColor: Colors.transparent,
      body: TapGridScreen(
        actions: localizedTaps(context),
        colors: _colors,
        cells: _taps,
        save: (values) {
          _taps = values;
          _style = {..._style, 'taps': values};
          widget.onStyle(_style);
        },
      ),
    ),
  );

  bool get _txtTools => widget.onTocRule != null && _book['origin'] == 'loc_book' && _url.endsWith('.txt');

  Future<String?> _charsetDialog() {
    String value = _book['charset'] ?? '';
    const charsets = ['UTF-8', 'GB2312', 'GB18030', 'GBK', 'Unicode', 'UTF-16', 'UTF-16LE', 'ASCII'];
    const button = TextStyle(fontSize: 14, letterSpacing: 0);
    final accent = _accent;
    final colors = _colors;
    return readerDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: colors == null ? null : Color(colors['background']),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(dialog.label('set_charset', '设置编码'),
            style: const TextStyle(fontSize: 20, height: 1.5, letterSpacing: 0)),
        titlePadding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
        actionsPadding: const EdgeInsets.only(right: 12, bottom: 4),
        buttonPadding: EdgeInsets.zero,
        content: SizedBox(width: 432, child: Autocomplete<String>(
          initialValue: TextEditingValue(text: value),
          optionsMaxHeight: 168,
          optionsBuilder: (input) {
            final prefix = input.text.toLowerCase();
            return charsets.where((name) => name.toLowerCase().startsWith(prefix));
          },
          onSelected: (name) => value = name,
          fieldViewBuilder: (_, controller, focus, submit) => TextField(
            controller: controller, focusNode: focus,
            style: const TextStyle(fontSize: 18, height: 22 / 18, letterSpacing: 0),
            cursorColor: accent,
            autocorrect: false,
            decoration: InputDecoration(
              isDense: true, contentPadding: const EdgeInsets.only(top: 9, bottom: 3),
              enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)),
              hintText: 'charset',
            ),
            onChanged: (name) => value = name,
            onSubmitted: (_) => submit(),
          ),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('dialog_cancel', '取消'), style: button)),
          TextButton(onPressed: () => Navigator.pop(dialog, value.trim()),
              child: Text(dialog.label('dialog_confirm', '确定'), style: button)),
        ],
      ),
    );
  }

  Future<void> _reindex({bool charset = false, bool? split}) async {
    final request = _request;
    _auto?.cancel();
    _auto = null;
    _endSpeech();
    String? value;
    if (split == null) {
      value = await (charset ? _charsetDialog() : widget.onTocRule!(_book['tocUrl'] ?? ''));
      if (!mounted || request != _request || value == null || value.isEmpty) return;
    }
    setState(() {
      _menu = false;
      _loading = true;
    });
    try {
      await _writes;
      if (!mounted || request != _request) return;
      if (split != null) {
        await db.splitLongChapter(_chapter, split);
      } else {
        final pages = _pdfPages == null ? null
            : await readPdf(db, _url, (doc) async => doc.pagesCount, openPdf: widget.openPdf);
        if (!mounted || request != _request) return;
        await db.reindexText(_savedChapter, value!, charset: charset, pages: pages);
      }
      if (mounted) await _open(resume: true);
    } catch (error) {
      if (mounted) {
        setState(() => _loading = false);
        _message('$error');
      }
    }
  }

  void _resize(double delta) {
    setState(() => _font = (_font + delta).clamp(5, 50).toDouble());
    widget.onFontSize(_font);
  }

  bool get _customTips => tipSlots.keys.any(_style.containsKey) ||
      paddingKeys.any((key) => !key.startsWith('padding') && _style.containsKey(key)) ||
      const ['headerMode', 'footerMode', 'showHeaderLine', 'showFooterLine'].any(_style.containsKey);

  ({double height, double ascent}) get _fontMetrics {
    final painter = TextPainter(
      text: TextSpan(text: 'M', style: TextStyle(fontFamily: _fontFamily, fontSize: 1024)),
      textDirection: TextDirection.ltr,
    )..layout();
    final metrics = (height: painter.height / 1024, ascent: painter.computeLineMetrics().first.baseline / 1024);
    painter.dispose();
    return metrics;
  }

  TextStyle? get _highlightStyle => _spoken == null ? null : TextStyle(
    color: _accent, decoration: widget.ink ? TextDecoration.underline : null,
  );

  // Use the last visible layout across chapter changes while there is no
  // frame to measure (screen off, or the user is browsing the shelf).
  void _paginate(_ReaderLayout layout, {bool saveOnFrame = true}) {
    final (size, style, scaler, direction, gap, spacing, glyphHeight, density) = layout;
    final width = size.width;
    if (_layout != layout) {
      final initial = _layout == null;
      final active = _figures[_page * (_columns == null ? 1 : 2)]?.$1;
      final separate = _imageStyle == 'SINGLE';
      final images = <int, List<int>>{};
      _inline.clear();
      _figures.clear();
      if (_display.images.isNotEmpty) {
        for (final (index, change) in _display.images.indexed) {
          _inline[change.last - 1] = index;
        }
      } else {
        for (final (index, at) in _anchors.indexed) {
          final pos = _display.rendered(at).clamp(0, _text!.length);
          (images[pos] ??= []).add(index);
        }
      }
      double imageHeight(int index) {
        final pixels = _imageSizes[index];
        if (separate || pixels == null || pixels.isEmpty) return layout.$1.height;
        final natural = pixels.width / density;
        final w = _imageStyle == 'DEFAULT' && natural < width ? natural : width;
        return w * pixels.height / pixels.width;
      }
      _heading = null;
      var headingHeight = 0.0;
      final selectedHeading = _matches == null ? null : _headingRange;
      final String title = selectedHeading == null ? _chapter['title'] : _matches!.current.title;
      final original = _text == title ? title : _filtered.text;
      final inlineTitle = _display.hidden == 0 && (_titleOffset == null
          ? original.startsWith('$title\n') || original.startsWith('$title\r')
          : _titleOffset! > 0);
      if (selectedHeading != null || (!_imagesOnly || separate || _pdfPages != null) && title.isNotEmpty && original != title && !inlineTitle &&
          (_style['titleMode'] != 2 || _chapter['isVolume'] == 1)) {
        final top = (_style['titleTopSpacing'] as int? ?? 2).toDouble();
        final titleSize = _font + (_style['titleSize'] as int? ?? 4);
        final bottom = (_style['titleBottomSpacing'] as int? ?? 4).toDouble() +
            scaler.scale(titleSize) * spacing / 10;
        final span = readingSpan(title, style.copyWith(
          fontWeight: FontWeight.bold,
          fontSize: titleSize,
          decoration: TextDecoration.none,
        ), 0, hit: selectedHeading);
        final painter = TextPainter(text: span, textDirection: direction, textScaler: scaler, maxLines: 2, ellipsis: '…')
          ..layout(maxWidth: width);
        final available = size.height - (separate ? 0 : scaler.scale(_font) * style.height!);
        final single = painter.computeLineMetrics().length == 1;
        final titleHeight = single ? scaler.scale(titleSize) * style.height! : painter.height;
        headingHeight = (titleHeight + top + bottom).clamp(0.0, available < 0 ? 0.0 : available);
        final padding = (headingHeight - titleHeight).clamp(0.0, top);
        painter.dispose();
        if (headingHeight > 0) {
          _heading = SizedBox(
            width: width, height: headingHeight,
            child: Padding(
              padding: EdgeInsets.only(top: padding),
              child: RichText(
                text: single ? readingSpan(title, span.style!.copyWith(
                    height: 1, leadingDistribution: TextLeadingDistribution.even), 0, hit: selectedHeading) : span,
                textScaler: scaler, maxLines: 2, overflow: TextOverflow.ellipsis,
                textAlign: separate || _style['titleMode'] == 1 ? TextAlign.center : TextAlign.left,
              ),
            ),
          );
        }
      }
      _leading = {};
      final offsets = illustratedPages(_inline.isEmpty ? _text! : _text!.replaceAll('\ufffc', '口'),
          layout.$1, style, scaler, direction, images, imageHeight, figures: _figures, single: separate,
          heading: headingHeight, spacing: spacing, glyphHeight: glyphHeight, useZhLayout: _style['useZhLayout'] == true,
          leading: _style['bottomJustify'] == false ? null : _leading);
      _columns = gap == null ? null : offsets;
      _starts = spreadOffsets(offsets, gap != null);
      final renderedOffset = _display.rendered(_position);
      final target = active ?? (_pdfPages != null && _position > 0 ? _position : null);
      final imageColumn = target == null ? null : _figures.entries.where((e) => e.value.$1 == target).firstOrNull?.key;
      if (_lastPage) {
        _page = _starts.length - 1;
      } else if (imageColumn != null) {
        _page = imageColumn ~/ (gap == null ? 1 : 2);
      } else if (_pdfPages != null && _inline.isNotEmpty) {
        _page = _starts.lastIndexWhere((start) => start <= _position).clamp(0, _starts.length - 1);
      } else if (_imagesOnly) {
        _page = _position.clamp(0, _starts.length - 1);
      } else if (_position == 0 && _matches == null) {
        _page = 0;
      } else {
        _page = _starts.lastIndexWhere((start) => start <= renderedOffset).clamp(0, _starts.length - 1);
      }
      if (_imagesOnly) {
        _position = _imageOffset(_page);
      } else if (_lastPage || _position > _display.original(_text!.length)) {
        _position = _display.original(_starts[_page]);
      }
      _lastPage = false;
      _layout = layout;
      if (initial && saveOnFrame) {
        final request = _request;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && request == _request) _save();
        });
      }
    }
  }

  Widget _pageView(BuildContext context, BoxConstraints outer) {
    final insets = readerInsets(_style, outer.biggest, _customTips, density: MediaQuery.devicePixelRatioOf(context),
        scaler: MediaQuery.textScalerOf(context));
    final constraints = outer.deflate(insets);
    final metrics = _fontMetrics;
    final ratio = metrics.height;
    // TextChapterLayout keeps fractional font metrics until the line is positioned.
    final spacing = (_style['paragraphSpacing'] as int? ?? 0) * ratio;
    final scaler = MediaQuery.textScalerOf(context);
    final glyphHeight = scaler.scale(_font) * ratio;
    final lines = _style['lines'] as int?;
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: Color(_paper['color']),
      fontSize: _font,
      decoration: _style['underline'] == true ? TextDecoration.underline : TextDecoration.none,
      fontFamily: _fontFamily,
      fontWeight: [FontWeight.normal, FontWeight.w600, FontWeight.w300][_style['weight'] ?? 0],
      // Android multiplies the font metrics height, Flutter multiplies the em size.
      height: lines == null ? 1.6 : lines.clamp(1, 25) / 10 * ratio,
      letterSpacing: letterSpacingEm(_style, _font) * scaler.scale(_font),
    );
    final direction = Directionality.of(context);
    final int animation = _bookAnimation == null ? _style['animation'] ?? 0 : androidAnimations[_bookAnimation!];
    final gap = columnGap({..._style, 'animation': animation}, constraints.biggest, MediaQuery.sizeOf(context).shortestSide >= 600);
    final width = gap == null ? constraints.maxWidth : (constraints.maxWidth - gap) / 2;
    _paginate((Size(width, constraints.maxHeight), style, scaler, direction, gap, spacing, glyphHeight,
        MediaQuery.devicePixelRatioOf(context)));
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        Padding(padding: insets, child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: _chapter['title'],
            value: '${_page + 1} / ${_starts.length}',
            increasedValue: _page + 1 < _starts.length ? '${_page + 2} / ${_starts.length}' : context.label('next_chapter', '下一章'),
            decreasedValue: _page > 0 ? '$_page / ${_starts.length}' : context.label('previous_chapter', '上一章'),
            onIncrease: _page + 1 < _starts.length || _index + 1 < _chapters.length ? () => _turn(1) : null,
            onDecrease: _page > 0 || _index > 0 ? () => _turn(-1) : null,
            child: ReadingPages(
              key: ValueKey((_index, _layout, animation)),
              text: _text!,
              highlight: _highlight(),
              highlightStyle: _highlightStyle,
              spacing: spacing,
              starts: _starts,
              selectText: _style['selectText'] != false,
              noAnimScrollPage: _style['noAnimScrollPage'] == true,
              optimizeRender: _style['optimizeRender'] == true,
              columns: _columns,
              leading: _leading, columnWidth: width, fontHeight: ratio, fontAscent: metrics.ascent,
              heading: _heading,
              inlineAt: _inline.isEmpty ? null : (at) {
                final index = _inline[at];
                return index == null ? null : _illustration(index);
              },
              illustration: _figures.isEmpty ? null : (column) {
                final figure = _figures[column];
                return figure == null ? null : SizedBox(width: width, height: figure.$2, child: _illustration(figure.$1));
              },
              gap: gap ?? 0,
              align: _style['justify'] == false ? TextAlign.start : TextAlign.justify,
              page: _page,
              mode: animation,
              style: style,
              paper: Color(_paper['background']),
              accent: _accent,
              onSelection: _selection,
              onSelectionHold: _toggleSelectionSpeech,
              expandTextMenu: _style['expandTextMenu'] == true,
              useZhLayout: _style['useZhLayout'] == true,
              onTap: (point) => _tap(
                tapAction(point.dx, point.dy, constraints.maxWidth, constraints.maxHeight, _taps, _speaking),
              ),
              onPage: (page) {
                if (page != _page) _turn(page - _page);
              },
            ),
        )),
        if (_customTips)
          Positioned.fill(child: ReadingTips(
            key: ObjectKey(_style),
            style: _style, book: _book['name'], chapter: _chapter['title'], fontFamily: _fontFamily,
            labels: pageTips(_index, _chapters.length, _page, _starts.length),
            color: Color(_paper['color']), statusHidden: _style['hideStatusBar'] == true && !_menu,
          ))
        else if (_style['tips'] != 2)
          Positioned(
            bottom: insets.bottom - 24,
            right: insets.right,
            child: ExcludeSemantics(
              child: Text('${_page + 1} / ${_starts.length}', style: TextStyle(color: Color(_paper['color']))),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_backgrounded) return const SizedBox.shrink();
    final consent = _consent;
    if (consent != null) return _speechConsent(consent.$1, consent.$2);
    if (_loading || _error != null || _text == null) {
      return Scaffold(
        appBar: AppBar(title: Text(context.label('reading', '阅读'))),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    if (_chapters.isEmpty && _config['readSimulating'] == true)
                      TextButton(onPressed: () => _chapterOptions(simulation: true),
                          child: Text(context.label('simulated_reading', '模拟追读'))),
                    TextButton(
                      onPressed: _chapters.isEmpty
                          ? _open
                          : () => _load(_index, position: _position, last: _lastPage, matches: _matches),
                      child: const Text('重试'),
                    ),
                    if (widget.onBookSource != null && _book['origin'] != 'loc_book')
                      TextButton(onPressed: _switchBook, child: Text(context.label('change_origin', '换源'))),
                    if (_source case final Map source)
                      TextButton(
                        onPressed: () async {
                          try {
                            await showSourceLogin(context, source);
                          } catch (error) {
                            _message('$error');
                          }
                        },
                        child: const Text('登录书源'),
                      ),
                    if (_chapters.isNotEmpty) TextButton(onPressed: _contents, child: Text(context.label('chapter_list', '目录'))),
                  ],
                ),
        ),
      );
    }
    if (_active) _bars(!_menu);
    final keepCutouts = _menu || _style['readBodyToLh'] == false || _style['paddingDisplayCutouts'] == true;
    final barColor = _followPaper ? _menuColor : Theme.of(context).primaryColor;
    final addition = !_menu || _style['showReadTitleAddition'] == false ? null : chapterBar(context, db, _book, _chapter, _source,
      external: _style['readUrlInBrowser'] == true,
      onBrowser: (value) {
        setState(() => _style = {..._style, 'readUrlInBrowser': value});
        widget.onStyle(_style);
      },
      onSource: _sourceMenu, paperText: _followPaper ? _menuText : null,
    );
    final barHeight = kToolbarHeight + (addition?.preferredSize.height ?? 0);
    final repeat = _style['keyPageOnLongPress'] == true;
    // First open can push the tap grid before the page's first focus request.
    final current = ModalRoute.isCurrentOf(context) == true;
    return CallbackShortcuts(
      bindings: !current || _menu || _speechPanel ? const {} : {
        for (final (key, delta) in [
          if (_style['volume'] != false && (!_speaking || _style['volumeKeyPageOnPlay'] == true)) ...[
            (LogicalKeyboardKey.audioVolumeUp, -1),
            (LogicalKeyboardKey.audioVolumeDown, 1),
          ],
          (LogicalKeyboardKey.arrowLeft, -1),
          (LogicalKeyboardKey.arrowRight, 1),
          (LogicalKeyboardKey.pageUp, -1),
          (LogicalKeyboardKey.pageDown, 1),
          (LogicalKeyboardKey.space, 1),
          for (final code in pageKeyCodes(_style['nextKeyCodes'])) (kAndroidToLogicalKey[code]!, 1),
          for (final code in pageKeyCodes(_style['prevKeyCodes'])) (kAndroidToLogicalKey[code]!, -1),
        ])
          SingleActivator(key, includeRepeats: repeat): () => _turn(delta),
      },
      child: Focus(
        autofocus: current,
        onFocusChange: focusReaderWindow,
        child: PopScope(
          canPop: !_speechPanel && _matches == null && _beforeJump == null && !_speaking && _auto == null &&
              (_menu || _style['disableReturnKey'] != true),
          onPopInvokedWithResult: (done, _) {
            if (!done) _back();
          },
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: _menu ? _menuColor : Color(_paper['background']),
            bottomNavigationBar: _matches == null ? null : _searchControls(_matches!),
            body: AnnotatedRegion<SystemUiOverlayStyle>(
              value: (_menu ? ThemeData.estimateBrightnessForColor(barColor) == Brightness.light
                  : _paper['darkStatusIcon'] ?? ThemeData.estimateBrightnessForColor(Color(_paper['background'])) == Brightness.light)
                  ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
              child: DecoratedBox(
                decoration: BoxDecoration(border: _menu && MediaQuery.paddingOf(context).top > 0
                    ? Border(top: BorderSide(color: barColor, width: MediaQuery.paddingOf(context).top))
                    : null),
                child: SafeArea(left: keepCutouts, right: keepCutouts,
                  top: keepCutouts || _style['hideStatusBar'] != true,
                  bottom: keepCutouts || _style['hideNavigationBar'] != true, child: Stack(
                children: [
                  if (_menu) Positioned.fill(child: ColoredBox(color: Color(_paper['background']))),
                  if (_paper['image'] != null)
                    Positioned.fill(
                      child: Image(image: readingBackground(db.directoryPath, _style, _dark),
                          fit: BoxFit.fill, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          opacity: AlwaysStoppedAnimation<double>((_style['bgAlpha'] ?? 100) / 100)),
                    ),
                  Positioned.fill(
                    child: ExcludeSemantics(excluding: _menu || _speechPanel, child: Listener(
                      onPointerDown: (_) => _keepLight(),
                      onPointerSignal: (event) {
                        if (event is! PointerScrollEvent || _menu || _speechPanel || _style['mouseWheelPage'] == false) return;
                        if (event.scrollDelta.dy == 0) return;
                        final generation = _request;
                        _wheel?.cancel();
                        _wheel = Timer(const Duration(milliseconds: 200), () {
                          if (generation == _request && !_menu && !_speechPanel && ModalRoute.isCurrentOf(context) == true) {
                            _turn(event.scrollDelta.dy.sign.toInt());
                          }
                        });
                      },
                      child: (_style['pageTouchSlop'] ?? 0) == 0
                          ? LayoutBuilder(builder: _pageView)
                          : MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                gestureSettings: DeviceGestureSettings(
                                  touchSlop: _style['pageTouchSlop'] / MediaQuery.devicePixelRatioOf(context),
                                ),
                              ),
                              child: LayoutBuilder(builder: _pageView),
                            ),
                    )),
                  ),
                  if (!_customTips && (_style['tips'] ?? 0) == 0)
                    Positioned(
                      left: 20,
                      right: 20,
                      top: 8,
                      child: ExcludeSemantics(
                        child: Text(
                          _chapter['title'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Color(_paper['color'])),
                        ),
                      ),
                    ),
                  if (!_menu && _images.isNotEmpty && _anchors.isEmpty)
                    Align(
                      alignment: _imagesOnly ? Alignment.center : Alignment.bottomCenter,
                      child: FilledButton.tonalIcon(
                        onPressed: _pictures,
                        icon: const Icon(Icons.collections_outlined),
                        label: Text('本章插图 (${_images.length})'),
                      ),
                    ),
                  if (_speechPanel) ...[
                    Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _closeSpeechPanel)),
                    Align(alignment: Alignment.bottomCenter, child: _speechControls()),
                  ],
                  if (_menu) Positioned.fill(child: LayoutBuilder(builder: (_, bounds) => readerMenuTransition(
                    closing: _closingMenu, animate: _animateMenu,
                    content: context.label('content', '内容'), dismiss: _closeMenu,
                    onEnd: _closingMenu ? () => setState(() => _menu = _closingMenu = false)
                        : _animateMenu ? _menuShown : null,
                    top: SizedBox(
                      height: barHeight,
                      child: AppBar(
                        primary: false,
                        backgroundColor: _followPaper ? barColor : null,
                        foregroundColor: _followPaper ? _menuText : null,
                        iconTheme: _followPaper ? IconThemeData(color: _menuText) : null,
                        titleSpacing: 0,
                        title: InkWell(onTap: widget.onInfo == null ? null : _bookInfo, child: Container(
                          height: kToolbarHeight, alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(left: 16),
                          child: Text(_book['name'], maxLines: 1, overflow: TextOverflow.ellipsis))),
                        bottom: addition,
                        leading: BackButton(color: _followPaper ? _menuText
                            : Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7),
                            onPressed: () => Navigator.pop(context)),
                        actions: [
                          if (_narration != null)
                            PopupMenuButton<int>(
                              tooltip: '定时停止朗读',
                              icon: Icon(_narration!.timer.minutes == 0 ? Icons.bedtime_outlined : Icons.bedtime),
                              onSelected: _sleepIn,
                              itemBuilder: (_) => [
                                if (_narration!.timer.minutes > 0)
                                  PopupMenuItem(enabled: false, child: Text('剩余 ${_narration!.timer.minutes} 分钟')),
                                for (final n in [0, 5, 10, 15, 20, 30, 60, 90, 120, 180])
                                  PopupMenuItem(value: n, child: Text(n == 0 ? '取消定时' : '$n 分钟')),
                              ],
                            ),
                          if (_txtTools)
                            IconButton(
                              tooltip: context.label('txt_toc_rule', 'TXT 目录规则'),
                              icon: const ImageIcon(AssetImage('assets/navigation/exchange.png')),
                              onPressed: _reindex,
                            ),
                          if (_book['origin'] == 'loc_book')
                            IconButton(
                              tooltip: context.label('set_charset', '设置编码'),
                              icon: const ImageIcon(AssetImage('assets/navigation/translate.png')),
                              onPressed: () => _reindex(charset: true),
                            )
                          else ...[
                            if (widget.onBookSource != null || widget.onChapterSource != null && _chapter['isVolume'] != 1)
                              _chapterButton(context.label('change_origin', '换源'), 'exchange',
                                  widget.onBookSource == null ? 23 : 36, [
                                if (widget.onChapterSource != null && _chapter['isVolume'] != 1)
                                  (23, context.label('chapter_change_source', '单章换源')),
                                if (widget.onBookSource != null)
                                  (36, context.label('book_change_source', '整书换源')),
                              ]),
                            _chapterButton(context.label('refresh', '刷新'), 'refresh_black_24dp', 22, [
                              (22, context.label('menu_refresh_dur', '刷新当前章节')),
                              (41, context.label('menu_refresh_after', '刷新之后章节')),
                              (42, context.label('menu_refresh_all', '刷新全部章节')),
                            ]),
                            IconButton(
                              tooltip: context.label('offline_cache', '离线缓存'),
                              icon: const ImageIcon(AssetImage('assets/navigation/download_line.png')),
                              onPressed: () => _chapterOptions(simulation: false),
                            ),
                          ],
                          SizedBox(width: 40, child: Padding(padding: const EdgeInsets.only(right: 4), child: readerMenuButton<int>(
                            tooltip: '章节操作',
                            icon: Icon(Icons.more_vert, color: _followPaper ? _menuText
                                : Theme.of(context).appBarTheme.foregroundColor?.withValues(alpha: .7)),
                            onSelected: (action) {
                              switch (action) {
                                case 45: _cloudProgress(ProgressDirection.pull);
                                case 46: _cloudProgress(ProgressDirection.overwrite);
                                case 27: _chapterOptions(simulation: true);
                                case 28: _updateToc();
                                case 29: _mark();
                                case 33: _pictures();
                                case 37: Navigator.push<void>(context, MaterialPageRoute(
                                  builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
                                ));
                                case 38: widget.onHelp?.call();
                                default: _chapterAction(action);
                              }
                            },
                            itemBuilder: (_) {
                              final color = Color(_colors?['text'] ?? Theme.of(context).colorScheme.onSurface.toARGB32());
                              PopupMenuItem<int> option(int id, String key, String label, {bool? checked}) =>
                                  readerMenuOption(color, id, context.label(key, label), checked: checked);
                              return [
                                option(29, 'bookmark_add', '添加书签'),
                                if (_pdfPages == null) option(17, 'edit_content', '编辑内容'),
                                option(24, 'book_page_anim', '翻页动画（本书）'),
                                if (_showCloudProgress && widget.inBookshelf) ...[
                                  option(45, 'get_book_progress', '拉取云端进度'),
                                  option(46, 'cover_book_progress', '覆盖云端进度'),
                                ],
                                if (_book['origin'] != 'loc_book' && _chapter['isVolume'] != 1)
                                  option(21, 'reverse_content', '反转本章正文'),
                                option(27, 'simulated_reading', '模拟追读'),
                                option(18, 'replace_rule_title', '替换净化', checked: _replace),
                                option(39, 'same_title_removed', '移除重复标题', checked: (_titleOffset ?? 0) > 0),
                                option(25, 're_segment', '重新分段', checked: _reflow),
                                if (_epub) ...[
                                  option(43, 'del_ruby_tag', '删除ruby标签', checked: _tags & 4 != 0),
                                  option(44, 'del_h_tag', '删除h标签', checked: _tags & 2 != 0),
                                ],
                                option(40, 'image_style', '图片样式'),
                                if (_book['origin'] == 'loc_book' ? _pdfPages != null || canRefreshLocalToc(_url) : widget.onUpdateDirectory != null)
                                  option(28, 'update_toc', '更新目录'),
                                option(26, 'effective_replaces', '起效的替换'),
                                option(37, 'log', '日志'),
                                if (widget.onHelp != null) option(38, 'help', '帮助'),
                                if (_images.isNotEmpty) option(33, '', '本章插图'),
                              ];
                            },
                          ))),
                        ],
                      ),
                    ),
                    middle: _style['showBrightnessView'] != false && bounds.maxHeight >= barHeight + 342
                        ? _brightnessBar() : null,
                    bottom: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: (bounds.maxHeight - barHeight).clamp(0, bounds.maxHeight)),
                      child: SingleChildScrollView(child: _bottomMenu()),
                    ),
                  ))),
                ],
                )),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Android's disabled seek bar uses a small hollow grip while auto-brightness is on.
class _BrightnessThumb extends RoundSliderThumbShape {
  const _BrightnessThumb() : super(enabledThumbRadius: 6, disabledThumbRadius: 4, elevation: 0);

  @override
  void paint(PaintingContext context, Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    if (enableAnimation.value == 0) {
      context.canvas.drawCircle(center, 3, Paint()
        ..color = sliderTheme.disabledThumbColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
      return;
    }
    super.paint(context, center,
        activationAnimation: activationAnimation, enableAnimation: enableAnimation, isDiscrete: isDiscrete,
        labelPainter: labelPainter, parentBox: parentBox, sliderTheme: sliderTheme, textDirection: textDirection,
        value: value, textScaleFactor: textScaleFactor, sizeWithOverflow: sizeWithOverflow);
  }
}
