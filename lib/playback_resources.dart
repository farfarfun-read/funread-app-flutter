// audio_session marks its AudioDeviceType enum as experimental. Keep these
// comparisons typed so new plugin versions report renamed or removed devices.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';

import 'diagnostics.dart';
import 'transfer_locks.dart';

/// One active narration or audiobook owns audio focus and its optional locks.
class PlaybackResources {
  PlaybackResources({required this.pause, required this.resume, required this.locks, this.setActive, this.readMode});

  final void Function(bool transient) pause;
  final void Function() resume;
  final TransferLocks locks;
  Future<bool> Function(bool)? setActive;
  Future<AndroidAudioHardwareMode> Function()? readMode;
  StreamSubscription<void>? _noisy;
  StreamSubscription<AudioDevicesChangedEvent>? _devices;
  StreamSubscription<AudioInterruptionEvent>? _focus;
  bool _requested = false, _ignoreFocus = false, _resumeOnGain = false;
  bool _pauseForCalls = false;
  Timer? _modeTimer;
  Completer<bool>? _starting;
  int _generation = 0;
  bool playing = false;

  void listen(AudioSession session) {
    setActive = session.setActive;
    if (Platform.isAndroid) readMode ??= AndroidAudioManager().getMode;
    _noisy = session.becomingNoisyEventStream.listen((_) => pause(false));
    _devices = session.devicesChangedEventStream.listen(devicesChanged);
    _focus = session.interruptionEventStream.listen((event) => interrupt(event.begin, event.type));
  }

  void devicesChanged(AudioDevicesChangedEvent event) {
    // Android's audio_session registers its noisy receiver only while holding
    // focus. Device callbacks still arrive when the user opts out of focus.
    if (!_ignoreFocus || !playing && !_resumeOnGain) return;
    const headphones = {
      AudioDeviceType.wiredHeadset, AudioDeviceType.wiredHeadphones, AudioDeviceType.usbAudio,
      AudioDeviceType.bluetoothSco, AudioDeviceType.bluetoothA2dp, AudioDeviceType.bluetoothLe,
      AudioDeviceType.hearingAid,
    };
    if (event.devicesRemoved.any((device) => device.isOutput && headphones.contains(device.type))) pause(false);
  }

  void interrupt(bool begin, AudioInterruptionType type) {
    if (_ignoreFocus || type == AudioInterruptionType.duck) return;
    if (type == AudioInterruptionType.unknown) {
      pause(false);
    } else if (begin) {
      if (playing) pause(true);
    } else if (_resumeOnGain) {
      _resumeOnGain = false;
      resume();
    }
  }

  // AudioManager exposes the device's ringtone/call audio mode without
  // accessing phone numbers or requesting READ_PHONE_STATE. Only opt-in
  // narration that has waived normal focus events needs this fallback.
  void _watchMode(int generation, {bool idle = false}) {
    final mode = readMode;
    if (!_pauseForCalls || mode == null || generation != _generation) return;
    _modeTimer?.cancel();
    _modeTimer = Timer(const Duration(milliseconds: 750), () async {
      AndroidAudioHardwareMode current;
      try {
        current = await mode();
      } catch (error, stack) {
        if (generation != _generation) return;
        diagnostics.record('读取系统通话音频模式', error, stack);
        if (_resumeOnGain) release();
        return;
      }
      if (generation != _generation) return;
      final call = current == AndroidAudioHardwareMode.ringtone ||
          current == AndroidAudioHardwareMode.inCall || current == AndroidAudioHardwareMode.inCommunication;
      if (playing && call) {
        pause(true);
        return;
      }
      final normal = current == AndroidAudioHardwareMode.normal;
      // Some devices briefly switch to normal between ringing and answering.
      if (_resumeOnGain && normal && idle) {
        _resumeOnGain = false;
        resume();
        return;
      }
      _watchMode(generation, idle: normal);
    });
  }

  Future<bool> activate({required bool ignoreFocus, required bool wakeLock, bool pauseForCalls = false}) {
    _starting?.complete(false);
    final started = _starting = Completer<bool>();
    unawaited(_applyFocus(started, ignoreFocus, wakeLock, pauseForCalls));
    return started.future;
  }

  Future<void> _applyFocus(Completer<bool> started, bool ignoreFocus, bool wakeLock, bool pauseForCalls) async {
    final generation = ++_generation;
    _modeTimer?.cancel();
    _pauseForCalls = ignoreFocus && pauseForCalls;
    _resumeOnGain = false;
    _ignoreFocus = ignoreFocus;
    try {
      if (ignoreFocus) {
        _abandon();
      } else {
        _requested = true;
        final granted = await setActive!(true);
        if (_generation != generation) return;
        if (!granted) throw const FormatException('暂时无法获取音频焦点');
      }
      updateLocks(wakeLock);
      playing = true;
      _watchMode(generation);
      _starting = null;
      started.complete(true);
    } catch (error, stack) {
      if (_generation != generation) return;
      _starting = null;
      release();
      started.completeError(error, stack);
    }
  }

  Future<void> changeFocus({required bool ignoreFocus, required bool wakeLock, bool pauseForCalls = false}) async {
    if (_ignoreFocus == ignoreFocus && _pauseForCalls == (ignoreFocus && pauseForCalls)) return;
    // Keep the original play request alive when opting out before the
    // platform responds. Its old grant or denial no longer owns the session.
    final starting = _starting;
    if (starting != null) {
      unawaited(_applyFocus(starting, ignoreFocus, wakeLock, pauseForCalls));
      await starting.future;
      return;
    }
    if (!playing) {
      // An old focus gain must not resume a session the user has opted out of.
      if (_resumeOnGain) release();
      return;
    }
    try {
      await activate(ignoreFocus: ignoreFocus, wakeLock: wakeLock, pauseForCalls: pauseForCalls);
    } catch (_) {
      pause(false);
      rethrow;
    }
  }

  void updateLocks(bool wakeLock) => locks.set(wakeLock ? TransferLock.cpuAndWifi : TransferLock.none);

  void _abandon() {
    if (!_requested) return;
    _requested = false;
    unawaited(setActive!(false).then<void>((_) {}, onError: (Object error, StackTrace stack) {
      diagnostics.record('释放音频焦点', error, stack);
    }));
  }

  void release({bool transient = false}) {
    _generation++;
    _starting?.complete(false);
    _starting = null;
    _modeTimer?.cancel();
    _resumeOnGain = transient && playing;
    playing = false;
    try {
      updateLocks(false);
    } on FormatException catch (error, stack) {
      diagnostics.record('释放播放唤醒锁', error, stack);
    }
    if (_resumeOnGain) {
      _watchMode(_generation);
    } else {
      _abandon();
    }
  }

  void close() {
    _noisy?.cancel();
    _devices?.cancel();
    _focus?.cancel();
    release();
  }
}
