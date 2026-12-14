import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class UploadRulePanel extends StatefulWidget {
  const UploadRulePanel({super.key});

  @override
  State<UploadRulePanel> createState() => _UploadRuleState();
}

class _UploadRuleState extends State<UploadRulePanel> {
  static const _channel = MethodChannel('funread/uploadRule');
  final _fields = {for (final key in ['url', 'rule', 'summary']) key: TextEditingController()};
  final _form = GlobalKey();
  bool _compress = false;
  bool _testing = false;
  int _height = 0;
  late final _config = _channel.invokeMapMethod('config').then((config) {
    if (mounted && config != null) _fill(config['current']);
    return config;
  });

  void _fill(Map row) {
    for (final field in _fields.entries) {
      field.value.text = row[field.key] ?? '';
    }
    _compress = row['compress'] == true;
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map get _values => {
    for (final field in _fields.entries) field.key: field.value.text,
    'compress': _compress,
  };

  Future<void> _menu(String action, List defaults) async {
    if (action == 'copy') {
      await _channel.invokeMethod('copy', _values);
      return;
    }
    final row = action == 'paste' ? await _channel.invokeMapMethod('paste')
        : await showDialog<Map>(context: context, builder: (context) => SimpleDialog(
          children: [
            for (final item in defaults) SimpleDialogOption(
              onPressed: () => Navigator.pop(context, item), child: Text(item['summary'])),
          ],
        ));
    if (mounted && row != null) setState(() => _fill(row));
  }

  Future<void> _test(Map labels) async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final result = await _channel.invokeMethod<String>('test', _values);
      if (result == null || !mounted) return;
      await showDialog<void>(context: context, builder: (context) => AlertDialog(
        title: const Text('result'), content: SingleChildScrollView(child: Text(result)),
        actions: [
          TextButton(onPressed: () {
            _channel.invokeMethod('copyText', result);
            Navigator.pop(context);
          }, child: Text(labels['copyText'])),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(labels['ok'])),
        ],
      ));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'] as Map;
      final accent = Color(config['accent']);
      final text = Color(config['text']);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _form.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod('height', height + 104);
        }
      });
      Widget button(String key, VoidCallback? action) => TextButton(
        onPressed: action, child: Text(labels[key], style: TextStyle(color: accent)));
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
            title: Text(labels['title']), actions: [
              PopupMenuButton<String>(tooltip: labels['more'], onSelected: (key) => _menu(key, config['defaults']),
                itemBuilder: (_) => [
                  for (final key in ['copy', 'paste', 'defaults']) PopupMenuItem(value: key, child: Text(labels[key])),
                ]),
            ])),
          Expanded(child: SingleChildScrollView(child: Padding(key: _form, padding: const EdgeInsets.all(16),
            child: Column(children: [
              for (final field in _fields.entries) Padding(padding: const EdgeInsets.only(top: 3), child: TextField(
                controller: field.value, maxLines: null, cursorColor: accent, autocorrect: false,
                style: TextStyle(fontSize: 18, color: text), decoration: ruleInput(labels[field.key], accent))),
              CheckboxListTile(value: _compress, onChanged: (value) => setState(() => _compress = value!),
                contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
                activeColor: accent, dense: true, title: Text(labels['compress'], style: TextStyle(color: text))),
            ])))),
          Row(children: [
            button('test', _testing ? null : () => _test(labels)),
            const Spacer(),
            button('cancel', () => _channel.invokeMethod('cancel')),
            button('ok', () => _channel.invokeMethod('save', _values)),
          ]),
        ])));
    },
  );
}
