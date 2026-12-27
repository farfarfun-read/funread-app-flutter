import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

class ServersPanel extends StatefulWidget {
  const ServersPanel({super.key});

  @override
  State<ServersPanel> createState() => _ServersState();
}

class _ServersState extends State<ServersPanel> {
  static const _channel = MethodChannel('funread/servers');
  Map? _config;
  List<Map> _rows = [];
  int? _selected;
  int _revision = -1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted || call.method != 'rows' || call.arguments['revision'] <= _revision) return;
      final revision = call.arguments['revision'] as int;
      try {
        final rows = await compute(storedRows, (call.arguments['store'] as int, 'servers'));
        if (!mounted || revision <= _revision) return;
        setState(() {
          _revision = revision;
          _rows = rows;
          if (!_rows.any((row) => row['id'] == _selected)) _selected = -1;
        });
      } on FormatException catch (e) {
        if (mounted && revision > _revision) setState(() => _error = e.message);
      }
    });
    _load();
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
      setState(() {
        _config = config;
        _selected = config['selected'];
        _error = null;
      });
      await _channel.invokeMethod('ready');
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    String label(String key) => config['labels'][key];
    final text = Color(config['text']), accent = Color(config['accent']);
    final revision = _revision;
    Map target(int? id) => {'id': id, 'revision': revision};
    Future<void> remove(int id) async {
      final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(label('prompt')), content: Text(label('confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(label('no'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(label('yes'))),
        ],
      ));
      if (mounted && yes == true && revision == _revision) await _channel.invokeMethod('delete', target(id));
    }
    Widget action(String key) => InkWell(
      onTap: () => _channel.invokeMethod(key, key == 'ok' ? target(_selected) : null),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(label(key),
        style: TextStyle(color: key == 'cancel' ? Color(config['secondary']) : accent))),
    );
    Widget row(BuildContext context, int index) {
      final item = _rows[index];
      final int id = item['id'];
      return Padding(key: ValueKey(id), padding: const EdgeInsets.all(8), child: Row(children: [
        Expanded(child: MergeSemantics(child: InkWell(onTap: () => setState(() => _selected = id),
          child: Row(children: [
            SizedBox.square(dimension: 32, child: Radio<int>(value: id, activeColor: accent)),
            Expanded(child: Text(item['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: text))),
          ])))),
        for (final key in ['edit', 'delete']) SizedBox.square(dimension: 36, child: IconButton(
          tooltip: label(key), padding: const EdgeInsets.all(6),
          icon: ImageIcon(MemoryImage(config[key]), color: text),
          onPressed: () => key == 'delete' ? remove(id) : _channel.invokeMethod('edit', target(id)),
        )),
      ]));
    }
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      child: Column(children: [
        AppBar(primary: false, automaticallyImplyLeading: false, title: Text(label('title')), actions: [
          IconButton(tooltip: label('add'), onPressed: () => _channel.invokeMethod('add'),
            icon: ImageIcon(MemoryImage(config['add']))),
        ]),
        Expanded(child: RadioGroup<int>(groupValue: _selected, onChanged: (id) {
          if (id != null) setState(() => _selected = id);
        }, child: ListView.separated(padding: EdgeInsets.zero, itemCount: _rows.length, itemBuilder: row,
          separatorBuilder: (_, _) => Divider(height: 1, color: Color(config['divider']))))),
        Row(children: [action('default'), const Spacer(), action('cancel'), action('ok')]),
      ])));
  }
}
