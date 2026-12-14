import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ThemesPanel extends StatefulWidget {
  const ThemesPanel({super.key});

  @override
  State<ThemesPanel> createState() => _ThemesState();
}

class _ThemesState extends State<ThemesPanel> {
  static const _channel = MethodChannel('funread/themes');
  final _config = _channel.invokeMapMethod('config');
  Map? _rows;

  Future<void> _action(String method, Map labels, Map rows, [int? index]) async {
    if (method == 'delete') {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(labels['delete']), content: Text(labels['confirm']), actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(labels['no'])),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(labels['yes'])),
        ],
      ));
      if (!mounted || confirmed != true) return;
    }
    final updated = await _channel.invokeMapMethod(method, {'revision': rows['revision'], 'index': index});
    if (mounted && updated != null) setState(() => _rows = updated);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'] as Map;
      final rows = _rows ?? config;
      final titles = rows['titles'] as List;
      final text = Color(config['text']);
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          ReaderListBar(config: config, action: '剪贴板导入', onAction: () => _action('import', labels, rows)),
          Expanded(child: Scrollbar(interactive: true, child: ListView.separated(
            padding: EdgeInsets.zero, itemCount: titles.length,
            separatorBuilder: (_, _) => const ReaderDivider(),
            itemBuilder: (_, index) => InkWell(
              onTap: () => _action('apply', labels, rows, index),
              child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
                Expanded(child: Text(titles[index] ?? '', maxLines: 1, overflow: TextOverflow.clip,
                  style: TextStyle(fontSize: 14, color: text))),
                for (final key in ['share', 'delete']) SizedBox.square(dimension: 36,
                  child: IconButton(padding: const EdgeInsets.all(6), tooltip: labels[key],
                    icon: ImageIcon(MemoryImage(config[key]), color: text),
                    onPressed: () => _action(key, labels, rows, index))),
              ])),
            ),
          ))),
        ])));
    },
  );
}
