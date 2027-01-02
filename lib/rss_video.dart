import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'playback_cache.dart';
import 'screen_awake.dart';
import 'source_reader.dart';

class RssVideoDetail extends StatefulWidget {
  const RssVideoDetail({
    super.key,
    required this.urls,
    required this.source,
    required this.title,
    required this.description,
    required this.date,
    required this.fullscreen,
    required this.toggleFullscreen,
    required this.retry,
  });

  final List<Uri> urls;
  final Map source;
  final String title, description, date;
  final bool fullscreen;
  final VoidCallback toggleFullscreen, retry;

  @override
  State<RssVideoDetail> createState() => _RssVideoDetailState();
}

class _RssVideoDetailState extends State<RssVideoDetail> {
  VideoPlayerController? _player;
  Uri? _stream;
  bool _failed = false, _awake = false, _onlineOnly = false;
  late final _summary = articleSpeech(widget.description).join('\n');
  double? _drag;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _wake(bool playing) {
    if (_awake == playing) return;
    _awake = playing;
    unawaited(ScreenAwake.device.set(this, playing).catchError((Object _) {}));
  }

  void _changed() => _wake(_player?.value.isPlaying == true);

  Future<void> _release() async {
    final player = _player;
    final stream = _stream;
    _player = null;
    _stream = null;
    player?.removeListener(_changed);
    _wake(false);
    if (stream != null) await videoStreams.stop(stream);
    await player?.dispose();
  }

  Future<void> _start() async {
    for (final url in widget.urls) {
      if (!mounted) return;
      try {
        final stream = await videoStreams.open(url, widget.source);
        if (!mounted) return await videoStreams.stop(stream.uri);
        _stream = stream.uri;
        _onlineOnly = stream.headers != null;
        final player = _player = VideoPlayerController.networkUrl(
          stream.uri,
          httpHeaders: stream.headers ?? const {},
        );
        player.addListener(_changed);
        await player.initialize().timeout(const Duration(seconds: 35));
        if (!mounted) return;
        await player.play();
        if (mounted) setState(() {});
        return;
      } catch (_) {
        // Try the next <source> without displaying signed media URLs.
        await _release();
      }
    }
    if (mounted) setState(() => _failed = true);
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  String _time(Duration value) {
    final parts = value.toString().split('.').first;
    return parts.startsWith('0:') ? parts.substring(2) : parts;
  }

  Widget _surface() {
    final player = _player;
    if (_failed) return _retry();
    if (player == null || !player.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return ValueListenableBuilder(
      valueListenable: player,
      builder: (context, value, child) {
        if (value.hasError) return _retry();
        final length = value.duration.inMilliseconds;
        final position = _drag?.round() ?? value.position.inMilliseconds;
        final playing = value.isPlaying;
        void toggle() => playing ? player.pause() : player.play();
        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: toggle,
              onDoubleTap: widget.toggleFullscreen,
              behavior: HitTestBehavior.opaque,
              child: child,
            ),
            if (value.isBuffering) const Center(child: CircularProgressIndicator(color: Colors.white)),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                height: 48,
                color: Colors.black54,
                child: Row(
                  children: [
                    IconButton(
                      color: Colors.white,
                      tooltip: playing ? '暂停' : '播放',
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      onPressed: toggle,
                    ),
                    if (length > 0) ...[
                      Expanded(
                        child: Slider(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          activeColor: Colors.white,
                          inactiveColor: Colors.white38,
                          max: length.toDouble(),
                          value: position.clamp(0, length).toDouble(),
                          semanticFormatterCallback: (v) => _time(Duration(milliseconds: v.round())),
                          onChanged: (v) => setState(() => _drag = v),
                          onChangeEnd: (v) {
                            setState(() => _drag = null);
                            player.seekTo(Duration(milliseconds: v.round()));
                          },
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 96),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${_time(Duration(milliseconds: position))} / ${_time(value.duration)}',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    IconButton(
                      color: Colors.white,
                      tooltip: widget.fullscreen ? '退出全屏' : '全屏',
                      onPressed: widget.toggleFullscreen,
                      icon: Icon(widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
      child: Center(
        child: AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
      ),
    );
  }

  Widget _retry() => Center(
    child: TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      onPressed: widget.retry,
      icon: const Icon(Icons.refresh),
      label: const Text('播放失败，点击重试'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metadata = [
      widget.source['sourceName'],
      widget.date,
    ].whereType<String>().where((s) => s.isNotEmpty).join('  ·  ');
    return LayoutBuilder(
      builder: (context, box) {
        final full = widget.fullscreen;
        return Column(
          children: [
            SizedBox(
              width: box.maxWidth,
              height: full ? box.maxHeight : (box.maxWidth * 9 / 16).clamp(0, box.maxHeight * .68),
              child: ColoredBox(color: Colors.black, child: _surface()),
            ),
            if (!full)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(widget.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    if (metadata.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(metadata, style: theme.textTheme.bodySmall),
                      ),
                    if (!_failed)
                      ValueListenableBuilder(
                        valueListenable: videoStreams.cached,
                        builder: (context, cached, _) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(cached ? Icons.offline_pin_outlined : Icons.cloud_outlined),
                          title: Text(
                            cached
                                ? '已缓存'
                                : _onlineOnly
                                ? '在线播放'
                                : '完整接收后自动缓存',
                            style: theme.textTheme.bodySmall,
                          ),
                          trailing: cached
                              ? IconButton(
                                  tooltip: '删除视频缓存',
                                  onPressed: videoStreams.removeCurrent,
                                  icon: const Icon(Icons.delete_outline),
                                )
                              : null,
                        ),
                      ),
                    if (_summary.isNotEmpty && _summary != widget.title) ...[
                      const Divider(),
                      Text('简介', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      SelectableText(_summary, style: theme.textTheme.bodyLarge?.copyWith(height: 1.6)),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
