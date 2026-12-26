import 'dart:math' show pi;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'dialog_toolbar.dart';

class AloudConfigPanel extends StatefulWidget {
  const AloudConfigPanel({super.key}) : engines = false;
  const AloudConfigPanel.engines({super.key}) : engines = true;
  final bool engines;

  @override
  State<AloudConfigPanel> createState() => _AloudConfigState();
}

class _AloudConfigState extends State<AloudConfigPanel> {
  late final _channel = MethodChannel(widget.engines ? 'funread/speakEngines' : 'funread/aloudConfig');
  final _content = GlobalKey();
  Map? _config;
  int _height = 0;
  int _revision = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'dismissPicker' && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    final revision = ++_revision;
    // Room can refresh the engines while the first pair of icons is still decoding.
    final defer = widget.engines && _config == null;
    if (defer) WidgetsBinding.instance.deferFirstFrame();
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted || revision != _revision) return;
      if (widget.engines && config != null) {
        final previous = _config;
        if (previous == null) {
          await Future.wait([
            precacheImage(MemoryImage(config['toolbar']['icon']), context),
            for (final key in ['edit', 'delete'])
              precacheImage(MemoryImage(config[key]), context),
          ]);
          if (!mounted || revision != _revision) return;
        } else {
          config['toolbar'] = previous['toolbar'];
          config['edit'] = previous['edit'];
          config['delete'] = previous['delete'];
        }
      }
      setState(() {
        _config = config;
        _error = null;
      });
    } on PlatformException catch (error) {
      if (mounted && revision == _revision) setState(() => _error = error.message ?? error.code);
    } finally {
      if (defer) WidgetsBinding.instance.allowFirstFrame();
    }
  }

  Future<void> _activate(Map item, [String action = 'select']) async {
    final revision = _revision;
    try {
      if (widget.engines) {
        final id = item['id'] as String;
        await _channel.invokeMethod(action, id.startsWith('sys:') ? id : {
          'id': id, 'version': item['version'],
        });
        return;
      }
      final String key = item['key'];
      if (item['value'] == null) {
        await _channel.invokeMethod(key);
      } else {
        await _channel.invokeMethod('set', {'key': key, 'value': !item['value']});
      }
    } on PlatformException catch (error) {
      if (mounted && revision == _revision) setState(() => _error = error.message ?? error.code);
    }
  }

  Widget _engines(Map config, List<Map> items) {
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    final selected = items.where((item) => item['checked'] == true).firstOrNull;
    final list = RadioGroup<String>(
      groupValue: selected?['id'],
      onChanged: (id) {
        final item = items.where((item) => item['id'] == id).firstOrNull;
        if (item != null) _activate(item);
      },
      child: ListView.builder(padding: EdgeInsets.zero, itemCount: items.length, itemBuilder: (_, index) {
        final item = items[index];
        final String id = item['id'];
        return Padding(key: ValueKey(id), padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: MergeSemantics(child: InkWell(onTap: () => _activate(item), child: Row(children: [
            SizedBox(width: 32, height: 36, child: Radio<String>(value: id, activeColor: accent,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)),
            Expanded(child: Text(item['title'], style: TextStyle(color: text, fontSize: 14))),
          ])))),
          if (id.startsWith('sys:'))
            SizedBox.square(dimension: 36, child: ClipRect(child: Transform.translate(
              offset: const Offset(6, -6), child: Transform.rotate(angle: pi / 4,
                child: Center(child: Container(color: accent, width: 36, alignment: Alignment.center,
                  height: 16, child: const Text('SYS', style: TextStyle(color: Colors.white, fontSize: 11)))),
              ),
            )))
          else
            for (final action in ['edit', 'delete']) SizedBox.square(dimension: 36, child: IconButton(
              tooltip: config['labels'][action], padding: const EdgeInsets.all(6), color: text,
              icon: ImageIcon(MemoryImage(config[action])), onPressed: () => _activate(item, action),
            )),
        ]));
      }),
    );
    Widget button(String key) => InkWell(
      onTap: () => _channel.invokeMethod<void>(key),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(config['labels'][key],
        style: TextStyle(color: key == 'cancel' ? Color(config['secondary']) : accent, fontSize: 14))),
    );
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DialogToolbar(data: config['toolbar'], channel: _channel),
        Expanded(child: list),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(alignment: WrapAlignment.spaceBetween, children: [
            button('book'),
            Wrap(children: [button('cancel'), button('general')]),
          ])),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final items = (config['items'] as List).cast<Map>();
    if (widget.engines) return _engines(config, items);
    final ignoreFocus = items.any((row) => row['key'] == 'ignoreAudioFocus' && row['value'] == true);
    final accent = Color(config['accent']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    final night = config['night'] == true;
    final hsv = HSVColor.fromColor(accent);
    final active = night ? hsv.withValue((hsv.value * 1.1).clamp(0.0, 1.0)).toColor() : accent;
    WidgetStateProperty<Color> colors(bool thumb) => WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        if (thumb) return Color(night ? 0xff424242 : 0xffbdbdbd);
        return Color(night ? 0x1affffff : 0x1f000000);
      }
      if (states.contains(WidgetState.selected)) {
        return thumb ? active : active.withAlpha((active.a * 127.5).round());
      }
      if (thumb) return Color(night ? 0xffbdbdbd : 0xfffafafa);
      return Color(night ? 0x4dffffff : 0x43000000);
    });
    Widget preference(Map item) {
      final enabled = item['key'] != 'pauseReadAloudWhilePhoneCalls' || ignoreFocus;
      final bool? value = item['value'];
      return MergeSemantics(child: InkWell(
        onTap: enabled ? () => _activate(item) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, height: 22 / 16, letterSpacing: 0, color: Color(config['text']))),
                if ((item['summary'] as String).isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(item['summary'], style: TextStyle(fontSize: 13, letterSpacing: 0,
                    height: 15 / 13, color: Color(config['summary']))),
                ],
              ],
            )),
            if (value != null) ...[
              const SizedBox(width: 8),
              SizedBox(width: 48, child: Switch(value: value,
                thumbColor: colors(true), trackColor: colors(false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: enabled ? (_) => _activate(item) : null)),
            ],
          ]),
        ),
      ));
    }
    final background = Color(config['background']);
    return Theme(
      data: ThemeData(useMaterial3: false, brightness: readerBrightness(background)),
      child: Material(color: background, child: Scrollbar(thickness: 4, radius: Radius.zero,
        child: SingleChildScrollView(
          child: Column(key: _content, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Text(config['labels']['title'], style: TextStyle(
                color: accent, fontSize: 13, letterSpacing: 0, height: 16 / 13, fontWeight: FontWeight.w500))),
            for (final item in items) preference(item),
          ]),
        ),
      )),
    );
  }
}
