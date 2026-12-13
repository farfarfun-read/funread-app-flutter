import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/padding');

class ReaderPaddingPanel extends StatefulWidget {
  const ReaderPaddingPanel({super.key});

  @override
  State<ReaderPaddingPanel> createState() => _ReaderPaddingPanelState();
}

class _ReaderPaddingPanelState extends State<ReaderPaddingPanel> {
  final _content = GlobalKey();
  int _height = 0;
  Map? _config;
  bool _failed = false;
  late final List<int> _values;

  int _max(int i) => i == 4 ? 200 : 100;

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
        _values = List.generate(12, (i) => (config['values'][i] as int).clamp(0, _max(i)));
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _commit(int i, int value) {
    setState(() => _values[i] = value.clamp(0, _max(i)));
    _channel.invokeMethod('edge', {'index': i, 'value': _values[i]});
  }

  Widget _edge(int i) {
    final config = _config!;
    final labels = config['labels'];
    final title = labels[const ['top', 'bottom', 'left', 'right'][i % 4]];
    Widget step(String key, int by) => SizedBox.square(dimension: 44, child: IconButton(
      tooltip: labels[key],
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: const EdgeInsets.all(10),
      icon: ImageIcon(MemoryImage(config[key]), color: Color(config['text'])),
      onPressed: () => _commit(i, _values[i] + by),
    ));
    return Row(children: [
      SizedBox(width: 60, child: Tooltip(message: title, child: Text(title, maxLines: 1))),
      step('minus', -1),
      Expanded(child: SizedBox(height: 28, child: Slider(
        activeColor: Color(config['accent']),
        max: _max(i).toDouble(), divisions: _max(i), value: _values[i].toDouble(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        semanticFormatterCallback: (value) => '$title ${value.round()}',
        onChanged: (value) => setState(() => _values[i] = value.round()),
        onChangeEnd: (value) => _commit(i, value.round()),
      ))),
      step('plus', 1),
      SizedBox(width: 60, child: Text('${_values[i]}', textAlign: TextAlign.right)),
    ]);
  }

  Widget _heading(String key) {
    final config = _config!;
    final labels = config['labels'];
    return Padding(
      padding: EdgeInsets.only(top: key == 'header' ? 0 : 10, bottom: 10),
      child: Row(children: [
        Expanded(child: Text(labels[key], style: TextStyle(fontSize: 18, color: Color(config['accent'])))),
        if (key != 'body') ...[
          Text(labels['line'], style: TextStyle(color: Color(config['secondary']))),
          SizedBox.square(dimension: 32, child: Checkbox(
            shape: const CircleBorder(),
            activeColor: Color(config['menu'] ?? config['background']),
            checkColor: Color(config['accent']),
            side: BorderSide(color: Color(config['stroke'] ?? config['secondary'])),
            semanticLabel: '${labels[key]} ${labels['line']}',
            value: config[key],
            onChanged: (value) {
              setState(() => config[key] = value);
              _channel.invokeMethod(key, value);
            },
          )),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_failed) return Material(child: Center(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh))));
    if (config == null) return const SizedBox.shrink();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && height != _height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    return Material(
      color: Color(config['background']),
      textStyle: TextStyle(fontSize: 14, color: Color(config['text'])),
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          trackHeight: 2, inactiveTrackColor: Color(config['text']).withValues(alpha: .2),
          tickMarkShape: SliderTickMarkShape.noTickMark,
          trackShape: const RectangularSliderTrackShape(),
        ),
        child: SingleChildScrollView(child: Padding(
          key: _content, padding: const EdgeInsets.all(10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (section, key) in const ['header', 'body', 'footer'].indexed) ...[
              _heading(key),
              for (var edge = 0; edge < 4; edge++) _edge(4 * section + edge),
            ],
          ]),
        )),
      ),
    );
  }
}
