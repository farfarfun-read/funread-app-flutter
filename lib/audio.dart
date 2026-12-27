import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/audio');

class AudioScreen extends StatefulWidget {
  const AudioScreen({super.key});

  @override
  State<AudioScreen> createState() => _AudioState();
}

class _AudioState extends State<AudioScreen> {
  Map? _config;
  final Map _values = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'update') {
        final changes = call.arguments as Map;
        setState(() {
          _values.addAll(changes);
        });
      }
    });
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      _values.addAll({...Map<Object?, Object?>.from(config['values']), ..._values});
      final fallback = await _channel.invokeMethod<Uint8List>('artwork');
      if (!mounted) return;
      config['fallback'] = fallback;
      await Future.wait([
        if (fallback != null) precacheImage(MemoryImage(fallback), context),
        for (final icon in (config['icons'] as Map).values)
          precacheImage(MemoryImage(icon), context),
        if (_values['cover'] != null) precacheImage(MemoryImage(_values['cover']), context),
      ]);
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<int?> _send(String action, [Object? value]) async {
    try {
      final result = await _channel.invokeMethod(action, value);
      return action == 'timer' ? result as int? : null;
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
      return null;
    }
  }

  Future<void> _menu() async {
    try {
      final state = await _channel.invokeMapMethod<String, bool>('menu');
      if (!mounted || state == null) return;
      final labels = _config!['labels'];
      final screen = MediaQuery.sizeOf(context);
      final top = MediaQuery.paddingOf(context).top;
      final choice = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(screen.width, top, 0, screen.height - top),
        color: Color(_config!['card'] ?? _config!['background']),
        items: [
          for (final key in [if (state['login'] == true) 'login', 'copyUrl', 'editSource', 'wakeLock', 'log'])
            PopupMenuItem(value: key, child: Row(children: [
              Expanded(child: Text(labels[key], style: TextStyle(color: Color(_config!['text'])))),
              if (key == 'wakeLock') IgnorePointer(child: Checkbox(value: state[key] == true, onChanged: (_) {})),
            ])),
        ],
      );
      if (mounted && choice != null) await _send(choice);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (_config == null) return const SizedBox.shrink();
    return AudioView(config: _config!, values: {..._values}, send: _send, menu: _menu);
  }
}

class AudioView extends StatefulWidget {
  const AudioView({super.key, required this.config, required this.values, required this.send, required this.menu});
  final Map config, values;
  final Future<int?> Function(String, [Object?]) send;
  final VoidCallback menu;

  @override
  State<AudioView> createState() => _AudioViewState();
}

class _AudioViewState extends State<AudioView> {
  int? _drag;
  Map get _values => widget.values;

  @override
  void didUpdateWidget(AudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.values['track'] != _values['track']) _drag = null;
  }

  Future<void> _send(String action, [Object? value]) async {
    final minutes = await widget.send(action, value);
    if (action == 'timer' && mounted && minutes != null) _timer(minutes.clamp(0,180));
  }

  Widget _seekBar(Slider slider) => SizedBox(height: 25, child: SliderTheme(
    data: SliderThemeData(
      trackHeight: 2,
      trackShape: const RectangularSliderTrackShape(),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      tickMarkShape: SliderTickMarkShape.noTickMark,
    ),
    child: slider,
  ));

  void _timer(int minutes) {
    final config = widget.config;
    final String template = config['labels']['minutes'];
    showGeneralDialog<void>(
      context: context, barrierDismissible: true, barrierColor: Colors.transparent,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: Duration.zero,
      pageBuilder: (_, animation, secondary) => Align(alignment: Alignment.bottomCenter,
        child: Padding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 56), child: Material(
          color: Color(config['card'] ?? config['background']), borderRadius: BorderRadius.circular(14),
          child: StatefulBuilder(builder: (_, refresh) => Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(template.replaceFirst('%d', '$minutes'), style: TextStyle(color: Color(config['secondary']))),
              _seekBar(Slider(value: minutes.toDouble(), max: 180, divisions: 180, activeColor: Color(config['accent']),
                onChanged: (v) {
                  refresh(() => minutes = v.round());
                  _send('minutes', minutes);
                })),
            ]),
          )),
        )),
      ),
    );
  }

  String _time(int ms) {
    final s = ms ~/ 1000;
    String two(int n) => n.toString().padLeft(2, '0');
    return "${s >= 3600 ? '${s ~/ 3600}:' : ''}${two(s ~/ 60 % 60)}:${two(s % 60)}";
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final labels = c['labels'], icons = c['icons'];
    final cover = _values['cover'] ?? c['fallback'];
    final int? track = _values['track'];
    final int duration = _values['duration'] ?? 0;
    final max = duration > 0 ? duration.toDouble() : 0.0;
    double position(int? ms) => (ms ?? 0).clamp(0, max).toDouble();
    final accent = Color(c['accent']);
    final playing = _values['playing'] == true;
    final play = playing ? 'pause' : 'play';
    final int minutes = _values['minutes'] ?? 0;
    Widget icon(String key, [Color color = Colors.white, double size = 24]) =>
        icons[key] is IconData ? Icon(icons[key], color: color, size: size) :
        Image.memory(icons[key], width: size, height: size, fit: BoxFit.contain,
          color: color, excludeFromSemantics: true);
    Widget button(String action) {
      final enabled = _values[action] != false;
      final String key = action == 'mode' ? _values['mode'] ?? 'LIST_END_STOP' : action;
      return SizedBox.square(dimension: 46, child: IconButton(
        padding: const EdgeInsets.all(5), iconSize: 36, tooltip: labels[action],
        icon: icon(key, enabled ? Colors.white : Colors.white38, 36),
        onPressed: enabled ? () => _send(action) : null,
      ));
    }
    Widget badge(Widget child) => Container(
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(6)),
      padding: const EdgeInsets.symmetric(horizontal: 6), child: child,
    );
    return Material(type: MaterialType.transparency, textStyle: const TextStyle(color: Colors.white, fontSize: 14),
      child: Stack(fit: StackFit.expand, children: [
        ColoredBox(color: Color(c['background'])),
        if (cover != null)
          ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
            child: Image.memory(cover, gaplessPlayback: true, fit: BoxFit.cover, excludeFromSemantics: true)),
        const ColoredBox(color: Color(0x50000000)),
        SafeArea(child: Column(children: [
          SizedBox(height: 56, child: Row(children: [
            BackButton(color: Colors.white, onPressed: () => _send('back')),
            const SizedBox(width: 24),
            Expanded(child: Text(_values['book'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500))),
            if (labels['changeSource'] != null) IconButton(tooltip: labels['changeSource'], icon: icon('changeSource'), onPressed: () => _send('changeSource')),
            IconButton(tooltip: labels['more'], icon: const Icon(Icons.more_vert, color: Colors.white), onPressed: widget.menu),
          ])),
          Expanded(child: Stack(children: [
            if (cover != null)
              Positioned.fill(bottom: 100, child: Center(child: Container(
                width: 260, height: 260, foregroundDecoration: BoxDecoration(shape: BoxShape.circle,
                  border: Border.all(color: accent, width: 2)),
                child: ClipOval(child: Image.memory(cover, gaplessPlayback: true, fit: BoxFit.cover, semanticLabel: labels['cover'])),
              ))),
            Positioned(top: 16, left: 16, right: 16, child: Row(children: [
              if (minutes > 0) badge(Row(children: [icon('timer'), Text('${minutes}m')])),
              const Spacer(),
              if (_values['speed'] != null) badge(Text("${(_values['speed'] as double).toStringAsFixed(1)}X")),
            ])),
            Align(alignment: Alignment.bottomCenter, child: SingleChildScrollView(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsetsDirectional.only(start: 16), child: button('mode')),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Center(child: Text(_values['title'] ?? '', textAlign: TextAlign.center))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
                  Text(_time(_drag ?? _values['position'] ?? 0)),
                  Expanded(child: _seekBar(Slider(
                    key: ValueKey(track), max: max, activeColor: accent, inactiveColor: Colors.white24,
                    secondaryTrackValue: position(_values['buffer']), secondaryActiveColor: Colors.white54,
                    value: position(_drag ?? _values['position']),
                    semanticFormatterCallback: (value) => _time(value.round()),
                    onChanged: (v) {
                      if (track == _values['track']) setState(() => _drag = v.round());
                    },
                    onChangeEnd: (v) {
                      if (track != _values['track']) return;
                      final ms = v.round();
                      setState(() {
                        _drag = null;
                        _values['position'] = ms;
                      });
                      _send('seek', {'track': track, 'position': ms});
                    },
                  ))),
                  Text(_time(duration)),
                ])),
                SizedBox(height: 76, child: LayoutBuilder(builder: (_, box) => ClipRect(child: OverflowBox(
                  alignment: AlignmentDirectional.centerStart, minWidth: 364,
                  maxWidth: math.max(364.0, box.maxWidth),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(children: [
                      button('timer'), const Spacer(), button('slower'), const Spacer(), button('prev'),
                      SizedBox.square(dimension: 76, child: Stack(alignment: Alignment.center, children: [
                        Material(color: Colors.white, elevation: 2, shape: const CircleBorder(), child: Tooltip(
                          message: labels[play], triggerMode: TooltipTriggerMode.manual,
                          child: InkWell(customBorder: const CircleBorder(), onTap: () => _send(play),
                            onLongPress: () => _send('stop'), child: SizedBox.square(dimension: 56,
                              child: Center(child: icon(play, Colors.black)))),
                        )),
                        if (_values['loading'] == true) Positioned.fill(child: IgnorePointer(
                          child: CircularProgressIndicator(color: accent))),
                      ])),
                      button('next'), const Spacer(), button('faster'), const Spacer(), button('chapters'),
                    ]),
                  ),
                )))),
              ],
            ))),
          ])),
        ])),
      ]),
    );
  }
}
