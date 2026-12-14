import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class RestoreIgnorePanel extends StatefulWidget {
  const RestoreIgnorePanel({super.key});

  @override
  State<RestoreIgnorePanel> createState() => _RestoreIgnoreState();
}

class _RestoreIgnoreState extends State<RestoreIgnorePanel> {
  static const _channel = MethodChannel('funread/restoreIgnore');
  late final _config = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final text = Color(config['text']);
      final items = config['items'] as List;
      final checked = config['checked'] as List;
      return ReaderTheme(config: config, child: Material(color: Color(config['card']),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            child: Text(config['labels']['title'], style: TextStyle(color: text,
              fontSize: 20, fontWeight: FontWeight.w500))),
          Expanded(child: ListView.builder(padding: EdgeInsets.zero, itemCount: items.length,
            itemBuilder: (_, index) => CheckboxListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              controlAffinity: ListTileControlAffinity.leading, dense: true,
              activeColor: Color(config['accent']), value: checked[index],
              title: Text(items[index], style: TextStyle(color: text, fontSize: 16)),
              onChanged: (value) {
                setState(() => checked[index] = value!);
                _channel.invokeMethod('check', {'index': index, 'value': value});
              },
            ))),
        ])));
    },
  );
}
