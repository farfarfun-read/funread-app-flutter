import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'confirmation.dart';
import 'reader_actions.dart';
import 'reader_menu_overlay.dart';
import 'reader_pages.dart';
import 'reader_theme.dart';

class ReaderMenuPanel extends StatefulWidget {
  const ReaderMenuPanel({super.key, this.handles = const []});
  final List<ReaderHandle> handles;

  @override
  State<ReaderMenuPanel> createState() => _ReaderMenuState();
}

class _ReaderMenuState extends State<ReaderMenuPanel> {
  static const _channel = MethodChannel('funread/readerMenu');
  late final Future<Map?> _config;
  final _state = <Object?, Object?>{};

  @override
  void initState() {
    super.initState();
    _config = _load();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state') setState(() => _state.addAll(call.arguments as Map));
    });
  }

  Future<Map?> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (mounted && config != null && config['icons'] != null) {
      await Future.wait([
        for (final bytes in (config['icons'] as Map).values)
          precacheImage(MemoryImage(bytes), context),
      ]);
    }
    return config;
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    if (!snapshot.hasData) return const SizedBox.shrink();
    final data = {...snapshot.data!, ..._state};
    final popup = data['popup'] as Map?;
    if (popup != null && popup.isNotEmpty) {
      return ReaderActions(key: ValueKey(popup['revision']), data: popup, channel: _channel,
        handles: widget.handles, more: data['more']);
    }
    return ReaderMenuView(data: data, channel: _channel);
  });
}

class ReaderMenuView extends StatefulWidget {
  const ReaderMenuView({super.key, required this.data, required this.channel});
  final Map data;
  final MethodChannel channel;

  @override
  State<ReaderMenuView> createState() => _ReaderMenuViewState();
}

class _ReaderMenuViewState extends State<ReaderMenuView> {
  int? _drag;
  int? _released;
  List? _seekContext;
  MethodChannel get _channel => widget.channel;

  Future<void> _seek(int index) async {
    final start = _seekContext;
    final data = widget.data;
    if (data['confirmSeek'] != true) {
      return _channel.invokeMethod<void>('seek', [start, index]);
    }
    if (listEquals(start, data['seekContext'] as List?) &&
        await showReaderPrompt(context, _channel, data, 'chapterPrompt') == true) {
      if (mounted) _channel.invokeMethod<void>('seek', [start, index, true]);
    } else if (mounted) {
      setState(() => _released = null);
    }
  }

  @override
  void didUpdateWidget(ReaderMenuView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data.containsKey('position')) _released = null;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final manga = data['manga'] == true;
    final labels = data['labels'] as Map;
    final color = Color(data['text'] as int);
    final accent = Color(data['accent'] as int);
    final max = data['max'] as int;
    final position = (_drag ?? _released ?? data['position'] as int).clamp(0, max);
    final style = TextStyle(color: color, fontSize: 12, height: 17 / 12, letterSpacing: 0);
    Widget floating(String key) {
      final icon = switch (key) {
        'auto' when data['auto'] == true => 'stop',
        'night' when data['night'] == true => 'day',
        _ => key,
      };
      final label = labels[icon == 'stop' ? icon : key];
      return Tooltip(message: label, excludeFromSemantics: true,
        child: Semantics(button: true, label: label, child: Material(
        color: Color(data['floating'] as int), shape: const CircleBorder(), elevation: 2,
        child: InkWell(customBorder: const CircleBorder(), highlightColor: Color(data['pressed'] as int),
          onTap: () => _channel.invokeMethod<void>(key),
          child: SizedBox.square(dimension: 40, child: Center(child: ImageIcon(
            MemoryImage((data['icons'] as Map)[icon]), size: 24, color: color,
          ))),
        ),
      )));
    }
    Widget chapter(String key) {
      final enabled = data[key] == true;
      return ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .32),
        child: Padding(padding: EdgeInsets.symmetric(horizontal: manga ? 10 : 6),
        child: Semantics(button: true, enabled: enabled, child: InkWell(
          onTap: enabled ? () => _channel.invokeMethod<void>(key) : null,
          child: Container(constraints: BoxConstraints(minHeight: manga ? 39 : 48),
            padding: manga ? const EdgeInsets.symmetric(vertical: 10) : const EdgeInsets.symmetric(horizontal: 6),
            child: Center(widthFactor: 1, child: Text(labels[key], textAlign: TextAlign.center,
              style: style.copyWith(fontSize: 14, height: manga ? 19 / 14 : 1.5)))),
        )),
      ));
    }
    Widget action(String key) => Semantics(button: true, child: InkWell(
      onTap: () => _channel.invokeMethod<void>(key),
      onLongPress: key == 'aloud' ? () => _channel.invokeMethod<void>('aloudSettings') : null,
      child: SizedBox(width: 60, child: Column(mainAxisSize: MainAxisSize.min, children: [
        ImageIcon(MemoryImage((data['icons'] as Map)[key]), size: 20, color: color),
        const SizedBox(height: 3),
        middleEllipsis(labels[key], style),
        const SizedBox(height: 7),
      ])),
    ));
    final controls = SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        if (!manga) GestureDetector(
          behavior: HitTestBehavior.opaque, excludeFromSemantics: true,
          onTap: () => _channel.invokeMethod<void>('dismiss'),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final key in ['search', 'auto', 'replace', 'night']) floating(key),
            ])),
        ),
        if (data['ink'] == true) ColoredBox(color: Color(data['divider'] as int),
          child: const SizedBox(height: 1, width: double.infinity)),
        Material(color: Color(data['background'] as int), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: manga ? 10 : 5),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              chapter('previous'),
              Expanded(child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  trackShape: const RectangularSliderTrackShape(),
                  trackHeight: 2, activeTrackColor: accent, thumbColor: accent,
                  inactiveTrackColor: color.withValues(alpha: .2),
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  value: position.toDouble(), max: max.toDouble(),
                  onChangeStart: (_) => _seekContext = data['seekContext'] as List?,
                  onChanged: (value) {
                    final index = value.round();
                    if (manga && index != (_drag ?? position)) _channel.invokeMethod<void>('seekTo', index);
                    setState(() => _drag = index);
                  },
                  onChangeEnd: (value) {
                    setState(() {
                      _drag = null;
                      _released = value.round();
                    });
                    if (!manga) _seek(value.round());
                    _seekContext = null;
                  },
                ),
              )),
              chapter('next'),
            ])),
          if (!manga) Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final key in ['catalog', 'aloud', 'style', 'settings']) action(key),
          ]),
        ])),
      ],
    ));
    return ReaderMenuOverlay(data: data, controls: controls, channel: _channel);
  }
}
