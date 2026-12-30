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
    // SQLite can refresh the engines while the first pair of icons is still decoding.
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

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    if (widget.engines) {
      return AloudEngineList(
        config: config, toolbar: DialogToolbar(data: config['toolbar'], channel: _channel),
        activate: _activate, finish: (key) => _channel.invokeMethod<void>(key),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    return AloudPreferences(config: config, contentKey: _content, activate: _activate);
  }
}

// BevelLabelView draws a 24 dp diagonal across the top-right 36 dp square.
class _SystemBadge extends CustomClipper<Path> {
  const _SystemBadge();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width * 2 / 3, 0)
    ..lineTo(size.width, size.height / 3)
    ..lineTo(size.width, size.height)
    ..close();

  @override
  bool shouldReclip(_SystemBadge oldClipper) => false;
}

/// Both hosts show system engines first and identify online engines by id.
class AloudEngineList extends StatelessWidget {
  const AloudEngineList({super.key, required this.config, required this.toolbar,
      required this.activate, required this.finish, this.chooseVoice});

  final Map config;
  final Widget toolbar;
  final void Function(Map, String) activate;
  final ValueChanged<String> finish;
  final VoidCallback? chooseVoice;

  @override
  Widget build(BuildContext context) {
    final items = (config['items'] as List).cast<Map>();
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    final selected = items.where((item) => item['checked'] == true).firstOrNull;
    final list = RadioGroup<String>(
      groupValue: selected?['id'],
      onChanged: (id) {
        final item = items.where((item) => item['id'] == id).firstOrNull;
        if (item != null) activate(item, 'select');
      },
      child: ListView.builder(padding: EdgeInsets.zero, itemCount: items.length, itemBuilder: (_, index) {
        final item = items[index];
        final String id = item['id'];
        return Padding(key: ValueKey(id), padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: MergeSemantics(child: Semantics(
            onLongPressHint: id == 'sys:' && chooseVoice != null ? '选择本次系统音色' : null,
            child: InkWell(
              onTap: () => activate(item, 'select'), onLongPress: id == 'sys:' ? chooseVoice : null,
              child: Row(children: [
                SizedBox(width: 32, height: 36, child: Transform.scale(scale: 10 / 9, child:
                  Radio<String>(value: id, activeColor: accent, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap))),
                Expanded(child: Text(item['title'], style: TextStyle(
                    color: text, fontSize: 14, height: 22 / 14, letterSpacing: 0))),
              ]),
            ),
          ))),
          if (id.startsWith('sys:'))
            ExcludeSemantics(child: SizedBox.square(dimension: 36, child: ClipPath(
              clipper: const _SystemBadge(),
              child: ColoredBox(color: accent, child: Transform.translate(
                offset: const Offset(6, -6), child: Transform.rotate(angle: pi / 4,
                  child: const Center(child: SizedBox(width: 26, height: 16, child: FittedBox(
                    fit: BoxFit.scaleDown, child: Text('SYS', style: TextStyle(
                      color: Colors.white, fontSize: 11, letterSpacing: 0)),
                  ))),
                ),
              )),
            )))
          else
            for (final action in ['edit', 'delete']) SizedBox.square(dimension: 36, child: IconButton(
              tooltip: config['labels'][action], padding: const EdgeInsets.all(6), color: text,
              icon: config[action] == null
                  ? ImageIcon(AssetImage("assets/navigation/${action == 'edit' ? 'edit' : 'clear_all'}.png"))
                  : ImageIcon(MemoryImage(config[action])),
              onPressed: () => activate(item, action),
            )),
        ]));
      }),
    );
    Widget button(String key) => InkWell(
      onTap: () => finish(key),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(config['labels'][key],
        style: TextStyle(color: key == 'cancel' ? Color(config['secondary']) : accent,
          fontSize: 14, height: 22 / 14, letterSpacing: 0))),
    );
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        toolbar,
        Expanded(child: list),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(alignment: WrapAlignment.spaceBetween, children: [
            button('book'),
            Wrap(children: [button('cancel'), button('general')]),
          ])),
      ]),
    ));
  }
}

/// Shared by the Android dialog bridge and the Flutter reader.
class AloudPreferences extends StatelessWidget {
  const AloudPreferences({super.key, required this.config, required this.activate, this.contentKey});

  final Map config;
  final ValueChanged<Map> activate;
  final Key? contentKey;

  @override
  Widget build(BuildContext context) {
    final items = (config['items'] as List).cast<Map>();
    final accent = Color(config['accent']);
    final switches = readerSwitchTheme(accent, config['night'] == true);
    Widget preference(Map item) {
      final enabled = item['enabled'] != false;
      final bool? value = item['value'];
      return MergeSemantics(child: InkWell(
        onTap: enabled ? () => activate(item) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, height: 22 / 16, letterSpacing: 0, color: Color(config['text']))),
                if ((item['summary'] as String).isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(item['summary'], style: TextStyle(fontSize: 13, letterSpacing: 0,
                    height: 18 / 13, color: Color(config['summary']))),
                ],
              ],
            )),
            if (value != null) ...[
              const SizedBox(width: 8),
              ReaderSwitch(value: value, onChanged: enabled ? (_) => activate(item) : null),
            ],
          ]),
        ),
      ));
    }
    final background = Color(config['background']);
    return Theme(
      data: ThemeData(useMaterial3: false, brightness: readerBrightness(background), switchTheme: switches),
      child: Material(color: background, child: Scrollbar(thickness: 4, radius: Radius.zero,
        child: SingleChildScrollView(
          child: Column(key: contentKey, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 17, 16, 7),
              child: Text(config['labels']['title'], style: TextStyle(
                color: accent, fontSize: 13, letterSpacing: 0, height: 16 / 13, fontWeight: FontWeight.w500))),
            for (final item in items) preference(item),
          ]),
        ),
      )),
    );
  }
}
