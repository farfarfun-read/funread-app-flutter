import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ExportSectionPanel extends StatefulWidget {
  const ExportSectionPanel({super.key});

  @override
  State<ExportSectionPanel> createState() => _ExportSectionState();
}

class _ExportSectionState extends State<ExportSectionPanel> {
  static const _channel = MethodChannel('funread/exportSection');
  final _config = _channel.invokeMapMethod('config');
  bool _all = false;
  bool _custom = true;
  bool _enabled = true;
  bool _error = false;
  String? _filename;
  String _size = '1';
  String _scope = '';
  String _helper = 'Variable: name, author, epubIndex';

  Future<void> _export() async {
    final ok = await _channel.invokeMethod<bool>('export',
      _all ? <String, String>{} : {'size': _size, 'scope': _scope});
    if (mounted && ok == false) setState(() => _error = true);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'] as Map;
    final accent = Color(config['accent']);
    final color = Color(config['text']);
    final secondary = Color(config['secondary']);
    final style = TextStyle(fontSize: 18, color: secondary, letterSpacing: 0, height: 1.33);
    final fieldStyle = style.copyWith(color: _enabled ? color : secondary);
    final filename = config['filename'] as String;
    Widget choice(bool all) {
      final checked = all ? _all : _custom;
      return Padding(padding: const EdgeInsetsDirectional.only(start: 2, top: 12),
        child: Semantics(checked: checked, child: InkWell(
          onTap: () => setState(() {
            final wasChecked = all ? _all : _custom;
            if (all) {
              _all = !wasChecked;
            } else {
              _custom = !wasChecked;
            }
            // Both Android checkboxes can be unchecked. Only checking one changes field state.
            if (!wasChecked) {
              _all = all;
              _custom = !all;
              _enabled = !all;
            }
          }),
          child: Row(children: [
            Icon(checked ? Icons.check_circle : Icons.circle_outlined, size: 20,
              color: checked ? accent : secondary),
            const SizedBox(width: 16),
            Expanded(child: Text(labels[all ? 'all' : 'custom'], style: style)),
          ]),
        )));
    }

    return Material(color: Color(config['background']), child: Column(children: [
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(labels['title'], style: style.copyWith(fontSize: 20, height: 1.2, color: color, fontWeight: FontWeight.w500))),
          const SizedBox(height: 12),
          choice(true),
          choice(false),
          const SizedBox(height: 12),
          Focus(onFocusChange: (focused) {
            if (!focused && mounted) _channel.invokeMethod<void>('blur', _filename ?? filename);
          }, child: TextFormField(initialValue: filename, enabled: _enabled, style: fieldStyle,
            onChanged: (value) => _filename = value,
            decoration: InputDecoration(labelText: labels['filename'], helperText: _helper,
              labelStyle: TextStyle(color: secondary), helperStyle: TextStyle(color: secondary),
              suffixIcon: _enabled ? IconButton(tooltip: 'Execute script',
                icon: Icon(Icons.play_arrow, color: secondary),
                onPressed: () async {
                  final value = await _channel.invokeMethod<String>('preview', _filename ?? filename);
                  if (mounted && value != null) setState(() => _helper = value);
                }) : null))),
          const SizedBox(height: 12),
          TextFormField(initialValue: '1', enabled: _enabled, style: fieldStyle,
            onChanged: (value) => _size = value, keyboardType: TextInputType.number,
            maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: labels['size'], counterText: '',
              labelStyle: TextStyle(color: secondary))),
          TextFormField(enabled: _enabled, style: fieldStyle,
            onChanged: (value) => setState(() {
              _scope = value;
              _error = false;
            }),
            decoration: InputDecoration(labelText: labels['scope'], hintText: '1-5,8,10-18',
              labelStyle: TextStyle(color: secondary), errorText: _error ? labels['error'] : null)),
        ]))),
      Padding(padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4), child: Row(
        mainAxisAlignment: MainAxisAlignment.end, children: [
          for (final key in ['cancel', 'ok'])
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(80, 48)),
              onPressed: key == 'ok' ? _export : () => _channel.invokeMethod<void>('cancel'),
              child: Text((labels[key] as String).toUpperCase(), style: TextStyle(color: accent))),
        ])),
    ]));
  });
}
