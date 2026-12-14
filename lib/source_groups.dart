import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/sourceGroups');

class SourceGroupsPanel extends StatefulWidget {
  const SourceGroupsPanel({super.key});

  @override
  State<SourceGroupsPanel> createState() => _SourceGroupsState();
}

class _SourceGroupsState extends State<SourceGroupsPanel> {
  Map? _config;
  String? _error;
  List<String> _names = [];

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'groups') {
        setState(() => _names = List<String>.from(call.arguments));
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
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
      await _channel.invokeMethod<void>('ready');
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'] as Map;
    final text = TextStyle(color: Color(config['text']), fontSize: 14, height: 1.43);
    Widget action(String key, [String? name]) => InkWell(
      onTap: () => _channel.invokeMethod<void>(key, name),
      child: Semantics(button: true, child: Padding(
        padding: EdgeInsets.all(name == null ? 12 : 8),
        child: Text(labels[key], style: name == null ? text.copyWith(color: Color(config['accent'])) : text),
      )),
    );
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Column(children: [
        AppBar(automaticallyImplyLeading: false, title: Text(labels['title']), actions: [
          IconButton(tooltip: labels['add'], icon: ImageIcon(MemoryImage(config['add'])),
            onPressed: () => _channel.invokeMethod<void>('add')),
        ]),
        Expanded(child: Scrollbar(interactive: true, child: ListView.separated(
          padding: EdgeInsets.zero, itemCount: _names.length,
          separatorBuilder: (_, _) => const ReaderDivider(),
          itemBuilder: (_, index) {
            final name = _names[index];
            return Padding(padding: const EdgeInsets.fromLTRB(8, 8, 20, 8), child: Row(children: [
              Expanded(child: Text(name, style: text)),
              action('edit', name), action('delete', name),
            ]));
          },
        ))),
        if (config['showOk'] == true) Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(alignment: AlignmentDirectional.centerEnd, child: action('ok'))),
      ]),
    ));
  }
}
