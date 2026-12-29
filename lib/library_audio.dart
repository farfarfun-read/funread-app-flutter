import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'api.dart';
import 'app_labels.dart';
import 'audio.dart';
import 'library_offline.dart';
import 'library_contents.dart';
import 'source_reader.dart';

Future<_Player>? _service;

Future<_Player> _audio() async {
  final start = _service ??= AudioService.init(
    builder: _Player.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.farfarfun.funread.audio',
      androidNotificationChannelName: '有声书',
      androidNotificationIcon: 'mipmap/ic_launcher',
    ),
  );
  try {
    return await start;
  } catch (_) {
    if (identical(start, _service)) _service = null;
    rethrow;
  }
}

class Narration {
  Narration({required this.onPause, required this.play, required this.stop, required this.skip});
  final VoidCallback onPause, play, stop;
  bool _resumeOnGain = false;
  final ValueChanged<int> skip;
  _Player? _owner;
  bool _closed = false;
  int _request = 0;
  bool playing = false;
  StreamSubscription<void>? _noisy;
  StreamSubscription<AudioInterruptionEvent>? _focus;
  AudioSession? _session;
  Future<void> start() async {
    final owner = await _audio();
    if (_closed) return;
    final generation = await owner._reset();
    if (_closed) return;
    if (generation != owner._generation) throw const FormatException('播放内容已切换');
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech().copyWith(androidWillPauseWhenDucked: false));
    if (_closed) return;
    if (generation != owner._generation) throw const FormatException('播放内容已切换');
    _session = session;
    _noisy = session.becomingNoisyEventStream.listen((_) => pause());
    _focus = session.interruptionEventStream.listen((event) => interrupt(event.begin, event.type));
    _owner = owner;
    owner.narration = this;
  }

  void interrupt(bool begin, AudioInterruptionType type) {
    if (_closed || type == AudioInterruptionType.duck) return;
    if (type == AudioInterruptionType.unknown) {
      pause();
    } else if (begin) {
      if (playing) pause(transient: true);
    } else if (_resumeOnGain) {
      _resumeOnGain = false;
      play();
    }
  }

  Future<void> resume() async {
    _resumeOnGain = false;
    final request = ++_request;
    if (_owner == null) await start();
    if (_closed || request != _request) return;
    if (!await _session!.setActive(true)) throw const FormatException('暂时无法获取音频焦点');
    if (_closed || request != _request) return;
    playing = true;
    _owner?._notify();
  }

  void chapter(Map book, Map chapter) {
    _owner?.mediaItem.add(
      MediaItem(id: chapter['url'], title: chapter['title'], album: book['name'], artist: book['author']),
    );
  }

  void pause({bool transient = false}) {
    if (_closed) return;
    _request++;
    _resumeOnGain = transient && playing;
    playing = false;
    onPause();
    _owner?._notify();
    if (!_resumeOnGain) _session?.setActive(false);
  }

  void close() {
    _closed = true;
    _noisy?.cancel();
    _focus?.cancel();
    final owner = _owner;
    _owner = null;
    if (owner == null || owner.narration != this) return;
    owner.narration = null;
    _session?.setActive(false);
    owner.mediaItem.add(null);
    owner.playbackState.add(PlaybackState(processingState: AudioProcessingState.idle, playing: false));
  }
}

({List<Map> chapters, int index, int offset}) audioQueue(List<Map> rows, Map state, int? position) {
  if (rows.isEmpty) throw const FormatException('音频目录为空');
  final chapters = rows.where((row) => row['isVolume'] != 1).toList();
  if (chapters.isEmpty) throw const FormatException('当前目录没有音频章节');
  final first = chapters.indexWhere((row) => row['index'] >= state['index']);
  final index = first < 0 ? chapters.length - 1 : first;
  final chapter = chapters[index];
  final selected = chapter['index'] == state['index'];
  if (selected && state['chapter']?['url'] != chapter['url']) throw const FormatException('音频章节已变更');
  final resume = chapter['index'] == state['book']['durChapterIndex'];
  final int offset = selected ? position ?? (resume ? state['position'] : 0) : 0;
  return (chapters: chapters, index: index, offset: max(0, offset));
}

// A directory can also be opened from book details while audio plays in the background.
Future<int> reverseAudioToc(Library db, Map book, int index, String key, bool reversed) async {
  final handler = await _service;
  if (handler == null || handler._db != db || handler.book?['bookUrl'] != book['bookUrl']) {
    return db.reverseToc(book, index, key, reversed);
  }
  final playing = handler.book!;
  final config = jsonDecode(playing['readConfig'] ?? '{}');
  handler._reordering = true;
  try {
    await handler._writing;
    final count = await db.reverseToc(book, index, key, reversed);
    if (handler.book == playing) {
      handler.chapters = [
        for (final row in handler.chapters.reversed) {...row, 'index': count - 1 - (row['index'] as int)},
      ];
      handler.index = handler.chapters.length - 1 - handler.index;
      handler._cache = {for (final entry in handler._cache.entries) count - 1 - entry.key: entry.value};
      handler.book = {...playing, 'readConfig': jsonEncode({if (config is Map) ...config, 'reverseToc': reversed})};
      handler._notify();
    }
    return count;
  } finally {
    handler._reordering = false;
    handler._save();
  }
}

class _Player extends BaseAudioHandler {
  Narration? narration;
  final player = AudioPlayer();
  final changes = ValueNotifier<int>(0);
  final _random = Random();
  Library? _db;
  Map<int, MediaFiles> _cache = {};
  Map? book, source;
  List<Map> chapters = [];
  int index = 0, mode = 0, track = 0;
  int _generation = 0;
  int _lastSave = -1;
  Future<void> _writing = Future.value();
  bool loading = false, _reordering = false;
  String? error, link;
  Timer? _sleep;
  DateTime? _until;
  int get minutes =>
      _until == null ? 0 : ((_until!.difference(DateTime.now()).inSeconds + 59) ~/ 60).clamp(0, 180);
  int get position => player.position.inMilliseconds;
  int get duration => player.duration?.inMilliseconds ?? 0;
  bool get _ready => book != null && chapters.isNotEmpty && link != null && !loading && error == null;
  Map get chapter => chapters[index];

  _Player() {
    player.playerStateStream.listen((state) {
      _notify();
      if (_ready && state.playing && state.processingState == ProcessingState.completed) {
        final next = audioSequence(mode, index, chapters.length, _random.nextInt(chapters.length)).last;
        if (next < 0) {
          pause();
        } else {
          select(next);
        }
      }
    });
    player.positionStream.listen((offset) {
      if (!_ready) return;
      if (player.playing && (offset.inSeconds - _lastSave).abs() >= 5) _save();
      changes.value++;
    });
    player.playbackEventStream.listen(
      (_) => _notify(),
      onError: (Object e) {
        error = '$e';
        _notify();
      },
    );
  }

  void _notify() {
    final speech = narration;
    if (speech != null) {
      playbackState.add(
        PlaybackState(
          controls: [
            MediaControl.skipToPrevious,
            speech.playing ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
            MediaControl.stop,
          ],
          androidCompactActionIndices: const [0, 1, 2],
          playing: speech.playing,
          processingState: AudioProcessingState.ready,
        ),
      );
      return;
    }
    final state = loading
        ? AudioProcessingState.loading
        : switch (player.processingState) {
            ProcessingState.idle => AudioProcessingState.idle,
            ProcessingState.loading => AudioProcessingState.loading,
            ProcessingState.buffering => AudioProcessingState.buffering,
            ProcessingState.ready => AudioProcessingState.ready,
            ProcessingState.completed => AudioProcessingState.completed,
          };
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        playing: player.playing,
        processingState: state,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
    changes.value++;
  }

  Future<void> open(Library db, String url, int? requested, int? position) async {
    narration?.stop();
    if (_ready && _db == db && book!['bookUrl'] == url && requested == null) return;
    final generation = await _reset();
    if (generation != _generation) return;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    final state = await openReader(db, 'audio', url, active: requested);
    final rows = await db.directory(url);
    if (generation != _generation) return;
    final queue = audioQueue(rows, state, position);
    final cache = await savedMedia(db, url);
    if (generation != _generation) return;
    _cache = cache;
    _db = db;
    book = state['book'];
    source = state['source'];
    chapters = queue.chapters;
    await select(queue.index, offset: queue.offset);
  }

  Future<void> select(int at, {int offset = 0}) async {
    if (at < 0 || at >= chapters.length) return;
    _save();
    final generation = ++_generation;
    loading = true;
    link = null;
    error = null;
    index = at;
    track++;
    _notify();
    try {
      await player.stop();
      if (generation != _generation) return;
      final item = chapter;
      final cached = _cache[item['index']];
      final offline = cached != null && cached.audio && cached.chapter == item['url'];
      if (!offline && source == null) throw const FormatException('本章未离线，音频来源已删除');
      final uri = offline
          ? cached.file(0).uri
          : sourceUri(
              (await onlineMedia(
                source!,
                item,
                audio: true, book: book,
                nextChapter: index + 1 < chapters.length ? chapters[index + 1]['url'] : null,
              )).first,
            );
      if (generation != _generation) return;
      final meta = MediaItem(
        id: uri.toString(),
        title: item['title'],
        album: book!['name'],
        artist: book!['author'],
      );
      mediaItem.add(meta);
      final duration = await player.setUrl(
        uri.toString(),
        initialPosition: Duration(milliseconds: max(0, offset)),
      );
      if (generation != _generation) return;
      mediaItem.add(meta.copyWith(duration: duration));
      link = uri.toString();
      _lastSave = -1;
      loading = false;
      _save();
      await play();
    } catch (e) {
      if (generation == _generation) {
        error = '$e';
        loading = false;
        _notify();
      }
    }
  }

  void _save() {
    if (!_ready || _reordering) return;
    final db = _db!, current = book!, item = chapter;
    final ms = position;
    _lastSave = ms ~/ 1000;
    final time = DateTime.now().millisecondsSinceEpoch;
    _writing = _writing.then((_) => db.progress(current, item, ms, time)).catchError((Object e) {
      if (book == current && chapter == item) {
        error = '保存失败  $e';
        player.pause();
        _notify();
      }
    });
  }

  @override
  Future<void> play() async {
    if (narration != null) {
      narration!.play();
      return;
    }
    if (!_ready) return;
    final generation = _generation;
    if (player.processingState == ProcessingState.completed) await seek(Duration.zero);
    if (generation != _generation || !_ready) return;
    unawaited(
      player.play().catchError((Object e) {
        if (generation == _generation) {
          error = '$e';
          _notify();
        }
      }),
    );
  }

  @override
  Future<void> pause() async {
    if (narration != null) {
      narration!.pause();
      return;
    }
    await player.pause();
    _save();
    await _writing;
  }

  @override
  Future<void> seek(Duration offset) async {
    if (!_ready) return;
    final generation = _generation;
    await player.seek(offset);
    if (generation == _generation) {
      _save();
      _notify();
    }
  }

  @override
  Future<void> skipToNext() async {
    if (narration != null) {
      narration!.skip(1);
    } else {
      await select(index + 1);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (narration != null) {
      narration!.skip(-1);
    } else {
      await select(index - 1);
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    await player.setSpeed(speed.clamp(.5, 3).toDouble());
    _notify();
  }

  void sleep(int value) {
    _sleep?.cancel();
    _until = null;
    if (value > 0) {
      final duration = Duration(minutes: value.clamp(1, 180));
      _until = DateTime.now().add(duration);
      _sleep = Timer(duration, () {
        _until = null;
        pause();
      });
    }
    changes.value++;
  }

  @override
  Future<void> stop() async {
    await _reset();
  }

  Future<int> _reset({bool save = true}) async {
    final generation = ++_generation;
    narration?.stop();
    if (save) _save();
    sleep(0);
    loading = false;
    link = null;
    await player.stop();
    await _writing;
    if (generation == _generation) {
      mediaItem.add(null);
      _notify();
      await super.stop();
    }
    return generation;
  }
}

class LibraryAudio extends StatefulWidget {
  const LibraryAudio({
    super.key,
    required this.library,
    required this.url,
    required this.colors,
    this.onBookSource,
    this.chapter,
    this.position,
  });
  final Library library;
  final String url;
  final Map colors;
  final Future<String?> Function(Map)? onBookSource;
  final int? chapter, position;
  @override
  State<LibraryAudio> createState() => _LibraryAudioState();
}

class _LibraryAudioState extends State<LibraryAudio> {
  _Player? _handler;
  late String _url = widget.url;
  bool _switching = false;
  Uint8List? _art;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final service = await _audio();
      if (!mounted) return;
      final initial = _url == widget.url;
      await service.open(widget.library, _url, initial ? widget.chapter : null, initial ? widget.position : null);
      if (!mounted) return;
      if (service.book?['bookUrl'] != _url) throw const FormatException('播放内容已切换');
      final cover = await rootBundle.load('assets/image_cover_default.jpg');
      if (!mounted) return;
      setState(() {
        _handler = service;
        _art = Uint8List.sublistView(cover);
      });
      final current = service.book;
      final String? link = current?['customCoverUrl'] ?? current?['coverUrl'];
      if (link != null && link.isNotEmpty) {
        try {
          if (!link.startsWith('data:image/') && !await canLoadCover(widget.library.coverOnlyWifi)) return;
          final bytes = link.startsWith('data:image/')
              ? Uri.parse(link).data!.contentAsBytes()
              : await sourceImage(link, service.source ?? const {});
          if (mounted && service.book == current) setState(() => _art = bytes);
        } on Exception {
          // The bundled cover stays visible if a source image is unavailable.
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _switchBook() async {
    if (_switching) return;
    _switching = true;
    final player = _handler;
    final playing = player?.player.playing == true;
    String? next;
    try {
      if (player?.book?['bookUrl'] == _url) await player!.pause();
      if (!mounted) return;
      next = await widget.onBookSource!(player?.book ?? const {});
      if (next == null) return;
      if (player?.book?['bookUrl'] == _url) await player!._reset(save: false);
      if (!mounted) return;
      _url = next;
      _handler = null;
      await _open();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      _switching = false;
      if (next == null && playing && player?.book?['bookUrl'] == _url) await player!.play();
    }
  }

  Future<int?> _send(String action, [Object? value]) async {
    final handler = _handler!;
    try {
      switch (action) {
        case 'back':
          Navigator.pop(context);
        case 'changeSource':
          await _switchBook();
        case 'play':
          await handler.play();
        case 'pause':
          await handler.pause();
        case 'stop':
          await handler.stop();
          if (mounted) Navigator.pop(context);
        case 'next':
          await handler.skipToNext();
        case 'prev':
          await handler.skipToPrevious();
        case 'mode':
          handler.mode = audioSequence(handler.mode, handler.index, handler.chapters.length, 0).first;
          handler.changes.value++;
        case 'faster':
          await handler.setSpeed(handler.player.speed + .1);
        case 'slower':
          await handler.setSpeed(handler.player.speed - .1);
        case 'timer':
          return handler.minutes;
        case 'minutes':
          handler.sleep(value as int);
        case 'seek':
          final seek = value as Map;
          if (seek['track'] == handler.track) await handler.seek(Duration(milliseconds: seek['position']));
        case 'chapters':
          final choice = await chooseChapter(
            context,
            widget.library,
            handler.book!,
            handler.chapters,
            handler.index,
          );
          if (mounted && choice != null) await handler.select(choice.$1, offset: choice.$2);
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
    return null;
  }

  Future<void> _menu() async {
    final handler = _handler!;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final title in ['复制音频链接', '添加书签', '停止播放'])
              ListTile(title: Text(title), onTap: () => Navigator.pop(context, title)),
          ],
        ),
      ),
    );
    if (!mounted) return;
    try {
      if (action == '复制音频链接' && handler.link != null) await Clipboard.setData(ClipboardData(text: handler.link!));
      if (action == '添加书签') {
        await widget.library.bookmark(handler.chapter, handler.position, handler.chapter['title'], '');
      }
      if (action == '停止播放') await _send('stop');
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Widget _status(String? error) => Scaffold(
    appBar: AppBar(title: const Text('有声书')),
    body: Center(
      child: error == null
          ? const CircularProgressIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error),
                TextButton(onPressed: _open, child: const Text('重试')),
                if (widget.onBookSource != null)
                  TextButton(onPressed: _switchBook, child: Text(context.label('change_origin', '换源'))),
              ],
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final h = _handler;
    if (h == null || _error != null) return _status(_error);
    return ValueListenableBuilder<int>(
      valueListenable: h.changes,
      builder: (context, _, _) {
        if (h.error != null) return _status(h.error);
        return AudioView(
          send: _send,
          menu: _menu,
          config: {
            ...widget.colors,
            'fallback': _art,
            'labels': {
              if (widget.onBookSource != null) 'changeSource': context.label('change_origin', '换源'),
              'minutes': '%d 分钟',
              'more': '更多选项',
              'cover': '封面',
              'mode': '播放模式',
              'timer': '定时停止',
              'slower': '减速',
              'faster': '加速',
              'prev': '上一章',
              'next': '下一章',
              'play': '播放',
              'pause': '暂停',
              'chapters': '目录',
            },
            'icons': const {
              'changeSource': Icons.swap_horiz,
              'play': Icons.play_arrow,
              'pause': Icons.pause,
              'timer': Icons.timer_outlined,
              'prev': Icons.skip_previous,
              'next': Icons.skip_next,
              'slower': Icons.remove_circle_outline,
              'faster': Icons.add_circle_outline,
              'chapters': Icons.list,
              'order': Icons.format_list_numbered,
              'repeatOne': Icons.repeat_one,
              'random': Icons.shuffle,
              'repeat': Icons.repeat,
            },
          },
          values: {
            'book': h.book!['name'],
            'title': h.chapter['title'],
            'playing': h.player.playing,
            'track': h.track,
            'prev': h.index > 0,
            'next': h.index + 1 < h.chapters.length,
            'mode': const ['order', 'repeatOne', 'random', 'repeat'][h.mode],
            'speed': h.player.speed,
            'minutes': h.minutes,
            'loading': h.loading,
            'position': h.position,
            'buffer': h.player.bufferedPosition.inMilliseconds,
            'duration': h.duration,
          },
        );
      },
    );
  }
}
