import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import 'api.dart';
import 'android_components.dart';
import 'app_labels.dart';
import 'audio.dart';
import 'diagnostics.dart';
import 'library_offline.dart';
import 'library_contents.dart';
import 'library_sources.dart' show editLibrarySource;
import 'logs.dart' show DiagnosticLog;
import 'playback_artwork.dart';
import 'playback_cache.dart';
import 'playback_resources.dart';
import 'reader_theme.dart' show readerMenuOption, readerToolbarMenu;
import 'source_login.dart' show showSourceLogin;
import 'source_reader.dart';
import 'transfer_locks.dart';

Future<_Player>? _service;
ReaderMediaButtons? _buttons;
final _streams = PlaybackCache();

Future<void> clearPlaybackCache(Library db) async {
  final owner = await _service;
  if (owner?._db == null || owner?._db == db) await _streams.purge();
}

Future<({String url, bool Function() active})?> activePlayback(Library db) async {
  final handler = await _service;
  if (handler == null || handler._db != db || handler.narration != null || !handler._ready) return null;
  final book = handler.book!;
  return (
    url: book['bookUrl'] as String,
    active: () => handler._db == db && handler.narration == null && handler.book == book && handler._ready,
  );
}

Future<void> changePlaybackFocus(Library db) async {
  final owner = await _service;
  if (owner == null) return;
  final speech = owner.narration;
  if ((speech == null ? owner._db : speech.library) != db) return;
  await (speech?._resources ?? owner._resources).changeFocus(
    ignoreFocus: db.ignoreAudioFocus, wakeLock: speech == null ? db.audioPlayWakeLock : db.readAloudWakeLock,
    pauseForCalls: speech != null && db.pauseReadAloudWhilePhoneCalls,
  );
}

/// Idle media clicks may start a book. An existing player always keeps its
/// own pause, resume and skip controls, regardless of the idle preference.
class ReaderMediaButtons {
  ReaderMediaButtons(this.openLast);
  final VoidCallback openLast;
  VoidCallback? reader;
  bool enabled = false, afterExit = true;
  StreamSubscription<bool>? _notifications;

  void watchNotifications(Future<void> Function() open, {Stream<bool>? clicks}) {
    var opening = false;
    // The plugin replays the last value when a new activity subscribes.
    _notifications ??= (clicks ?? AudioService.notificationClicked).skip(1).listen((clicked) async {
      if (!clicked || opening) return;
      opening = true;
      try {
        await open();
      } catch (error, stack) {
        diagnostics.record('打开播放通知', error, stack);
      } finally {
        opening = false;
      }
    });
  }

  bool start(AppLifecycleState? state) {
    if (!enabled || !afterExit && (state == null || state == AppLifecycleState.detached)) return false;
    (reader ?? openLast)();
    return true;
  }

  void configure(Map settings) {
    enabled = settings['readAloudByMediaButton'] == true;
    afterExit = settings['mediaButtonOnExit'] != false;
    _buttons = this;
    if (Platform.isAndroid && enabled && _service == null) {
      // Android queues a receiver click until the audio handler connects.
      unawaited(_audio().then<void>((_) {}, onError: (Object error, StackTrace stack) {
        diagnostics.record('耳机按键', error, stack);
      }));
    }
  }

  bool handleKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized) return false;
    final command = switch (event.logicalKey) {
      LogicalKeyboardKey.mediaPlayPause || LogicalKeyboardKey.headsetHook => MediaAction.playPause,
      LogicalKeyboardKey.mediaPlay => MediaAction.play,
      LogicalKeyboardKey.mediaPause => MediaAction.pause,
      LogicalKeyboardKey.mediaStop => MediaAction.stop,
      LogicalKeyboardKey.mediaTrackPrevious => MediaAction.skipToPrevious,
      LogicalKeyboardKey.mediaTrackNext => MediaAction.skipToNext,
      _ => null,
    };
    if (command == null) return false;
    final handler = _service;
    if (handler == null) {
      return (command == MediaAction.play || command == MediaAction.playPause) &&
          start(WidgetsBinding.instance.lifecycleState);
    }
    unawaited(handler.then((player) async {
      if (identical(_buttons, this)) await player._hardwareKey(command);
    }).catchError((Object error, StackTrace stack) {
      diagnostics.record('耳机按键', error, stack);
    }));
    return true;
  }

  void dispose() {
    _notifications?.cancel();
    reader = null;
    if (identical(_buttons, this)) _buttons = null;
  }
}

Future<_Player> _audio() async {
  final start = _service ??= AudioService.init(
    builder: _Player.new,
    config: AudioServiceConfig(
      androidResumeOnClick: _buttons?.afterExit ?? true,
      androidNotificationChannelId: 'com.farfarfun.funread.audio',
      androidNotificationChannelName: '有声书',
      androidNotificationIcon: 'drawable/ic_volume_up',
    ),
  );
  try {
    return await start;
  } catch (_) {
    if (identical(start, _service)) _service = null;
    rethrow;
  }
}

/// Both Android services count only whole, unpaused minutes. Adding ten
/// minutes at the 180-minute limit turns the timer off.
class PlaybackTimer {
  PlaybackTimer({required this.playing, required this.changed, required this.elapsed});
  final bool Function() playing;
  final VoidCallback changed, elapsed;
  int _minutes = 0;
  int get minutes => _minutes;
  Timer? _clock;

  void addTen() => set(_minutes == 180 ? 0 : _minutes + 10);

  void set(int value, {bool running = true}) {
    suspend();
    _minutes = value.clamp(0, 180);
    if (running) start();
    changed();
  }

  void start() {
    if (_minutes == 0 || _clock != null) return;
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!playing()) return;
      if (--_minutes == 0) suspend();
      changed();
      if (_minutes == 0) elapsed();
    });
  }

  void suspend() {
    _clock?.cancel();
    _clock = null;
  }

  void clear() {
    suspend();
    _minutes = 0;
  }
}

class PlaybackNotice {
  const PlaybackNotice({required this.speech, required this.playing, required this.minutes,
      this.labels = const {}, this.systemControls = true, this.legacyNotification = false});
  final bool speech, playing, systemControls, legacyNotification;
  final int minutes;
  final Map labels;

  String _text(String key, String fallback) => labels[key] ?? fallback;

  MediaItem chapter(Map book, Map row, {Uri? artwork}) {
    // Notification listeners can read the media ID. Never use a signed URL
    // or the path to an offline copy as the system identifier.
    final key = jsonEncode([speech, book['bookUrl'], row['url']]);
    return update(MediaItem(
      id: sha256.convert(utf8.encode(key)).toString(),
      // AudioPlayService publishes the book as ARTIST and its author as ALBUM.
      title: row['title'] ?? '',
      artist: speech ? book['author'] : book['name'],
      album: speech ? book['name'] : book['author'],
      artUri: artwork,
    ));
  }

  MediaItem update(MediaItem item) {
    final String status;
    if (!playing) {
      status = speech ? _text('read_aloud_pause', '朗读暂停') : _text('audio_pause', '播放暂停');
    } else if (minutes > 0 && (speech || minutes <= 60)) {
      final pattern = speech
          ? _text('read_aloud_timer', '正在朗读（还剩 %d 分钟）')
          : _text('playing_timer', '正在播放（还剩 %d 分钟）');
      status = pattern.replaceFirst('%d', '$minutes');
    } else {
      status = speech ? _text('read_aloud_t', '正在朗读') : _text('audio_play_t', '正在播放');
    }
    final title = '$status: ${(speech ? item.album : item.artist) ?? ''}';
    final subtitle = item.title.trim().isNotEmpty
        ? item.title
        : speech ? _text('read_aloud_s', '点击打开阅读界面') : _text('audio_play_s', '点击打开播放界面');
    final description = speech ? _text('read_aloud', '朗读') : _text('audio', '音频');
    if (item.displayTitle == title && item.displaySubtitle == subtitle && item.displayDescription == description) {
      return item;
    }
    return item.copyWith(displayTitle: title, displaySubtitle: subtitle, displayDescription: description);
  }

  List<MediaControl> get controls {
    final timer = _text('set_timer', '定时');
    final duration = _text('timer_m', '%d 分钟').replaceFirst('%d', '$minutes');
    // The original notification always jumps a chapter. Headset and system
    // skip events use the user's paragraph/chapter preference. audio_service
    // maps rewind/fastForward to separate intents on API 24–32 and to custom
    // media actions on API 33+, preserving both paths on the same session.
    final chapters = legacyNotification || !systemControls;
    return [
      if (speech) (chapters ? MediaControl.rewind : MediaControl.skipToPrevious).copyWith(
        androidIcon: 'drawable/ic_skip_previous', label: _text('previous_chapter', '上一章'),
      ),
      if (playing)
        MediaControl.pause.copyWith(androidIcon: 'drawable/ic_pause_24dp', label: _text('pause', '暂停'))
      else
        MediaControl.play.copyWith(androidIcon: 'drawable/ic_play_24dp', label: _text('resume', '继续')),
      MediaControl.stop.copyWith(androidIcon: 'drawable/ic_stop_black_24dp', label: _text('stop', '停止')),
      if (speech) (chapters ? MediaControl.fastForward : MediaControl.skipToNext).copyWith(
        androidIcon: 'drawable/ic_skip_next', label: _text('next_chapter', '下一章'),
      ),
      MediaControl.custom(
        androidIcon: 'drawable/ic_time_add_24dp',
        label: minutes == 0 ? timer : '$timer · $duration',
        name: speech ? 'ACTION_ADD_TIMER' : 'Timer',
      ),
    ];
  }

  Set<MediaAction> get systemActions => speech && legacyNotification && systemControls
      ? const {MediaAction.skipToPrevious, MediaAction.skipToNext} : const {};
}

/// Returns false for a single synthesis error. Android's onError sends an
/// event but leaves speak() pending until stop() releases its method result.
Future<bool> speakSystemText(FlutterTts tts, String text, {ValueChanged<int>? onProgress}) async {
  final failure = Completer<int>();
  void failed(dynamic error) {
    if (!failure.isCompleted) failure.complete(0);
  }
  void progress(String current, int start, int end, String word) {
    if (current == text && start >= 0 && start < end && end <= text.length) onProgress?.call(start);
  }
  tts.setErrorHandler(failed);
  tts.setProgressHandler(progress);
  try {
    final result = await Future.any([tts.speak(text), failure.future]);
    if (failure.isCompleted) {
      if (identical(tts.errorHandler, failed)) await tts.stop();
      return false;
    }
    if (result != 1) throw const FormatException('无法朗读，请检查系统语音引擎');
    return true;
  } finally {
    if (identical(tts.errorHandler, failed)) tts.errorHandler = null;
    if (identical(tts.progressHandler, progress)) tts.progressHandler = null;
  }
}

class Narration {
  Narration({required this.onPause, required this.play, required this.stop, required this.skip,
      this.skipChapter, this._systemControls = false, this.library, this.onTimer});
  final ValueChanged<int>? skipChapter;
  bool _systemControls;

  void systemControls(bool enabled) {
    if (_closed || _systemControls == enabled) return;
    _systemControls = enabled;
    _owner?._notify();
  }
  final Library? library;
  final VoidCallback? onTimer;
  late final timer = PlaybackTimer(playing: () => playing, elapsed: stop, changed: () {
    if (_closed) return;
    onTimer?.call();
    _owner?._notify();
  });
  final VoidCallback onPause, play, stop;
  final ValueChanged<int> skip;
  _Player? _owner;
  AudioPlayer? _silentSound;
  bool _closed = false;
  int _request = 0;
  late final _resources = PlaybackResources(
    pause: (transient) => pause(transient: transient),
    resume: play,
    locks: TransferLocks.forService('ReadAloudService'),
  );
  bool get playing => _resources.playing;
  set playing(bool value) => _resources.playing = value;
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
    _resources.listen(session);
    _owner = owner;
    owner.narration = this;
  }

  void interrupt(bool begin, AudioInterruptionType type) {
    if (!_closed) _resources.interrupt(begin, type);
  }

  Future<void> resume(Map book, Map row, {bool systemVoice = true}) async {
    final request = ++_request;
    if (_owner == null) await start();
    if (_closed || request != _request) return;
    final active = await _resources.activate(
      ignoreFocus: library?.ignoreAudioFocus == true, wakeLock: library?.readAloudWakeLock == true,
      pauseForCalls: library?.pauseReadAloudWhilePhoneCalls == true,
    );
    if (!active || _closed || request != _request) return;
    chapter(book, row);
    _owner?._notify();
    if (systemVoice && Platform.isAndroid) unawaited(_claimMediaButtons());
  }

  // Android routes media keys to an app that has produced audio. System
  // speech is rendered under the TTS engine's UID. Match MediaHelp's short
  // silent_sound clip without requesting focus again or delaying speech.
  Future<void> _claimMediaButtons() async {
    _releaseSilentSound();
    AudioPlayer? player;
    try {
      player = _silentSound = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
      await player.setAudioSource(SilenceAudioSource(duration: const Duration(milliseconds: 1152)));
      if (_silentSound == player) await player.play();
    } catch (error, stack) {
      if (_silentSound == player) diagnostics.record('激活系统朗读媒体键', error, stack);
    } finally {
      if (_silentSound == player) _releaseSilentSound();
    }
  }

  void _releaseSilentSound() {
    final player = _silentSound;
    _silentSound = null;
    if (player == null) return;
    unawaited(player.dispose().catchError((Object error, StackTrace stack) {
      diagnostics.record('释放朗读静音音轨', error, stack);
    }));
  }

  void chapter(Map book, Map chapter) {
    final owner = _owner;
    if (owner != null) owner.mediaItem.add(owner._notice.chapter(book, chapter, artwork: owner._artwork.uri));
  }

  void cover(Future<Uint8List>? bytes) => _owner?._showCover(bytes);

  void updateLocks(bool enabled) {
    if (!_closed && playing) _resources.updateLocks(enabled);
  }

  void pause({bool transient = false}) {
    if (_closed) return;
    _request++;
    _releaseSilentSound();
    _resources.release(transient: transient);
    // BaseReadAloudService restarts its minute tick on pause. Audiobook
    // playback keeps its existing tick instead.
    timer..suspend()..start();
    onPause();
    _owner?._notify();
  }

  void close() {
    _closed = true;
    _releaseSilentSound();
    timer.clear();
    _resources.close();
    final owner = _owner;
    _owner = null;
    if (owner == null || owner.narration != this) return;
    owner.narration = null;
    unawaited(owner._artwork.clear());
    owner.mediaItem.add(null);
    owner.playbackState.add(PlaybackState(processingState: AudioProcessingState.idle, playing: false));
  }
}

({List<Map> chapters, int index, int offset}) audioQueue(List<Map> rows, Map state, int? position) {
  if (rows.isEmpty) throw const FormatException('音频目录为空');
  if (state['count'] != null && state['count'] != rows.length) throw const FormatException('音频目录已变更');
  // The daily limit counts directory rows, including headings that are not playable.
  final int visible = state['visible'] ?? rows.length;
  if (visible <= 0) throw const FormatException('模拟追读暂未解锁章节');
  final chapters = rows.take(visible).where((row) => row['isVolume'] != 1).toList();
  if (chapters.isEmpty) throw const FormatException('当前目录没有音频章节');
  final first = chapters.indexWhere((row) => row['index'] >= state['index']);
  final index = first < 0 ? chapters.length - 1 : first;
  final chapter = chapters[index];
  final selected = chapter['index'] == state['index'];
  if (selected && state['chapter']?['url'] != chapter['url']) throw const FormatException('音频章节已变更');
  final resume = chapter['index'] == state['book']['durChapterIndex'];
  final int offset = selected ? position ?? (resume ? state['position'] : 0) : 0;
  final length = chapter['end'];
  final finished = position == null && index == chapters.length - 1 && length is int && length > 0 && offset >= length;
  return (chapters: chapters, index: index, offset: finished ? 0 : audioPosition(offset, length));
}

int audioPosition(int value, Object? duration) =>
    value.clamp(0, duration is int && duration > 0 ? min(duration, 0x7fffffff) : 0x7fffffff);

// Each press changes playback by one tenth. Avoid accumulating binary rounding
// error or asking the player to accept a non-positive speed.
double audioRate(double current, int steps) {
  final rate = ((current * 10).round() + steps) / 10;
  return rate > 0 ? rate : current;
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
  final _artwork = PlaybackArtwork();
  final player = AudioPlayer(
    handleInterruptions: false, handleAudioSessionActivation: false, useProxyForRequestHeaders: false,
    // ExoPlayerHelper uses one tenth of Media3 1.8.0's start/restart
    // thresholds while keeping both buffer targets at 50 seconds.
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        bufferForPlaybackDuration: Duration(milliseconds: 100),
        bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 200),
      ),
    ),
  );
  late final _resources = PlaybackResources(
    pause: (transient) => _pauseAudio(transient),
    resume: play,
    locks: TransferLocks.forService('AudioPlayService'),
  );
  final changes = ValueNotifier<int>(0);
  final _random = Random();
  Library? _db;
  Map<int, MediaFiles> _cache = {};
  Set<String> _resolvedMedia = {};
  Map? book, source;
  List<Map> chapters = [];
  int index = 0, mode = 0, track = 0;
  int _generation = 0, _session = 0;
  int _lastSave = -1;
  Future<void> _writing = Future.value();
  bool loading = false, _reordering = false, _limited = false;
  String? error, link;
  late final _timer = PlaybackTimer(playing: () => player.playing, changed: _notify, elapsed: stop);
  int get minutes => _timer.minutes;
  // An unopened chapter has a saved position and, if known, its prior duration.
  // Loading its media URL is a separate action, just like AudioPlay.upDurChapter.
  int? _idlePosition;
  int _idleBuffer = 0;
  Object? _screen;
  double? displayedSpeed;
  int get position => _idlePosition ?? player.position.inMilliseconds;
  int get buffer => _idlePosition != null ? _idleBuffer : _ready ? player.bufferedPosition.inMilliseconds : 0;
  int get duration => _idlePosition == null
      ? player.duration?.inMilliseconds ?? 0
      : audioPosition(chapter['end'] ?? 0, null);
  bool get _ready => book != null && chapters.isNotEmpty && link != null && !loading && error == null;
  Map get chapter => chapters[index];

  _Player() {
    player.playerStateStream.listen((state) {
      _notify();
      if (_ready && state.playing && state.processingState == ProcessingState.completed) {
        unawaited(skipToNext());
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
        _resources.release();
        error = '$e';
        _notify();
      },
    );
  }

  void _showCover(Future<Uint8List>? bytes) {
    if (!Platform.isAndroid) return;
    unawaited(_artwork.load(bytes).then<void>((uri) {
      final item = mediaItem.value;
      if (uri != null && _artwork.uri == uri && item != null) mediaItem.add(item.copyWith(artUri: uri));
    }, onError: (Object error, StackTrace stack) {
      diagnostics.record('播放通知封面', error, stack);
    }));
  }

  late final _legacyNotification = Platform.isAndroid && const AndroidComponents().sdkVersion < 33;

  PlaybackNotice get _notice {
    final voice = narration;
    return PlaybackNotice(
      speech: voice != null, playing: voice?.playing ?? player.playing,
      systemControls: voice?._systemControls ?? true, legacyNotification: _legacyNotification,
      minutes: voice?.timer.minutes ?? minutes, labels: (voice?.library ?? _db)?.exportLabels ?? const {},
    );
  }

  void _notify() {
    final notice = _notice;
    final item = mediaItem.value;
    if (item != null) {
      final updated = notice.update(item);
      if (!identical(updated, item)) mediaItem.add(updated);
    }
    if (notice.speech) {
      playbackState.add(
        PlaybackState(
          controls: notice.controls,
          systemActions: notice.systemActions,
          // audio_service places custom actions only in the media session.
          // Older Android versions require indices into the native actions.
          androidCompactActionIndices: const [1, 2],
          playing: notice.playing,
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
        controls: notice.controls,
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1],
        playing: player.playing,
        processingState: state,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
    changes.value++;
  }

  Future<void> open(Library db, String url, int? requested, int? position, {bool autoPlay = false}) async {
    narration?.stop();
    if (_ready && _db == db && book!['bookUrl'] == url && requested == null) {
      if (autoPlay && !player.playing) await play();
      return;
    }
    final generation = await _reset();
    if (generation != _generation) return;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech().copyWith(androidWillPauseWhenDucked: false));
    final state = await openReader(db, 'audio', url, active: requested);
    final rows = await db.directory(url);
    if (generation != _generation) return;
    final queue = audioQueue(rows, state, requested == null || requested == state['index'] ? position : null);
    final cache = await savedMedia(db, url);
    if (generation != _generation) return;
    _resources.listen(session);
    _cache = cache;
    if (_db != db || book?['bookUrl'] != url || book?['origin'] != state['book']['origin'] ||
        source?['lastUpdateTime'] != state['source']?['lastUpdateTime']) {
      _resolvedMedia = {};
    }
    _db = db;
    _limited = state['visible'] < rows.length;
    book = state['book'];
    source = state['source'];
    chapters = queue.chapters;
    _showCover(null);
    if (autoPlay) {
      await select(queue.index, offset: queue.offset);
    } else {
      index = queue.index;
      track++;
      _idlePosition = queue.offset;
      error = null;
      _save();
      _notify();
    }
  }

  Future<void> select(int at, {int offset = 0}) async {
    if (at < 0 || at >= chapters.length) return;
    _save();
    final generation = ++_generation;
    loading = true;
    _idlePosition = null;
    link = null;
    error = null;
    index = at;
    track++;
    _resources.release();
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
              (await chapterMedia(
                _db!, book!, source!, item,
                audio: true, live: () => generation == _generation,
                resolvedMedia: _resolvedMedia,
                nextChapter: chapters[(index + 1) % chapters.length]['url'],
              )).first,
            );
      if (generation != _generation) return;
      final stream = await _streams.open(uri, source ?? const {});
      if (generation != _generation) return;
      final meta = _notice.chapter(book!, item, artwork: _artwork.uri);
      mediaItem.add(meta);
      final duration = await player.setUrl(
        stream.uri.toString(),
        headers: stream.headers,
        initialPosition: Duration(milliseconds: max(0, offset)),
      );
      if (generation != _generation) return;
      mediaItem.add(_notice.update(meta.copyWith(duration: duration, artUri: _artwork.uri)));
      link = uri.toString();
      if (displayedSpeed != null) displayedSpeed = player.speed;
      _lastSave = -1;
      loading = false;
      _save();
      await play();
    } catch (e) {
      if (generation == _generation) {
        error = '$e';
        loading = false;
        unawaited(_streams.clear());
        _notify();
      }
    }
  }

  void _save() {
    if ((!_ready && _idlePosition == null) || _reordering) return;
    final db = _db!, current = book!, item = chapter;
    final length = duration;
    final ms = _idlePosition ??
        audioPosition(player.processingState == ProcessingState.completed && length > 0 ? length : position, length);
    final remember = length > 0 && length <= 0x7fffffff && item['end'] != length && item['start'] == null &&
        (current['type'] as int) & (8 | 32 | 64 | 128 | 256) == 32;
    _lastSave = ms ~/ 1000;
    final time = DateTime.now().millisecondsSinceEpoch;
    _writing = _writing.then((_) async {
      await db.progress(current, item, ms, time, audioDuration: remember ? length : null);
      if (remember) item['end'] = length;
    }).catchError((Object e) {
      if (book == current && chapter == item) {
        error = '保存失败  $e';
        _resources.release();
        player.pause();
        _notify();
      }
    });
  }

  Future<void> _hardwareKey(MediaAction command) async {
    final active = narration != null || _ready;
    switch (command) {
      case MediaAction.play:
        if (!active) {
          await click();
        } else if (!_notice.playing) {
          await play();
        }
      case MediaAction.pause:
        if (active) await pause();
      case MediaAction.stop:
        if (active || loading) await stop();
      case MediaAction.skipToPrevious:
        await click(MediaButton.previous);
      case MediaAction.skipToNext:
        await click(MediaButton.next);
      case MediaAction.playPause:
        await click();
      default:
        break;
    }
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    if (narration != null || _ready) {
      await super.click(button);
    } else if (!loading && button == MediaButton.media) {
      _buttons?.start(WidgetsBinding.instance.lifecycleState);
    }
  }

  @override
  Future<void> play() async {
    if (narration != null) {
      narration!.play();
      return;
    }
    if (_idlePosition case final offset?) {
      final ended = index == chapters.length - 1 && duration > 0 && offset >= duration;
      await select(index, offset: ended ? 0 : offset);
      return;
    }
    if (!_ready) return;
    final generation = _generation;
    if (player.processingState == ProcessingState.completed) await seek(Duration.zero);
    if (generation != _generation || !_ready) return;
    void failed(Object e) {
      if (generation != _generation) return;
      _resources.release();
      error = '$e';
      _notify();
    }
    try {
      final active = await _resources.activate(ignoreFocus: _db!.ignoreAudioFocus, wakeLock: _db!.audioPlayWakeLock);
      if (!active || generation != _generation) return;
      if (!_ready) {
        _resources.release();
        return;
      }
      _timer.start();
      unawaited(player.play().catchError(failed));
    } catch (e) {
      failed(e);
    }
  }

  @override
  Future<void> pause() async {
    if (narration != null) {
      narration!.pause();
      return;
    }
    await _pauseAudio(false);
  }

  Future<void> _pauseAudio(bool transient) async {
    _resources.release(transient: transient);
    await player.pause();
    _save();
    await _writing;
  }

  @override
  Future<void> seek(Duration offset) async {
    final ms = audioPosition(offset.inMilliseconds, duration);
    if (_idlePosition != null) {
      _idlePosition = ms;
      _save();
      _notify();
      return;
    }
    if (!_ready) return;
    final generation = _generation;
    await player.seek(Duration(milliseconds: ms));
    if (generation == _generation) {
      _save();
      _notify();
    }
  }

  @override
  Future<void> rewind() async => narration?.skipChapter?.call(-1);

  @override
  Future<void> fastForward() async => narration?.skipChapter?.call(1);

  @override
  Future<void> skipToNext() async {
    if (narration != null) {
      narration!.skip(1);
    } else if (_ready || _idlePosition != null) {
      final next = audioSequence(mode, index, chapters.length, _random.nextInt(chapters.length)).last;
      if (next < 0) {
        await pause();
      } else {
        await select(next);
      }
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
    if (!_ready || !speed.isFinite || speed <= 0) return;
    final generation = _generation;
    await player.setSpeed(speed);
    if (generation != _generation) return;
    displayedSpeed = player.speed;
    _notify();
  }

  void sleep(int value) => _timer.set(value, running: _ready);

  Future<void> _removeSource() async {
    source = null;
    _resolvedMedia = {};
    // A renamed source does not migrate the book. Cancel remote work, but
    // keep a verified offline track playing and its saved progress intact.
    if (loading || link != null && !link!.startsWith('file:')) {
      await _reset(keepChapter: true);
    } else {
      await _streams.clear();
      _notify();
    }
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'ACTION_ADD_TIMER') {
      narration?.timer.addTen();
    } else if (name == 'Timer' && narration == null && _ready) {
      _timer.addTen();
    } else if (name == 'Stop' && narration == null && (_ready || loading)) {
      await stop();
    }
  }

  @override
  Future<void> stop() async {
    // The notification, timer and long press all stop the service. While the
    // player page is open the current chapter remains visible and seekable.
    await _reset(keepChapter: _screen != null && narration == null);
  }

  Future<int> _reset({bool save = true, bool keepChapter = false}) async {
    final generation = ++_generation;
    _session++;
    narration?.stop();
    if (keepChapter) {
      _resources.release();
    } else {
      _screen = null;
      _resources.close();
      unawaited(_artwork.clear());
    }
    if (save) _save();
    // AudioPlayService.timeMinute survives service destruction in this
    // process. Stop ticking until the next playback and retain the badges.
    _timer.suspend();
    _idleBuffer = keepChapter ? buffer : 0;
    _idlePosition = keepChapter ? position : null;
    if (!keepChapter) displayedSpeed = null;
    loading = false;
    link = null;
    await Future.wait([player.stop(), _streams.clear()]);
    await _writing;
    if (generation == _generation && player.speed != 1) await player.setSpeed(1);
    if (generation == _generation) {
      mediaItem.add(null);
      _notify();
      await super.stop();
    }
    return generation;
  }
}

Future<String?> showAudioActions(BuildContext context, {
  required Map? source, required bool canCopy, bool? wakeLock, bool statusOnly = false,
}) {
  final media = MediaQuery.of(context);
  final theme = Theme.of(context);
  final ink = theme.popupMenuTheme.textStyle?.color ?? theme.colorScheme.onSurface;
  final online = (source?['bookSourceUrl'] ?? '').toString().trim().isNotEmpty;
  PopupMenuItem<String> option(String key, String fallback) => readerMenuOption(ink, key, context.label(key, fallback));
  return readerToolbarMenu<String>(
    context: context,
    anchor: Offset(media.size.width, media.padding.top + kToolbarHeight / 2),
    items: [
      if (media.size.width - media.padding.horizontal < 364) option('chapter_list', '目录'),
      if (online && (source?['loginUrl'] ?? '').toString().trim().isNotEmpty) option('login', '登录'),
      PopupMenuItem(value: 'copy_play_url', enabled: canCopy, child: Text(context.label('copy_play_url', '拷贝播放 URL'))),
      if (online) option('edit_book_source', '编辑书源'),
      if (wakeLock != null)
        readerMenuOption(ink, 'audioPlayWakeLock', context.label('audio_play_wake_lock', '音频服务唤醒锁'), checked: wakeLock),
      option('log', '日志'),
      // The error screen has no player or directory button.
      if (statusOnly) ...[option('bookmark_add', '添加书签'), option('stop', '停止')],
    ],
  );
}

class LibraryAudio extends StatefulWidget {
  const LibraryAudio({
    super.key,
    required this.library,
    required this.url,
    required this.colors,
    this.saveAudio,
    this.onBookSource,
    this.returnToPlayback,
    this.autoPlay = false,
    this.useDefaultCover = false,
    this.chapter,
    this.position,
  });
  final Library library;
  final String url;
  final Map colors;
  final Future<void> Function(String, bool)? saveAudio;
  final Future<String?> Function(Map)? onBookSource;
  final bool Function()? returnToPlayback;
  final bool autoPlay;
  final bool useDefaultCover;
  final int? chapter, position;
  @override
  State<LibraryAudio> createState() => _LibraryAudioState();
}

class _LibraryAudioState extends State<LibraryAudio> {
  _Player? _handler;
  final _screen = Object();
  late String _url = widget.url;
  bool _switching = false;
  bool _opened = false;
  Uint8List? _art;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _mediaPlay() {
    if (mounted && _handler != null) _send('play');
  }

  void _message(Object error) {
    if (!mounted) return;
    final bottom = min(140.0, MediaQuery.sizeOf(context).height / 4);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error is FormatException ? error.message : '$error'),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottom),
    ));
  }

  @override
  void dispose() {
    if (_buttons?.reader == _mediaPlay) _buttons?.reader = null;
    final h = _handler;
    if (h != null && h._screen == _screen) {
      h._screen = null;
      if (!_switching && !h.player.playing) unawaited(h.stop());
    }
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final service = await _audio();
      if (!mounted) return;
      final initial = _url == widget.url;
      final returning = _opened ? null : widget.returnToPlayback;
      _opened = true;
      if (returning == null) {
        await service.open(widget.library, _url, initial ? widget.chapter : null, initial ? widget.position : null,
            autoPlay: initial && widget.autoPlay);
      } else if (!returning()) {
        throw const FormatException('播放内容已切换');
      }
      if (!mounted) return;
      if (service.book?['bookUrl'] != _url) throw const FormatException('播放内容已切换');
      final cover = await rootBundle.load('assets/image_cover_default.jpg');
      if (!mounted) return;
      if (service.narration != null || service.book?['bookUrl'] != _url || returning?.call() == false) {
        throw const FormatException('播放内容已切换');
      }
      final preview = widget.useDefaultCover ? null : service._artwork.preview;
      setState(() {
        _handler = service;
        service._screen = _screen;
        _art = preview ?? Uint8List.sublistView(cover);
      });
      _buttons?.reader = _mediaPlay;
      if (widget.useDefaultCover && service._artwork.preview != null) service._showCover(null);
      if (returning != null || widget.useDefaultCover) return;
      final current = service.book;
      final link = current == null ? null : bookCoverPath(current);
      if (link != null && link.isNotEmpty && link != 'use_default_cover') {
        try {
          if (!link.startsWith('data:image/') && !await canLoadCover(widget.library.coverOnlyWifi)) return;
          final bytes = link.startsWith('data:image/')
              ? Uri.parse(link).data!.contentAsBytes()
              : await sourceImage(link, service.source ?? const {});
          if (service.book != current || service.narration != null) return;
          if (service._ready || service._idlePosition != null) service._showCover(Future.value(bytes));
          if (mounted) setState(() => _art = bytes);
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
      _message(error);
    } finally {
      _switching = false;
      if (next == null && playing && player?.book?['bookUrl'] == _url) await player!.play();
    }
  }

  Future<void> _bookmark(_Player handler) =>
      widget.library.bookmark(handler.chapter, handler.position, handler.chapter['title'], '');

  Future<void> _stopAndClose(_Player handler) async {
    final generation = await handler._reset();
    if (mounted && _handler == handler && generation == handler._generation &&
        handler.narration == null && ModalRoute.isCurrentOf(context) == true) {
      await Navigator.maybePop(context);
    }
  }

  Future<int?> _send(String action, [Object? value]) async {
    final handler = _handler!;
    bool current() => mounted && _handler == handler && handler._db == widget.library &&
        handler.book?['bookUrl'] == _url && handler.narration == null;
    if (action != 'back' && !current()) return null;
    try {
      switch (action) {
        case 'back':
          Navigator.pop(context);
        case 'changeSource':
          await _switchBook();
        case 'play':
          if (!handler._ready && handler._idlePosition == null && !handler.loading && handler.narration == null) {
            // The countdown or the system media controls can stop the
            // service while its screen is still open. Resume saved progress.
            await handler.open(widget.library, _url, null, null, autoPlay: true);
          } else {
            await handler.play();
          }
        case 'pause':
          await handler.pause();
        case 'stop':
          await handler.stop();
        case 'next':
          await handler.skipToNext();
        case 'prev':
          await handler.skipToPrevious();
        case 'mode':
          handler.mode = audioSequence(handler.mode, handler.index, handler.chapters.length, 0).first;
          handler.changes.value++;
        case 'faster':
          await handler.setSpeed(audioRate(handler.player.speed, 1));
        case 'slower':
          await handler.setSpeed(audioRate(handler.player.speed, -1));
        case 'timer':
          return handler.minutes;
        case 'minutes':
          handler.sleep(value as int);
        case 'seek':
          final seek = value as Map;
          if (seek['track'] == handler.track) await handler.seek(Duration(milliseconds: seek['position']));
        case 'chapters':
          final session = handler._session;
          bool active() => current() && session == handler._session;
          final choice = await chooseChapter(
            context,
            widget.library,
            handler.book!,
            handler.chapters,
            handler.index,
            persistOrder: !handler._limited,
            resolvedMedia: handler._resolvedMedia,
            onBookmark: () async {
              if (!active()) throw const FormatException('播放已变更，请重新打开目录');
              await _bookmark(handler);
            },
            onStop: () async {
              if (active()) await _stopAndClose(handler);
            },
          );
          if (choice != null && active()) {
            await handler.select(choice.$1, offset: choice.$2);
          }
      }
    } catch (error) {
      _message(error);
    }
    return null;
  }

  Future<void> _menu({bool statusOnly = false}) async {
    final handler = _handler!;
    final book = handler.book;
    bool current() => mounted && handler.book == book && book?['bookUrl'] == _url && handler.narration == null;
    if (!current()) return;
    final wakeLock = widget.library.audioPlayWakeLock;
    final action = await showAudioActions(
      context, source: handler.source, canCopy: handler.link != null,
      wakeLock: Platform.isAndroid && widget.saveAudio != null ? wakeLock : null,
      statusOnly: statusOnly,
    );
    if (!mounted || action == null || !current()) return;
    try {
      switch (action) {
        case 'chapter_list':
          await _send('chapters');
        case 'login' || 'edit_book_source':
          final db = widget.library;
          final String key = book!['origin'];
          final row = await db.findSource(false, key);
          if (!mounted || !current()) return;
          String? saved;
          if (row != null && action == 'login') {
            await showSourceLogin(context, row);
          } else if (row != null) {
            saved = await editLibrarySource(context, db, false, row: row);
          }
          if (!current()) return;
          final fresh = row == null || saved != null && saved != key ? null : await db.findSource(false, key);
          if (!current()) return;
          if (fresh == null) {
            await handler._removeSource();
            if (current()) throw const FormatException('原书源已移除，可播放已下载的音频或换源');
            return;
          }
          final updated = await db.runtimeSource(fresh);
          if (!current()) return;
          if (action == 'login' || handler.source?['lastUpdateTime'] != updated['lastUpdateTime']) {
            handler._resolvedMedia = {};
            unawaited(_streams.invalidate());
          }
          handler.source = updated;
        case 'audioPlayWakeLock':
          if (handler._resources.playing) handler._resources.updateLocks(!wakeLock);
          await widget.saveAudio!('audioPlayWakeLock', !wakeLock);
        case 'copy_play_url':
          if (handler.link != null) await Clipboard.setData(ClipboardData(text: handler.link!));
        case 'bookmark_add':
          await _bookmark(handler);
        case 'log':
          await Navigator.push<void>(context, MaterialPageRoute(
            builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
          ));
        case 'stop':
          await _stopAndClose(handler);
      }
    } catch (error) {
      _message(error);
    }
  }

  Widget _status(String? error) => Scaffold(
    appBar: AppBar(title: Text(context.label('audio', '有声书')), actions: [
      if (error != null && _handler?.book?['bookUrl'] == _url)
        IconButton(tooltip: context.label('more_options', '更多选项'), icon: const Icon(Icons.more_vert),
            onPressed: () => _menu(statusOnly: true)),
    ]),
    body: Center(
      child: error == null
          ? const CircularProgressIndicator()
          : SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error),
                TextButton(onPressed: _open, child: Text(context.label('retry', '重试'))),
                if (widget.onBookSource != null)
                  TextButton(onPressed: _switchBook, child: Text(context.label('change_origin', '换源'))),
              ],
            )),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final h = _handler;
    if (h == null || _error != null) return _status(_error);
    return ValueListenableBuilder<int>(
      valueListenable: h.changes,
      builder: (context, _, _) {
        if (h._db != widget.library || h.book?['bookUrl'] != _url || h.narration != null) {
          return _status('播放内容已切换');
        }
        if (h.error != null) return _status(h.error);
        return Scaffold(body: AudioView(
          send: _send,
          menu: _menu,
          config: {
            ...widget.colors,
            'fallback': _art,
            'labels': {
              if (widget.onBookSource != null) 'changeSource': context.label('change_origin', '换源'),
              'minutes': context.label('timer_m', '%d 分钟'),
              'more': context.label('more_options', '更多选项'),
              'cover': context.label('img_cover', '封面'),
              'mode': context.label('audio_play_mode', '播放模式'),
              'timer': context.label('set_timer', '定时停止'),
              'slower': context.label('fast_rewind', '减速'),
              'faster': context.label('fast_forward', '加速'),
              'prev': context.label('previous_chapter', '上一章'),
              'next': context.label('next_chapter', '下一章'),
              'play': context.label('audio_play', '播放'),
              'pause': context.label('pause', '暂停'),
              'chapters': context.label('chapter_list', '目录'),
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
            'speed': h.displayedSpeed,
            'minutes': h.minutes,
            'loading': h.loading,
            'position': h.position,
            'buffer': h.buffer,
            'duration': h.duration,
          },
        ));
      },
    );
  }
}
