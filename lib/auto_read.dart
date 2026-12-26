import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class AutoReadPanel extends StatefulWidget {
  const AutoReadPanel({super.key}) : aloud = false;
  const AutoReadPanel.aloud({super.key}) : aloud = true;
  final bool aloud;

  @override
  State<AutoReadPanel> createState() => _AutoReadPanelState();
}

class _AutoReadPanelState extends State<AutoReadPanel> {
  late final _channel = MethodChannel(widget.aloud ? 'funread/readAloud' : 'funread/autoRead');
  Map? _config;
  int _speed = 1;
  int _timer = 0;
  bool _follow = false, _paused = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.aloud) {
      _channel.setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'paused') setState(() => _paused = call.arguments);
        if (call.method == 'timer') setState(() => _timer = (call.arguments as int).clamp(0, 180));
      });
    }
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  @override
  void dispose() {
    if (widget.aloud) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      if (widget.aloud) {
        _timer = (config['timer'] as int).clamp(0, 180);
        _follow = config['follow'];
        _paused = config['paused'];
      }
      await Future.wait([
        for (final bytes in (config['icons'] as Map).values)
          precacheImage(MemoryImage(bytes), context),
      ]);
      if (!mounted) return;
      setState(() {
        _config = config;
        _speed = widget.aloud ? (config['speed'] as int).clamp(0, 45) : config['speed'];
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _send(String action, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(action, argument);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _presets() async {
    const times = [0, 5, 10, 15, 30, 60, 90, 180];
    try {
      final index = await _channel.invokeMethod<int>('pickOption', {
        'title': '设定时间', 'items': [for (final time in times) '$time 分钟'],
      });
      if (mounted && index != null && index >= 0 && index < times.length) {
        await _send('timer', times[index]);
      }
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _speech(Map config, Color fg) {
    final labels = config['labels'];
    final accent = Color(config['accent']);
    String minutes(int value) => (labels['timer'] as String).replaceFirst('%d', '$value');
    Widget button(String action, {bool enabled = true, double width = 30}) => SizedBox(
      width: width, height: 30, child: IconButton(
        tooltip: labels[action], padding: EdgeInsets.zero, iconSize: 30,
        icon: ImageIcon(MemoryImage(config['icons'][action]), color: fg, size: 30),
        onPressed: !enabled ? null : () {
          if (action == 'reduce') setState(() => _speed = (_speed - 1).clamp(0, 45));
          if (action == 'add') setState(() => _speed = (_speed + 1).clamp(0, 45));
          _send(action, action == 'saveTimer' ? _timer : null);
        },
      ),
    );
    Widget chapter(String action) => Expanded(child: InkWell(
      onTap: () => _send(action),
      child: Center(child: Text(labels[action], textAlign: TextAlign.center)),
    ));
    void follow(bool value) {
      setState(() => _follow = value);
      _send('follow', value);
    }
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
        trackHeight: 2, inactiveTrackColor: fg.withValues(alpha: .2),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackShape: const RectangularSliderTrackShape(),
      ),
      child: Column(children: [
        ConstrainedBox(constraints: const BoxConstraints(minHeight: 40), child: Row(children: [
          chapter('prev'),
          for (final action in ['back', _paused ? 'play' : 'pause', 'stop', 'forward'])
            button(action, width: 46),
          chapter('next'),
        ])),
        Padding(padding: const EdgeInsets.all(6), child: Row(children: [
          button('saveTimer'),
          Expanded(child: SizedBox(height: 30, child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            value: _timer.toDouble(), max: 180, divisions: 180, activeColor: accent,
            semanticFormatterCallback: (v) => '${labels['saveTimer']} ${minutes(v.round())}',
            onChanged: (v) => setState(() => _timer = v.round()),
            onChangeEnd: (v) => _send('timer', v.round()),
          ))),
          Semantics(button: true, child: InkWell(onTap: _presets, child: Text(minutes(_timer)))),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 43),
          child: Row(children: [
            Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(labels['speed']),
              if (!_follow) Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(((_speed + 5) / 10).toStringAsFixed(1))),
            ])),
            Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: InkWell(
              onTap: () => follow(!_follow), child: Text(labels['follow'], textAlign: TextAlign.end),
            ))),
            SizedBox(width: 44, child: Theme(
              data: ThemeData(useMaterial3: false, brightness: readerBrightness(Color(config['bar']))),
              child: Switch(value: _follow, onChanged: follow, activeThumbColor: accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
            )),
          ]),
        )),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Row(children: [
          button('reduce', enabled: !_follow && _speed > 0),
          Expanded(child: SizedBox(height: 30, child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            value: _speed.clamp(0, 45).toDouble(), max: 45, divisions: 45, activeColor: accent,
            semanticFormatterCallback: (v) => ((v + 5) / 10).toStringAsFixed(1),
            onChanged: _follow ? null : (v) => setState(() => _speed = v.round()),
            onChangeEnd: _follow ? null : (v) => _send('speed', v.round()),
          ))),
          button('add', enabled: !_follow && _speed < 45),
        ])),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_failed) return Material(child: Center(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh))));
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final fg = Color(config['foreground']);
    return Material(
      color: Color(config['bar']),
      textStyle: TextStyle(fontSize: 14, height: 1.5, color: fg, letterSpacing: 0),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.aloud) _speech(config, fg) else ...[
          Padding(padding: const EdgeInsets.all(8), child: DefaultTextStyle.merge(
            style: const TextStyle(height: 19 / 14),
            child: Row(children: [
              Expanded(child: Text(labels['speed'])), Text('${_speed}s'),
            ]),
          )),
          SizedBox(height: 24, child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
              trackHeight: 2, inactiveTrackColor: fg.withValues(alpha: .15),
              tickMarkShape: SliderTickMarkShape.noTickMark,
              trackShape: const RectangularSliderTrackShape(),
            ),
            child: Slider(
              min: 1, max: 120, divisions: 119, value: _speed.toDouble(),
              padding: const EdgeInsets.symmetric(horizontal: 31),
              activeColor: Color(config['accent']),
              semanticFormatterCallback: (v) => '${v.round()}s',
              onChanged: (v) => setState(() => _speed = v.round()),
              onChangeEnd: (v) => _send('speed', v.round()),
            ),
          )),
          ],
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final action in ['toc', 'menu', widget.aloud ? 'background' : 'stop', 'setting'])
              InkWell(
                onTap: () => _send(action),
                child: SizedBox(width: widget.aloud ? 60 : 50, height: widget.aloud ? 46 : 50, child: Column(children: [
                  Expanded(child: Center(child: ImageIcon(MemoryImage(config['icons'][action]),
                    size: widget.aloud ? 20 : 22, color: fg))),
                  const SizedBox(height: 3),
                  if (widget.aloud)
                    middleEllipsis(labels[action], TextStyle(color: fg, fontSize: 12, height: 1.5, letterSpacing: 0))
                  else
                    Text(labels[action], textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.clip,
                      style: const TextStyle(fontSize: 12, height: 1.5)),
                  const SizedBox(height: 7),
                ])),
              ),
          ]),
        ]),
      ),
    );
  }
}
