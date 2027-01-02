import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'manga_settings.dart';
import 'read_style.dart';

class ReaderLayoutPanel extends StatefulWidget {
  const ReaderLayoutPanel({super.key, bool tips = false}) : page = tips ? 'tips' : 'padding';
  const ReaderLayoutPanel.manga({super.key}) : page = 'mangaFilter';
  const ReaderLayoutPanel.style({super.key}) : page = 'readStyle';
  final String page;
  bool get manga => page == 'mangaFilter';
  bool get tips => page == 'tips';
  bool get style => page == 'readStyle';

  @override
  State<ReaderLayoutPanel> createState() => _ReaderLayoutPanelState();
}

class _ReaderLayoutPanelState extends State<ReaderLayoutPanel> {
  final _content = GlobalKey();
  int _height = 0;
  Map? _config;
  bool _failed = false;
  late List<int> _values;
  late final _channel = MethodChannel('funread/${widget.page}');

  int _max(int i) => _config!['limits'][i] as int;

  @override
  void initState() {
    super.initState();
    if (widget.tips) {
      _channel.setMethodCallHandler((call) async {
        if (mounted && _config != null && call.method == 'choices') {
          setState(() => _config!['choices'] = call.arguments);
        }
      });
    }
    _load();
  }

  @override
  void dispose() {
    if (widget.tips) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      if (widget.manga && config['saved'] != null) {
        final colors = mangaColors(config['saved']);
        config['values'] = colors;
        await _channel.invokeMethod('draft', mangaColorJson(colors));
        if (!mounted) return;
      }
      setState(() {
        _config = config;
        final values = config['values'] as List;
        _values = List.generate(values.length, (i) => (values[i] as int).clamp(0, _max(i)));
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _commit(int i, int value) {
    setState(() => _values[i] = value.clamp(0, _max(i)));
    if (widget.manga && _config!['saved'] != null) {
      _channel.invokeMethod('preview', {'color': mangaColorJson(_values), 'brightness': _values.first});
      return;
    }
    _channel.invokeMethod('edge', {'index': i, 'value': _values[i]});
  }

  Widget _edge(int i, [String? label]) {
    final config = _config!;
    final labels = config['labels'];
    final title = label ?? labels[widget.tips ? const ['size', 'top', 'bottom'][i] : const ['top', 'bottom', 'left', 'right'][i % 4]];
    return readingSlider(config, title, _values[i], _max(i), (n) => _commit(i, n),
        styleIndex: widget.style ? i : null, drag: (n) => setState(() => _values[i] = n));
  }

  Future<void> _styleAction(String key, Object? value) async {
    try {
      final state = await _channel.invokeMapMethod(key, value);
      if (!mounted || state == null) return;
      setState(() {
        _config!.addAll(state);
        if (key == 'share' || key == 'select') {
          _values = List.generate(4, (i) => (state['values'][i] as int).clamp(0, _max(i)));
        }
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _choose(String field, int? slot) async {
    final config = _config!;
    final options = config['options'][field] as List;
    final index = await _channel.invokeMethod<int>('pickOption', {'items': options});
    if (index == null || !mounted) return;
    try {
      final choices = await _channel.invokeMapMethod('select', {
        'field': field, 'index': slot == null ? index : tipOrder[index], 'slot': ?slot,
      });
      if (mounted && choices != null) setState(() => config['choices'] = choices);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _manga(Map config) {
    final labels = config['labels'];
    final epaper = _values.length == 1;
    final channels = epaper ? [labels['threshold']] : [labels['brightness'], 'R', 'G', 'B', 'A'];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(labels[epaper ? 'epaper' : 'color'],
        style: TextStyle(fontSize: 18, height: 1.4, color: Color(config['accent'])))),
      for (final (i, title) in channels.indexed) _edge(i, title),
    ]);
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
      textStyle: TextStyle(fontSize: 14, height: widget.tips ? 1.4 : null, color: Color(config['text'])),
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          trackHeight: 2, inactiveTrackColor: Color(config['text']).withValues(alpha: .2),
          tickMarkShape: SliderTickMarkShape.noTickMark,
          trackShape: const RectangularSliderTrackShape(),
        ),
        child: SingleChildScrollView(child: Padding(
          key: _content, padding: EdgeInsets.all(widget.style ? 0 : widget.tips || widget.manga ? 16 : 10),
          child: widget.style ? ReadStyleControls(config: config, onAction: _styleAction,
            preview: (i) => _channel.invokeMethod<Uint8List>('preview', i),
            sliders: [for (final (i, key) in const ['size', 'letters', 'lines', 'paragraphs'].indexed)
              _edge(i, config['labels'][key])],
          ) : widget.manga ? _manga(config) : widget.tips ? readingTipControls(config, _edge, (value) {
            setState(() => config['mode'] = value);
            _channel.invokeMethod('mode', value);
          }, _choose) : Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (section, key) in const ['header', 'body', 'footer'].indexed) ...[
              readingPaddingHeading(config, key, (value) {
                setState(() => config[key] = value);
                _channel.invokeMethod(key, value);
              }),
              for (var edge = 0; edge < 4; edge++) _edge(4 * section + edge),
            ],
          ]),
        )),
      ),
    );
  }
}

// Resource menu order differs from the persisted slot numbers.
const tipOrder = [0, 7, 1, 2, 3, 10, 4, 5, 11, 6, 8, 9];
Widget readingTipControls(Map config, Widget Function(int) edge, ValueChanged<int> change,
    void Function(String, int?) choose) {
  Widget choiceRow(String label, String field, [int? slot]) {
    final choice = config['choices'][field];
    final options = config['options'][field] as List;
    final value = (slot == null ? choice : choice[slot]) as int;
    final String title = switch (field) {
      'slots' => options[tipOrder.indexOf(value).clamp(0, tipOrder.length - 1)],
      'color' when value == 0 => options.first,
      'dividerColor' when value == -1 || value == 0 => options[value + 1],
      'color' || 'dividerColor' => '#${value.toUnsigned(32).toRadixString(16)}',
      _ => value >= 0 && value < options.length ? options[value] : '',
    };
    return InkWell(
      onTap: () => choose(field, slot),
      child: Padding(padding: const EdgeInsets.fromLTRB(6, 6, 6, 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(config['labels'][label], style: readingControlText),
        const SizedBox(width: 12),
        Flexible(child: Text(title, textAlign: TextAlign.end, style: readingControlText)),
      ])),
    );
  }
  final accent = Color(config['accent']);
  final labels = config['labels'];
  Widget heading(String key) => Padding(
    padding: const EdgeInsets.only(bottom: 1),
    child: Text(labels[key], style: TextStyle(fontSize: 18, height: 26 / 18, letterSpacing: 0, color: accent)),
  );
  void mode(int? value) {
    if (value != null && value != config['mode']) change(value);
  }
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    heading('title'),
    RadioGroup<int>(
      groupValue: config['mode'], onChanged: mode,
      child: Wrap(children: [
        for (final (index, key) in const ['start', 'center', 'hide'].indexed)
          InkWell(onTap: () => mode(index), child: MergeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(dimension: 32, child: Transform.scale(
              scale: 20 / 18, child: Radio<int>(value: index, activeColor: accent),
            )),
            Padding(padding: const EdgeInsets.all(3), child: Text(labels[key], style: readingControlText)),
          ]))),
      ]),
    ),
    for (var i = 0; i < 3; i++) Padding(padding: const EdgeInsets.all(3), child: edge(i)),
    for (final (section, key) in const ['header', 'footer'].indexed) ...[
      heading(key),
      choiceRow('visibility', key),
      for (final (i, side) in const ['left', 'middle', 'right'].indexed)
        choiceRow(side, 'slots', 3 * section + i),
    ],
    heading('both'),
    choiceRow('color', 'color'),
    choiceRow('dividerColor', 'dividerColor'),
  ]);
}
Widget readingPaddingHeading(Map config, String key, ValueChanged<bool> change) {
  final labels = config['labels'];
  final header = key == 'header';
  return Padding(
    padding: EdgeInsets.only(bottom: header ? 10 : 0),
    child: Row(children: [
      // The body and footer titles include their own vertical padding.
      // The header's checkbox determines the row height.
      Expanded(child: Padding(
        padding: header ? EdgeInsets.zero : const EdgeInsets.only(top: 10, bottom: 11),
        child: Text(labels[key], style: TextStyle(
          fontSize: 18, height: (header ? 24 : 26) / 18, letterSpacing: 0, color: Color(config['accent']),
        )),
      )),
      if (key != 'body') ...[
        Text(labels['line'], style: readingControlText.copyWith(color: Color(config['secondary']))),
        SizedBox.square(dimension: 32, child: Transform.scale(
          scale: 20 / 18,
          child: Checkbox(
            shape: const CircleBorder(),
            fillColor: WidgetStatePropertyAll(Color(config['menu'] ?? config['background'])),
            checkColor: Color(config['accent']),
            side: BorderSide(color: Color(config['stroke'] ?? config['secondary']), width: 2.7),
            semanticLabel: '${labels[key]} ${labels['line']}',
            value: config[key],
            onChanged: (value) {
              if (value != null) change(value);
            },
          ),
        )),
      ],
    ]),
  );
}
