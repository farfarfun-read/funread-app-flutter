import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ReaderBackground extends StatefulWidget {
  const ReaderBackground({super.key});

  @override
  State<ReaderBackground> createState() => _ReaderBackgroundState();
}

class _ReaderBackgroundState extends State<ReaderBackground> {
  static const _channel = MethodChannel('funread/readerBackground');
  final _config = _channel.invokeMapMethod('config');
  final _previews = <int, Future<Uint8List?>>{};
  final _content = GlobalKey();
  int _height = 0;
  String? _edited;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      final config = await _config;
      if (mounted && config != null && call.method == 'url') _input(config, true);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _input(Map config, bool url) async {
    final labels = config['labels'];
    final result = await _channel.invokeMethod<String>('pickOption', {
      'title': url ? '输入地址' : labels['name'],
      'initial': url ? '' : config['name'],
      if (!url) 'hint': 'name',
    });
    if (!mounted || result == null) return;
    if (!url) setState(() => _edited = config['name'] = result);
    await _channel.invokeMethod(url ? 'url' : 'edit', result);
  }

  Future<void> _restore(Map config) async {
    final presets = config['presets'] as List;
    final choice = await _channel.invokeMethod<int>('pickOption', {'title': '选择预设布局', 'items': presets});
    if (!mounted || choice == null) return;
    final state = await _channel.invokeMapMethod('restore', choice);
    if (!mounted || state == null) return;
    setState(() {
      _edited = null;
      config.addAll(state);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _content.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod('height', height);
        }
      });
      final labels = config['labels'];
      final text = Color(config['text']);
      final accent = Color(config['accent']);
      final secondary = Color(config['secondary']);
      final images = config['images'] as List;
      final name = config['name'] as String;
      Widget icon(String key) => SizedBox.square(dimension: key == 'edit' ? 20 : 36, child: IconButton(
        tooltip: labels[key], padding: EdgeInsets.zero,
        icon: Image.memory(config['icons'][key], fit: BoxFit.contain,
          width: key == 'edit' ? 18 : 36, height: key == 'edit' ? 18 : 36,
          color: key == 'edit' ? secondary : text),
        onPressed: () => key == 'edit' ? _input(config, false) : _channel.invokeMethod(key),
      ));
      Widget colorButton(String key) => Expanded(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: text, side: BorderSide(color: text),
            padding: const EdgeInsets.all(6), minimumSize: const Size(0, 31),
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, letterSpacing: 0),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap, shape: const RoundedRectangleBorder()),
          onPressed: () => _channel.invokeMethod(key),
          child: Text(labels[key], maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ));
      Widget toggle(String key) {
        void change(bool value) {
          setState(() => config[key] = value);
          _channel.invokeMethod(key, value);
        }
        return MergeSemantics(child: InkWell(onTap: () => change(!config[key]), child: Row(children: [
          Expanded(child: Text(labels[key])),
          SizedBox(width: 38, height: 32, child: Switch(value: config[key],
            activeThumbColor: accent, onChanged: change)),
        ])));
      }
      return ReaderTheme(config: config, child: Material(
        color: Color(config['background']), textStyle: TextStyle(color: text, fontSize: 14),
        child: SingleChildScrollView(child: Padding(key: _content, padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ConstrainedBox(constraints: const BoxConstraints(minHeight: 34), child: Row(children: [
              Text(labels['name'], style: const TextStyle(fontSize: 16)), const SizedBox(width: 6),
              Expanded(child: Row(children: [
                Flexible(child: Text(_edited ?? (name.trim().isEmpty ? '文字' : name),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: secondary))),
                const SizedBox(width: 6), icon('edit'),
              ])),
              InkWell(onTap: () => _restore(config), child: Padding(padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(labels['restore']))),
            ])),
            toggle('dark'),
            if (config['comic'] != true) toggle('underline'),
            Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              colorButton('textColor'), colorButton('bgColor'),
              for (final key in ['import', 'export', 'delete'])
                Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: icon(key)),
            ])),
            Text(labels['alpha'], style: const TextStyle(height: 19 / 14)),
            SliderTheme(data: SliderTheme.of(context).copyWith(
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
              trackHeight: 2, trackShape: const RectangularSliderTrackShape(),
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ), child: SizedBox(height: 36, child: Slider(max: 100, divisions: 100, activeColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                value: (config['alpha'] as int).toDouble(),
                semanticFormatterCallback: (v) => '${labels['alpha']} ${v.round()}',
                onChanged: (v) {
                  setState(() => config['alpha'] = v.round());
                  _channel.invokeMethod('alpha', v.round());
                },
                onChangeEnd: (_) => _channel.invokeMethod('release'),
            ))),
            Text(labels['images'], style: const TextStyle(height: 19 / 14)),
            SizedBox(height: 100, child: ListView.builder(scrollDirection: Axis.horizontal,
              itemExtent: 66, itemCount: images.length + 1,
              itemBuilder: (context, i) => InkWell(
                onTap: () => i == 0 ? _channel.invokeMethod('image') : _channel.invokeMethod('background', i - 1),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: i == 0 ? Image.memory(config['icons']['image'], color: text, fit: BoxFit.contain,
                        semanticLabel: labels['image'])
                      : FutureBuilder<Uint8List?>(
                          future: _previews.putIfAbsent(i, () => _channel.invokeMethod<Uint8List>('preview', i - 1)),
                          builder: (_, preview) => preview.hasData
                            ? Image.memory(preview.data!, fit: BoxFit.cover, cacheWidth: 200)
                            : const SizedBox.shrink())),
                    Text(i == 0 ? labels['image'] : images[i - 1], maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: secondary)),
                  ])),
              ))),
          ]))),
      ));
    },
  );
}
