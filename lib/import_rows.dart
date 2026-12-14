import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/importRows');

class ImportRowsPanel extends StatefulWidget {
  const ImportRowsPanel({super.key});

  @override
  State<ImportRowsPanel> createState() => _ImportRowsState();
}

class _ImportRowsState extends State<ImportRowsPanel> {
  Map? _config;
  List _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'rows') {
        setState(() => _rows = call.arguments);
      } else if (call.method == 'row') {
        final index = call.arguments[0] as int;
        if (index < _rows.length) setState(() => _rows[index] = call.arguments[1]);
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      final rows = await _channel.invokeListMethod('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _rows = rows ?? [];
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: TextButton(onPressed: _load, child: Text(_error!)));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final secondary = TextStyle(color: Color(config['secondary']), fontSize: 14);
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Scrollbar(interactive: true, child: ListView.builder(
        itemExtent: (config['extent'] as num).toDouble(),
        padding: EdgeInsets.zero,
        itemCount: _rows.length,
        itemBuilder: (_, index) {
          final row = _rows[index] as List;
          void toggle() => _channel.invokeMethod<void>('toggle', index);
          return Padding(padding: const EdgeInsets.only(left: 8, right: 20), child: Row(children: [
            Expanded(child: MergeSemantics(child: InkWell(
              onTap: toggle,
              child: Row(children: [
                SizedBox(width: 32, height: 40, child: Checkbox(
                  value: row[2], activeColor: Color(config['accent']),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                  onChanged: (_) => toggle(),
                )),
                Flexible(child: Text(row[0], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Color(config['text']), fontSize: 14))),
                Padding(padding: const EdgeInsets.all(8), child: Text(row[1], style: secondary)),
              ]),
            ))),
            Semantics(button: true, child: InkWell(
              onTap: () => _channel.invokeMethod<void>('open', index),
              child: Padding(padding: const EdgeInsets.all(8), child: Text(config['labels']['open'], style: secondary)),
            )),
          ]));
        },
      )),
    ));
  }
}
