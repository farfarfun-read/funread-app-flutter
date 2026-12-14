import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key});

  @override
  State<SettingsPanel> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsPanel> {
  static const _channel = MethodChannel('funread/settings');
  final _config = _channel.invokeMapMethod('config');
  List? _rows;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') setState(() => _rows = call.arguments);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _image(Map row, Map labels) async {
    final action = row['selected'] == true
        ? await showDialog<String>(context: context, builder: (context) => SimpleDialog(
            children: [
              for (final key in ['delete', 'select']) SimpleDialogOption(
                onPressed: () => Navigator.pop(context, key), child: Text(labels[key])),
            ]))
        : 'select';
    if (action != null && mounted) await _channel.invokeMethod(action, {'key': row['key']});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final accent = Color(config['accent']);
      final List rows = _rows ?? config['rows'];
      Widget entry(Map row) {
        final key = row['key'];
        if (key == null) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 6),
            ReaderDivider(color: Color(config['divider'])),
            if ((row['title'] as String).isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: Text(row['title'],
                style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13))),
          ]);
        }
        final bool? checked = row['checked'];
        final enabled = row['enabled'] != false;
        void toggle(bool value) => _channel.invokeMethod('toggle', {'key': key, 'value': value});
        return MergeSemantics(child: InkWell(
          onLongPress: enabled && row['hold'] == true
              ? () => _channel.invokeMethod('hold', {'key': key}) : null,
          onTap: !enabled ? null : () {
            if (key == 'coverRule') {
              _channel.invokeMethod('coverRule', {'key': key});
            } else if (row.containsKey('selected')) {
              _image(row, config['labels']);
            } else if (checked == null) {
              _channel.invokeMethod('tap', {'key': key});
            } else {
              toggle(!checked);
            }
          },
          child: Container(constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(child: Opacity(opacity: enabled ? 1 : .5, child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row['title'], style: TextStyle(color: Color(config['text']), fontSize: 16)),
                  if ((row['description'] as String?)?.isNotEmpty == true) ...[
                    const SizedBox(height: 3),
                    Text(row['description'], style: TextStyle(color: Color(config['secondary']), fontSize: 13)),
                  ],
                ]))),
              if (row['color'] != null) Container(width: 30, height: 30,
                margin: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                decoration: BoxDecoration(shape: BoxShape.circle, color: Color(row['color']),
                  border: Border.all(color: Color(config['divider'])))),
              if (row['icon'] != null) Padding(padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                child: Image.memory(row['icon'], width: 50, height: 50)),
              if (row['entry'] != null) Flexible(child: Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Color(config['divider']), borderRadius: BorderRadius.circular(4)),
                child: Text(row['entry'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: Color(config['text']))))),
              if (checked != null) Switch(value: checked, activeThumbColor: accent,
                onChanged: enabled ? toggle : null),
            ])),
        ));
      }
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: ListView(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          children: [for (final row in rows) entry(row)])));
    },
  );
}
