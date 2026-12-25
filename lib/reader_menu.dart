import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'manga_menu.dart';
import 'reader_theme.dart';

class ReaderMenuPanel extends StatefulWidget {
  const ReaderMenuPanel({super.key});

  @override
  State<ReaderMenuPanel> createState() => _ReaderMenuState();
}

class _ReaderMenuState extends State<ReaderMenuPanel> {
  static const _channel = MethodChannel('funread/readerMenu');
  late final Future<Map?> _config;
  final _content = GlobalKey();
  final _state = <Object?, Object?>{};
  int _height = 0;
  int? _drag;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _config = _load().whenComplete(binding.allowFirstFrame);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'dismissPicker' && mounted) {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
      }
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
    final manga = data['manga'] == true;
    final labels = data['labels'] as Map;
    final color = Color(data['text'] as int);
    final accent = Color(data['accent'] as int);
    final max = data['max'] as int;
    final position = (_drag ?? data['position'] as int).clamp(0, max);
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
    if (!manga) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _content.currentContext?.size?.height.ceil();
        if (height != null && _height != height) {
          _height = height;
          _channel.invokeMethod<void>('height', height);
        }
      });
    }
    final controls = SingleChildScrollView(child: Column(
      key: _content, mainAxisSize: MainAxisSize.min, children: [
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
                  onChangeStart: (_) => _channel.invokeMethod<void>('seekStart'),
                  onChanged: (value) {
                    final index = value.round();
                    if (manga && index != (_drag ?? position)) _channel.invokeMethod<void>('seekTo', index);
                    setState(() => _drag = index);
                  },
                  onChangeEnd: (value) {
                    setState(() {
                      _drag = null;
                      _state['position'] = value.round();
                    });
                    _channel.invokeMethod<void>('seek', value.round());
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
    if (manga) return MangaMenu(data: data, controls: controls, channel: _channel);
    return controls;
  });
}
