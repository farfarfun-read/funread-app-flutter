import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/dictEdit');

class DictEditPanel extends StatefulWidget {
  const DictEditPanel({super.key});

  @override
  State<DictEditPanel> createState() => _DictEditState();
}

class _DictEditState extends State<DictEditPanel> {
  final _fields = {for (final key in ['name', 'url', 'show']) key: TextEditingController()};
  Map? _config;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _action('load');
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _action(String method) async {
    if (_saving) return;
    try {
      if (method == 'load' || method == 'paste') {
        final config = _config ?? await _channel.invokeMapMethod('config');
        final row = await _channel.invokeMapMethod(method);
        if (!mounted || row == null) return;
        for (final field in _fields.entries) {
          field.value.text = row[field.key] ?? '';
        }
        setState(() {
          _config = config;
          _error = null;
        });
      } else {
        if (method == 'save') setState(() => _saving = true);
        await _channel.invokeMethod<void>(method,
          method == 'cancel' ? null : _fields.map((key, value) => MapEntry(key, value.text)));
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (method == 'save') {
        await _channel.invokeMethod<void>('cancel');
        return;
      }
      setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(child: Center(child: TextButton(onPressed: () => _action('load'), child: Text(_error!))));
    }
    final labels = config['labels'] as Map;
    final accent = Color(config['accent']);
    return ReaderTheme(config: config, child: Stack(children: [
      Positioned.fill(child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: () => _action('cancel'),
        child: Semantics(label: labels['cancel'], button: true),
      )),
      Padding(padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16), child: Center(
        child: Material(color: Color(config['card']), borderRadius: BorderRadius.circular(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: kToolbarHeight, child: AppBar(
              primary: false, automaticallyImplyLeading: false, elevation: 5,
              title: Text(labels['title']),
              actions: [
                SizedBox(width: 44, child: IconButton(tooltip: labels['save'], icon: ImageIcon(MemoryImage(config['save'])),
                  onPressed: _saving ? null : () => _action('save'))),
                SizedBox(width: 42, child: PopupMenuButton<String>(
                  tooltip: labels['more'], enabled: !_saving, onSelected: _action,
                  itemBuilder: (_) => [
                    for (final key in ['copy', 'paste']) PopupMenuItem(value: key, child: Text(labels[key])),
                  ],
                )),
              ],
            )),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.only(top: 6), child: Column(children: [
              for (final field in _fields.entries) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: TextField(
                controller: field.value, maxLines: null, enabled: !_saving,
                style: TextStyle(fontSize: 18, color: Color(config['text'])),
                cursorColor: accent,
                decoration: InputDecoration(
                  constraints: const BoxConstraints(minHeight: 57),
                  labelText: labels[field.key], labelStyle: TextStyle(color: accent),
                  contentPadding: const EdgeInsets.only(top: 8, bottom: 10),
                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2)),
                ),
              )),
              if (_error != null) Text(_error!),
            ]))),
          ]),
        ),
      )),
    ]));
  }
}
