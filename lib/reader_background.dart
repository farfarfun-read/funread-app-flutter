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
    String value = url ? '' : config['name'];
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(url ? '输入地址' : labels['name']),
      scrollable: true,
      content: TextFormField(initialValue: value,
        decoration: InputDecoration(hintText: url ? null : 'name'),
        onChanged: (input) => value = input),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(labels['cancel'])),
        TextButton(onPressed: () => Navigator.pop(context, value), child: Text(labels['ok'])),
      ],
    ));
    if (!mounted || result == null) return;
    if (!url) setState(() => _edited = config['name'] = result);
    await _channel.invokeMethod(url ? 'url' : 'edit', result);
  }

  Future<void> _restore(Map config) async {
    final presets = config['presets'] as List;
    final choice = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
      title: const Text('选择预设布局'),
      children: [
        for (var i = 0; i < presets.length; i++)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, i), child: Text(presets[i])),
      ],
    ));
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
      Widget icon(String key) => IconButton(
        tooltip: labels[key],
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        padding: const EdgeInsets.all(6),
        icon: ImageIcon(MemoryImage(config['icons'][key]), color: key == 'edit' ? secondary : text),
        onPressed: () => key == 'edit' ? _input(config, false) : _channel.invokeMethod(key),
      );
      Widget button(String key) => OutlinedButton(
        style: OutlinedButton.styleFrom(foregroundColor: text,
          padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 36)),
        onPressed: () => key == 'restore' ? _restore(config) : _channel.invokeMethod(key),
        child: Text(labels[key]),
      );
      Widget toggle(String key) => MergeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(labels[key])),
        Switch(value: config[key], activeThumbColor: accent, onChanged: (value) {
          setState(() => config[key] = value);
          _channel.invokeMethod(key, value);
        }),
      ]));
      return ReaderTheme(config: config, child: Material(
        color: Color(config['background']), textStyle: TextStyle(color: text, fontSize: 14),
        child: SingleChildScrollView(child: Padding(key: _content, padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(labels['name']), const SizedBox(width: 8),
              Expanded(child: Text(_edited ?? (name.trim().isEmpty ? '文字' : name),
                overflow: TextOverflow.ellipsis, style: TextStyle(color: secondary))),
              icon('edit'), button('restore'),
            ]),
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
              children: [toggle('dark'), if (config['comic'] != true) toggle('underline')]),
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
              children: [button('textColor'), button('bgColor'), icon('import'), icon('export'), icon('delete')]),
            Row(children: [
              Flexible(child: Text(labels['alpha'])),
              Expanded(flex: 2, child: Slider(max: 100, divisions: 100, activeColor: accent,
                value: (config['alpha'] as int).toDouble(),
                semanticFormatterCallback: (v) => '${labels['alpha']} ${v.round()}',
                onChanged: (v) {
                  setState(() => config['alpha'] = v.round());
                  _channel.invokeMethod('alpha', v.round());
                },
                onChangeEnd: (_) => _channel.invokeMethod('release'),
              )),
            ]),
            Text(labels['images']),
            SizedBox(height: 100, child: ListView.builder(scrollDirection: Axis.horizontal,
              itemExtent: 66, itemCount: images.length + 1,
              itemBuilder: (context, i) => InkWell(
                onTap: () => i == 0 ? _channel.invokeMethod('image') : _channel.invokeMethod('background', i - 1),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: i == 0 ? ImageIcon(MemoryImage(config['icons']['image']), color: text)
                      : FutureBuilder<Uint8List?>(
                          future: _previews.putIfAbsent(i, () => _channel.invokeMethod<Uint8List>('preview', i - 1)),
                          builder: (_, preview) => preview.hasData
                            ? Image.memory(preview.data!, fit: BoxFit.cover, cacheWidth: 200)
                            : const SizedBox.shrink())),
                    Text(i == 0 ? labels['image'] : images[i - 1], maxLines: 1, textAlign: TextAlign.center,
                      style: TextStyle(color: secondary)),
                  ])),
              ))),
          ]))),
      ));
    },
  );
}
