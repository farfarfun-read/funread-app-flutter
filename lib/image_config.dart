import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ImageConfigPanel extends StatefulWidget {
  const ImageConfigPanel({super.key});

  @override
  State<ImageConfigPanel> createState() => _ImageConfigState();
}

class _ImageConfigState extends State<ImageConfigPanel> {
  static const _channel = MethodChannel('funread/imageConfig');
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
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: Text(row['title'],
              style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 13))),
          ]);
        }
        final bool? checked = row['checked'];
        final enabled = row['enabled'] != false;
        void toggle(bool value) => _channel.invokeMethod('toggle', {'key': key, 'value': value});
        return MergeSemantics(child: InkWell(
          onTap: !enabled ? null : () {
            if (key == 'coverRule') {
              _channel.invokeMethod('coverRule', {'key': key});
            } else if (checked == null) {
              _image(row, config['labels']);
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
                  const SizedBox(height: 3),
                  Text(row['description'], style: TextStyle(color: Color(config['secondary']), fontSize: 13)),
                ]))),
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
