import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/autoRead');

class AutoReadPanel extends StatefulWidget {
  const AutoReadPanel({super.key});

  @override
  State<AutoReadPanel> createState() => _AutoReadPanelState();
}

class _AutoReadPanelState extends State<AutoReadPanel> {
  Map? _config;
  int _speed = 1;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _speed = config['speed'];
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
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
      textStyle: TextStyle(fontSize: 14, height: 1.5, color: fg),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(8), child: Row(children: [
            Expanded(child: Text(labels['speed'])), Text('${_speed}s'),
          ])),
          SizedBox(height: 22, child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
              trackHeight: 2, inactiveTrackColor: fg.withValues(alpha: .2),
              tickMarkShape: SliderTickMarkShape.noTickMark,
              trackShape: const RectangularSliderTrackShape(),
            ),
            child: Slider(
              min: 1, max: 120, divisions: 119, value: _speed.toDouble(),
              padding: const EdgeInsets.symmetric(horizontal: 31),
              activeColor: Color(config['accent']),
              semanticFormatterCallback: (v) => '${v.round()}s',
              onChanged: (v) => setState(() => _speed = v.round()),
              onChangeEnd: (v) => _channel.invokeMethod('speed', v.round()),
            ),
          )),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final action in ['toc', 'menu', 'stop', 'setting'])
              InkWell(
                onTap: () => _channel.invokeMethod(action),
                child: SizedBox(width: 50, height: 50, child: Column(children: [
                  Expanded(child: Center(child: ImageIcon(MemoryImage(config['icons'][action]), size: 20, color: fg))),
                  const SizedBox(height: 3),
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
