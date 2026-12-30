// audio_session marks its AudioDeviceType enum as experimental. Keep these
// comparisons typed so new plugin versions report renamed or removed devices.
// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaAction;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/library_audio.dart';
import 'package:funread_app_flutter/playback_resources.dart';
import 'package:funread_app_flutter/transfer_locks.dart';

void main() {
  final held = <bool>{};
  final calls = <String>[];
  late PlaybackResources audio;

  setUp(() {
    held.clear();
    calls.clear();
    audio = PlaybackResources(
      pause: (transient) {
        calls.add('pause');
        audio.release(transient: transient);
      },
      resume: () => calls.add('resume'),
      setActive: (active) async {
        calls.add(active ? 'request' : 'abandon');
        return true;
      },
      locks: TransferLocks(acquire: (wifi) {
        expectSync(held.add(wifi), true);
        return () => expectSync(held.remove(wifi), true);
      }),
    );
    addTearDown(audio.close);
  });

  testWidgets('空闲耳机播放键先检查开关和退出状态，优先使用已打开的阅读器', (tester) async {
    final steps = <String>[];
    final buttons = ReaderMediaButtons(() => steps.add('last'));
    buttons.configure({});
    HardwareKeyboard.instance.addHandler(buttons.handleKey);
    addTearDown(() {
      HardwareKeyboard.instance.removeHandler(buttons.handleKey);
      buttons.dispose();
    });
    expect(buttons.start(AppLifecycleState.resumed), false);
    buttons.configure({'readAloudByMediaButton': true, 'mediaButtonOnExit': false});
    expect(buttons.start(AppLifecycleState.detached), false);
    expect(buttons.start(AppLifecycleState.paused), true);
    buttons.reader = () => steps.add('reader');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPause, physicalKey: PhysicalKeyboardKey.mediaPause);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaStop, physicalKey: PhysicalKeyboardKey.mediaStop);
    expect(steps, ['last']);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause, physicalKey: PhysicalKeyboardKey.mediaPlayPause);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext, physicalKey: PhysicalKeyboardKey.mediaTrackNext);
    buttons.reader = null;
    buttons.configure({'readAloudByMediaButton': true});
    expect(buttons.start(AppLifecycleState.detached), true);
    expect(steps, ['last', 'reader', 'last']);
  });

  testWidgets('通知回到播放器不依赖空闲按键，跳过重放状态，防止重入并在销毁时取消监听', (tester) async {
    final clicks = StreamController<bool>.broadcast();
    addTearDown(clicks.close);
    final opened = Completer<void>();
    var count = 0;
    final buttons = ReaderMediaButtons(() => fail('不应启动上次阅读'));
    buttons.watchNotifications(() async {
      count++;
      await opened.future;
    }, clicks: clicks.stream);
    clicks.add(true);
    clicks.add(false);
    await tester.pump();
    expect(count, 0);
    clicks.add(true);
    clicks.add(true);
    await tester.pump();
    expect(count, 1);
    opened.complete();
    await tester.pump();
    clicks.add(true);
    await tester.pump();
    expect(count, 2);
    buttons.dispose();
    clicks.add(true);
    await tester.pump();
    expect(count, 2);
  });

  testWidgets('停止音频服务后保留剩余分钟，重新播放再倒计时，不重复启动时钟', (tester) async {
    var stops = 0;
    final timer = PlaybackTimer(playing: () => true, changed: () {}, elapsed: () => stops++);
    timer.set(3, running: false);
    await tester.pump(const Duration(minutes: 7));
    expect(timer.minutes, 3);
    timer.start();
    await tester.pump(const Duration(seconds: 90));
    expect(timer.minutes, 2);
    timer.suspend();
    await tester.pump(const Duration(minutes: 8));
    expect(timer.minutes, 2);
    timer.start();
    await tester.pump(const Duration(seconds: 40));
    timer.start();
    await tester.pump(const Duration(seconds: 20));
    expect(timer.minutes, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(timer.minutes, 0);
    expect(stops, 1);
  });

  testWidgets('朗读和有声书定时只扣播放分钟，按键加十分钟，上限后清零，结束或取消不再触发', (tester) async {
    var playing = true;
    var stops = 0;
    final changes = <int>[];
    late final PlaybackTimer timer;
    timer = PlaybackTimer(playing: () => playing, changed: () => changes.add(timer.minutes), elapsed: () => stops++);
    timer.set(175);
    timer.addTen();
    timer.addTen();
    expect(changes, [175, 180, 0]);
    await tester.pump(const Duration(minutes: 1));
    expect(stops, 0);
    timer.addTen();
    await tester.pump(const Duration(minutes: 2));
    expect(timer.minutes, 8);
    playing = false;
    await tester.pump(const Duration(minutes: 12));
    expect(timer.minutes, 8);
    playing = true;
    await tester.pump(const Duration(minutes: 9));
    expect(timer.minutes, 0);
    expect(stops, 1);
    timer.set(2);
    timer.clear();
    await tester.pump(const Duration(minutes: 3));
    expect(stops, 1);
    final speech = Narration(onPause: () {}, play: () {}, skip: (_) {}, stop: () => stops++)..playing = true;
    speech.timer.set(1);
    speech.close();
    await tester.pump(const Duration(minutes: 2));
    expect(stops, 1);
  });

  testWidgets('朗读暂停重设每分钟的起点，恢复后不沿用暂停前只剩几秒的定时', (tester) async {
    var stops = 0;
    final voice = Narration(onPause: () {}, play: () {}, skip: (_) {}, stop: () => stops++)..playing = true;
    addTearDown(voice.close);
    voice.timer.set(1);
    await tester.pump(const Duration(seconds: 55));
    voice.pause();
    await tester.pump(const Duration(seconds: 1));
    voice.playing = true;
    await tester.pump(const Duration(seconds: 4));
    expect(voice.timer.minutes, 1);
    expect(stops, 0);
    await tester.pump(const Duration(seconds: 55));
    expect(voice.timer.minutes, 0);
    expect(stops, 1);
  });

  test('朗读和音频通知区分暂停和定时区间，进度变化不重发元数据或暴露原地址', () {
    const book = {'name': '雪山', 'author': '读者', 'bookUrl': 'file:///private/book.txt'};
    const row = {'title': '冬至', 'url': 'https://example.test/play?token=private'};
    const speech = PlaybackNotice(speech: true, playing: true, minutes: 180);
    const audio = PlaybackNotice(speech: false, playing: true, minutes: 61);
    const paused = PlaybackNotice(speech: true, playing: false, minutes: 5);
    final voice = speech.chapter(book, row);
    expect(voice.displayTitle, '正在朗读（还剩 180 分钟）: 雪山');
    expect(voice.displaySubtitle, '冬至');
    expect(voice.displayDescription, '朗读');
    expect((voice.title, voice.artist, voice.album), ('冬至', '读者', '雪山'));
    expect(voice.id, matches(r'^[a-f0-9]{64}$'));
    expect(identical(speech.update(voice), voice), true);
    expect(paused.update(voice).displayTitle, '朗读暂停: 雪山');
    expect(speech.controls.map((button) => button.action), [
      MediaAction.skipToPrevious, MediaAction.pause, MediaAction.stop, MediaAction.skipToNext, MediaAction.custom,
    ]);
    expect(paused.controls[1].action, MediaAction.play);
    expect(speech.controls.last.customAction?.name, 'ACTION_ADD_TIMER');
    final chapter = audio.chapter(book, row);
    expect((chapter.title, chapter.artist, chapter.album), ('冬至', '雪山', '读者'));
    expect(chapter.displaySubtitle, '冬至');
    expect(chapter.displayDescription, '音频');
    expect(const PlaybackNotice(speech: false, playing: false, minutes: 30).update(chapter).displayTitle, '播放暂停: 雪山');
    final item = audio.chapter(book, {...row, 'title': ''}).copyWith(duration: const Duration(minutes: 7));
    expect(item.id, isNot(voice.id));
    expect(item.displayTitle, '正在播放: 雪山');
    expect(item.displaySubtitle, '点击打开播放界面');
    expect(audio.controls.map((button) => button.action), [MediaAction.pause, MediaAction.stop, MediaAction.custom]);
    expect(audio.controls.last.customAction?.name, 'Timer');
    const timed = PlaybackNotice(speech: false, playing: true, minutes: 60, labels: {
      'playing_timer': 'Playing (%d min left)', 'timer_m': '%d min', 'set_timer': 'Timer',
    });
    final next = timed.update(item);
    expect(next.displayTitle, 'Playing (60 min left): 雪山');
    expect(next.duration, item.duration);
    expect((next.artist, next.album), ('雪山', '读者'));
    expect(timed.controls.last.label, 'Timer · 60 min');
  });

  test('朗读通知切章与耳机段落键分开，API 33 起可切换为兼容系统的上一首和下一首', () {
    for (final legacy in [true, false]) {
      for (final system in [true, false]) {
        final notice = PlaybackNotice(speech: true, playing: true, minutes: 0,
            legacyNotification: legacy, systemControls: system);
        final buttons = notice.controls;
        expect((buttons[0].label, buttons[3].label), ('上一章', '下一章'));
        expect((buttons[0].androidIcon, buttons[3].androidIcon),
            ('drawable/ic_skip_previous', 'drawable/ic_skip_next'));
        expect((buttons[0].action, buttons[3].action), system && !legacy
            ? (MediaAction.skipToPrevious, MediaAction.skipToNext)
            : (MediaAction.rewind, MediaAction.fastForward));
        expect(notice.systemActions, system && legacy
            ? {MediaAction.skipToPrevious, MediaAction.skipToNext} : isEmpty);
        expect(buttons.last.customAction?.name, 'ACTION_ADD_TIMER');
      }
    }
  });

  test('跳过音频焦点，忽略焦点变化，仍在耳机断开时暂停并释放锁', () async {
    await audio.activate(ignoreFocus: true, wakeLock: true);
    expect(held, {true, false});
    audio.interrupt(true, AudioInterruptionType.unknown);
    audio.interrupt(true, AudioInterruptionType.pause);
    audio.interrupt(false, AudioInterruptionType.pause);
    void unplug(AudioDeviceType type, bool output) => audio.devicesChanged(AudioDevicesChangedEvent(devicesRemoved: {
      AudioDevice(id: '1', name: '', isInput: !output, isOutput: output, type: type),
    }));
    unplug(AudioDeviceType.wiredHeadset, false);
    unplug(AudioDeviceType.builtInSpeaker, true);
    expect(audio.playing, true);
    expect(calls, isEmpty);
    unplug(AudioDeviceType.bluetoothA2dp, true);
    expect(calls, ['pause']);
    expect(audio.playing, false);
    expect(held, isEmpty);
  });

  test('临时失焦释放锁且只恢复一次，永久失焦时放弃焦点', () async {
    await audio.activate(ignoreFocus: false, wakeLock: true);
    audio.interrupt(true, AudioInterruptionType.duck);
    expect(held, {true, false});
    audio.interrupt(true, AudioInterruptionType.pause);
    expect(held, isEmpty);
    audio.interrupt(false, AudioInterruptionType.pause);
    audio.interrupt(false, AudioInterruptionType.pause);
    expect(calls, ['request', 'pause', 'resume']);
    await audio.activate(ignoreFocus: false, wakeLock: false);
    expect(held, isEmpty);
    audio.updateLocks(true);
    expect(held, {true, false});
    audio.interrupt(true, AudioInterruptionType.unknown);
    audio.interrupt(false, AudioInterruptionType.pause);
    expect(calls.skip(3), ['request', 'pause', 'abandon']);
    expect(held, isEmpty);
  });

  testWidgets('忽略焦点时仅按需检测通话，响铃暂停，接听期间保持暂停，结束仅恢复一次', (tester) async {
    var mode = AndroidAudioHardwareMode.ringtone;
    var checks = 0;
    audio.readMode = () async {
      checks++;
      return mode;
    };
    Future<void> tick() => tester.pump(const Duration(milliseconds: 750));
    await audio.activate(ignoreFocus: true, wakeLock: true);
    await tick();
    expect(checks, 0);
    await audio.changeFocus(ignoreFocus: true, wakeLock: true, pauseForCalls: true);
    await tick();
    expect(calls, ['pause']);
    expect(held, isEmpty);
    mode = AndroidAudioHardwareMode.normal;
    await tick();
    mode = AndroidAudioHardwareMode.inCall;
    await tick();
    expect(calls, ['pause']);
    mode = AndroidAudioHardwareMode.normal;
    await tick();
    await tick();
    await tick();
    expect(calls, ['pause', 'resume']);
    expect(checks, 5);
  });

  testWidgets('通话期间手动暂停、拔耳机、关闭服务都取消自动恢复，忽略过期状态回调', (tester) async {
    var mode = AndroidAudioHardwareMode.inCommunication;
    audio.readMode = () async => mode;
    Future<void> tick() => tester.pump(const Duration(milliseconds: 750));
    for (final action in ['pause', 'unplug', 'close']) {
      mode = AndroidAudioHardwareMode.inCommunication;
      await audio.activate(ignoreFocus: true, wakeLock: true, pauseForCalls: true);
      await tick();
      expect(audio.playing, false);
      switch (action) {
        case 'pause':
          audio.release();
        case 'unplug':
          audio.devicesChanged(AudioDevicesChangedEvent(devicesRemoved: {
            AudioDevice(id: '1', name: 'test', isInput: false, isOutput: true, type: AudioDeviceType.wiredHeadphones),
          }));
        case 'close':
          audio.close();
      }
      mode = AndroidAudioHardwareMode.normal;
      await tick();
      await tick();
      expect(calls, isNot(contains('resume')));
    }
    final late = Completer<AndroidAudioHardwareMode>();
    audio.readMode = () => late.future;
    await audio.activate(ignoreFocus: true, wakeLock: true, pauseForCalls: true);
    await tick();
    audio.release();
    final count = calls.length;
    late.complete(AndroidAudioHardwareMode.ringtone);
    await tick();
    expect(calls.length, count);
    expect(held, isEmpty);
  });

  test('授权回调晚于暂停或停止时不会重新播放或保留锁', () async {
    final grant = Completer<bool>();
    audio.setActive = (active) => active ? grant.future : Future.value(true);
    final result = audio.activate(ignoreFocus: false, wakeLock: true);
    audio.close();
    grant.complete(true);
    expect(await result, false);
    expect(held, isEmpty);
    expect(audio.playing, false);
  });

  testWidgets('等待授权时改为忽略焦点，无需等旧请求，锁和来电暂停使用新设置', (tester) async {
    final grant = Completer<bool>();
    audio.setActive = (active) {
      calls.add(active ? 'request' : 'abandon');
      return active ? grant.future : Future.value(true);
    };
    audio.readMode = () async => AndroidAudioHardwareMode.inCall;
    bool? started;
    final opening = audio.activate(ignoreFocus: false, wakeLock: false).then((ok) => started = ok);
    expect(calls, ['request']);
    await audio.changeFocus(ignoreFocus: true, wakeLock: true, pauseForCalls: true);
    await tester.pump();
    expect(calls, ['request', 'abandon']);
    expect(started, true);
    expect(held, {false, true});
    grant.complete(false);
    await opening;
    await tester.pump();
    expect(audio.playing, true);
    await tester.pump(const Duration(milliseconds: 750));
    expect(calls, ['request', 'abandon', 'pause']);
    expect(audio.playing, false);
    expect(held, isEmpty);
    audio.release();
  });

  testWidgets('关闭后立即结束未决播放，旧授权和异常都不会影响下一次播放', (tester) async {
    final grant = Completer<bool>();
    audio.setActive = (active) => active ? grant.future : Future.value(true);
    bool? started;
    final opening = audio.activate(ignoreFocus: false, wakeLock: true).then((ok) => started = ok);
    audio.close();
    await tester.pump();
    expect(started, false);
    await opening;
    await audio.activate(ignoreFocus: true, wakeLock: false);
    grant.completeError(StateError('旧请求已关闭'));
    await tester.pump();
    expect(audio.playing, true);
    expect(held, isEmpty);
    expect(calls, isEmpty);
  });

  test('后台播放时即时切换焦点策略，拒绝焦点则暂停且释放唤醒锁', () async {
    await audio.activate(ignoreFocus: false, wakeLock: true);
    await audio.changeFocus(ignoreFocus: true, wakeLock: true);
    expect(calls, ['request', 'abandon']);
    expect(held, {true, false});
    await audio.changeFocus(ignoreFocus: false, wakeLock: true);
    audio.interrupt(true, AudioInterruptionType.pause);
    await audio.changeFocus(ignoreFocus: true, wakeLock: true);
    audio.interrupt(false, AudioInterruptionType.pause);
    expect(calls.skip(2), ['request', 'pause', 'abandon']);
    expect(held, isEmpty);
    await audio.activate(ignoreFocus: true, wakeLock: true);
    audio.setActive = (active) async => !active;
    await expectLater(audio.changeFocus(ignoreFocus: false, wakeLock: true), throwsFormatException);
    expect(calls.last, 'pause');
    expect(held, isEmpty);
    expect(audio.playing, false);
  });

  test('焦点申请失败后清理，切换为忽略焦点时结束已申请的焦点', () async {
    audio.setActive = (active) async {
      calls.add('$active');
      return false;
    };
    await expectLater(audio.activate(ignoreFocus: false, wakeLock: true), throwsFormatException);
    expect(calls, ['true', 'false']);
    expect(held, isEmpty);
    audio.setActive = (active) async {
      calls.add('$active');
      return true;
    };
    await audio.activate(ignoreFocus: false, wakeLock: true);
    await audio.activate(ignoreFocus: true, wakeLock: false);
    audio.release();
    expect(calls, ['true', 'false', 'true', 'false']);
    expect(held, isEmpty);
  });
}
