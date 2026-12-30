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
      return ReaderBackgroundControls(
        config: config, contentKey: _content, name: _edited,
        preview: (i) => _channel.invokeMethod<Uint8List>('preview', i),
        action: (key, value) async {
          if (key == 'edit') return _input(config, false);
          if (key == 'restore') return _restore(config);
          if (key == 'dark' || key == 'underline' || key == 'alpha') {
            setState(() => config[key] = value);
          }
          await _channel.invokeMethod(key, value);
        },
      );
    },
  );
}

class ReaderBackgroundControls extends StatefulWidget {
  const ReaderBackgroundControls({
    super.key, required this.config, required this.action, required this.preview, this.contentKey, this.name,
  });

  final Map config;
  final Future<void> Function(String, Object?) action;
  final Future<Uint8List?> Function(int) preview;
  final Key? contentKey;
  final String? name;

  @override
  State<ReaderBackgroundControls> createState() => _ReaderBackgroundControlsState();
}

class _ReaderBackgroundControlsState extends State<ReaderBackgroundControls> {
  final _previews = <int, Future<Uint8List?>>{};

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final labels = config['labels'];
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    final secondary = Color(config['secondary']);
    final images = config['images'] as List;
    final name = config['name'] as String;
    Widget graphic(String key, double size, Color tint, [String? label]) {
      final data = config['icons']?[key];
      if (data != null) {
        return Image.memory(data, fit: BoxFit.contain, width: size, height: size, color: tint, semanticLabel: label);
      }
      final icon = key == 'delete' ? 'clear_all' : key;
      return Image.asset('assets/navigation/$icon.png', fit: BoxFit.contain,
          filterQuality: key == 'image' ? FilterQuality.medium : FilterQuality.low,
          width: size, height: size, color: tint, semanticLabel: label);
    }
    Widget icon(String key) => SizedBox.square(dimension: key == 'edit' ? 20 : 36, child: IconButton(
      tooltip: labels[key], padding: EdgeInsets.zero,
      icon: graphic(key, key == 'edit' ? 20 : 36, key == 'edit' ? secondary : text),
      onPressed: () => widget.action(key, null),
    ));
    Widget colorButton(String key) => Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Tooltip(message: labels[key], excludeFromSemantics: true, child: OutlinedButton(
        style: OutlinedButton.styleFrom(foregroundColor: text, side: BorderSide(color: text),
          padding: const EdgeInsets.all(6), minimumSize: const Size(0, 34),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, letterSpacing: 0),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap, shape: const RoundedRectangleBorder()),
        onPressed: () => widget.action(key, null),
        child: Text(labels[key], maxLines: 1, overflow: TextOverflow.ellipsis),
      )),
    ));
    Widget toggle(String key) {
      void change(bool value) {
        widget.action(key, value);
      }
      return MergeSemantics(child: InkWell(onTap: () => change(!config[key]), child: Row(children: [
        Expanded(child: Text(labels[key])),
        SizedBox(width: 46, height: 34, child: Switch(value: config[key],
          activeThumbColor: accent, onChanged: change)),
      ])));
    }
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']), textStyle: TextStyle(color: text, fontSize: 14, letterSpacing: 0),
      child: SingleChildScrollView(child: Padding(key: widget.contentKey, padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ConstrainedBox(constraints: const BoxConstraints(minHeight: 36), child: Row(children: [
            Expanded(child: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(labels['name'], style: const TextStyle(fontSize: 16)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(widget.name ?? (name.trim().isEmpty ? '文字' : name),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: secondary))),
                const SizedBox(width: 6), icon('edit'),
              ]),
            ])),
            InkWell(onTap: () => widget.action('restore', null), child: Padding(padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(labels['restore']))),
          ])),
          toggle('dark'),
          if (config['comic'] != true) toggle('underline'),
          Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: LayoutBuilder(builder: (_, size) {
            final colors = [colorButton('textColor'), colorButton('bgColor')];
            final tools = [
              for (final key in ['import', 'export', 'delete'])
                Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: icon(key)),
            ];
            // Reserve two characters and an ellipsis before placing the tools alongside the labels.
            final labelWidth = 24 + 3 * MediaQuery.textScalerOf(context).scale(14);
            if (size.maxWidth >= 2 * labelWidth + tools.length * 48) return Row(children: [...colors, ...tools]);
            return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(children: colors), const SizedBox(height: 6), Wrap(children: tools),
            ]);
          })),
          Text(labels['alpha'], style: const TextStyle(height: 22 / 14)),
          SliderTheme(data: SliderTheme.of(context).copyWith(
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
            trackHeight: 2, trackShape: const RectangularSliderTrackShape(),
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ), child: SizedBox(height: 36, child: Slider(max: 100, divisions: 100, activeColor: accent,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              value: (config['alpha'] as int).toDouble(),
              semanticFormatterCallback: (v) => '${labels['alpha']} ${v.round()}',
              onChanged: (v) => widget.action('alpha', v.round()),
              onChangeEnd: (_) => widget.action('release', null),
          ))),
          Text(labels['images'], style: const TextStyle(height: 22 / 14)),
          SizedBox(height: 100, child: ListView.builder(scrollDirection: Axis.horizontal,
            itemExtent: 66, itemCount: images.length + 1,
            itemBuilder: (context, i) => InkWell(
              onTap: () => i == 0 ? widget.action('image', null) : widget.action('background', i - 1),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: i == 0 ? graphic('image', 62, text, labels['image'])
                    : FutureBuilder<Uint8List?>(
                        future: _previews.putIfAbsent(i, () => widget.preview(i - 1)),
                        builder: (_, preview) => preview.hasData
                          ? Image.memory(preview.data!, fit: BoxFit.cover, cacheWidth: 200)
                          : const SizedBox.shrink())),
                  Text(i == 0 ? labels['image'] : images[i - 1], maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                    semanticsLabel: i == 0 ? '' : null,
                    style: TextStyle(color: secondary, height: 22 / 14)),
                ])),
            ))),
        ]))),
    ));
  }
}
