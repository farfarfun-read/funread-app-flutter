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

  final _saving = <int>{};
  String? _error;

  Future<void> _save(List checked, int index, bool value) async {
    if (!_saving.add(index)) return;
    try {
      await _channel.invokeMethod<void>('check', {'index': index, 'value': value});
      if (mounted) {
        setState(() {
          checked[index] = value;
          _error = null;
        });
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } finally {
      _saving.remove(index);
    }
  }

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
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
            child: Text(config['labels']['title'], style: TextStyle(color: text,
              fontSize: 20, height: 1.2, fontWeight: FontWeight.w500))),
          if (_error != null)
            Semantics(liveRegion: true, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(_error!, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: text)))),
          Expanded(child: ListView.builder(padding: const EdgeInsets.only(bottom: 8), itemCount: items.length,
            itemBuilder: (_, index) => CheckboxListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              controlAffinity: ListTileControlAffinity.leading, dense: true,
              activeColor: Color(config['accent']), value: checked[index],
              title: Text(items[index], style: TextStyle(color: text, fontSize: 18)),
              onChanged: (value) => _save(checked, index, value!),
            ))),
        ])));
    },
  );
}
