// just_audio still marks its single-consumer StreamAudioSource API experimental.
// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:just_audio/just_audio.dart';

import 'source_reader.dart';

/// HttpReadAloudService estimates a UTF-16 position from the decoded duration
/// when the provider has no word timing. Do not guess for live streams.
int? onlineSpeechOffset(int length, Duration position, Duration? duration) {
  final total = duration?.inMilliseconds ?? 0;
  if (total <= 0 || length <= 0) return null;
  final elapsed = position.inMilliseconds.clamp(0, total);
  return length * elapsed ~/ total;
}

/// One approved utterance, one request. Seeking or a decoder retry must never
/// send a second copy of the text to the remote speech provider.
final class OnlineSpeechStream extends StreamAudioSource {
  OnlineSpeechStream(Map engine, String text, int rate) : _pending = (engine, text, rate);

  (Map, String, int)? _pending;
  void Function()? _abort;
  Completer<void>? _resume;
  bool _cancelled = false;
  FormatException? failure;

  void _unblock() {
    _resume?.complete();
    _resume = null;
  }

  void cancel() {
    _pending = null;
    _cancelled = true;
    _unblock();
    _abort?.call();
    _abort = null;
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    if (start != null && start != 0) throw const FormatException('流式朗读不支持跳转');
    final pending = _pending;
    if (pending == null) throw const FormatException('本段语音已请求或已取消');
    // just_audio's local proxy retains the source until the player is disposed.
    // Keep engine headers and text only in the live stream, never on that proxy.
    _pending = null;
    final (engine, text, rate) = pending;
    final mime = engine['contentType'];
    final contentType = mime is String && RegExp(r'^audio/[\w.+-]+$').hasMatch(mime) ? mime : 'audio/mpeg';
    final output = StreamController<List<int>>();
    output.onPause = () => _resume ??= Completer<void>();
    output.onResume = _unblock;
    output.onCancel = cancel;
    output.onListen = () async {
      try {
        if (_cancelled) return;
        await streamOnlineSpeech(engine, text, rate, (abort) {
          if (_cancelled) {
            abort();
          } else {
            _abort = abort;
          }
        }, (chunk) async {
          if (_resume case final paused?) await paused.future;
          if (!_cancelled) output.add(chunk);
        });
      } catch (_) {
        if (!_cancelled) {
          // A provider URL can contain the text. Do not forward it to the
          // playback proxy or to diagnostics as part of an HTTP error.
          failure = const FormatException('未能获取完整语音，请检查网络或朗读引擎');
          output.addError(failure!);
        }
      } finally {
        _abort = null;
        _unblock();
        await output.close();
      }
    };
    return StreamAudioResponse(
      rangeRequestsSupported: false,
      sourceLength: null,
      contentLength: null,
      offset: null,
      contentType: contentType,
      stream: output.stream,
    );
  }
}
