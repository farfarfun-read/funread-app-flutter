import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class LinkRulePanel extends StatefulWidget {
  const LinkRulePanel({super.key, this.cover = false});

  final bool cover;

  @override
  State<LinkRulePanel> createState() => _LinkRuleState();
}

class _LinkRuleState extends State<LinkRulePanel> {
  late final _channel = MethodChannel(widget.cover ? 'funread/coverRule' : 'funread/uploadRule');
  late final _option = widget.cover ? 'enable' : 'compress';
  final _fields = <String, TextEditingController>{};
  final _form = GlobalKey();
  bool _checked = false;
  bool _testing = false;
  int _height = 0;
  late final _config = _channel.invokeMapMethod('config').then((config) async {
    final row = widget.cover ? await _channel.invokeMapMethod('load') : config?['current'];
    if (mounted && row != null) _fill(row);
    return config;
  });

  void _fill(Map row) {
    for (final key in ['url', 'rule', if (!widget.cover) 'summary']) {
      _fields.putIfAbsent(key, TextEditingController.new).text = row[key] ?? '';
    }
    _checked = row[_option] == true;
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
    _option: _checked,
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
        onPressed: action, style: TextButton.styleFrom(minimumSize: const Size(40, 40),
          padding: const EdgeInsets.all(12)), child: Text(labels[key], style: TextStyle(color: accent)));
      final option = ListTileTheme.merge(minLeadingWidth: 32, horizontalTitleGap: 0,
        child: CheckboxListTile(value: _checked, onChanged: (value) => setState(() => _checked = value!),
          contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
          activeColor: accent, dense: true,
          title: Text(labels[_option], style: TextStyle(color: text, fontSize: 14))));
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
            title: Text(labels['title']), actions: [
              if (!widget.cover) PopupMenuButton<String>(tooltip: labels['more'], onSelected: (key) => _menu(key, config['defaults']),
                itemBuilder: (_) => [
                  for (final key in ['copy', 'paste', 'defaults']) PopupMenuItem(value: key, child: Text(labels[key])),
                ]),
            ])),
          Expanded(child: SingleChildScrollView(child: Padding(key: _form, padding: const EdgeInsets.all(16),
            child: Column(children: [
              if (widget.cover) option,
              for (final field in _fields.entries) Padding(padding: const EdgeInsets.fromLTRB(4, 3, 4, 1), child: TextField(
                controller: field.value, maxLines: null, cursorColor: accent, autocorrect: false,
                style: TextStyle(fontSize: 18, height: 1.17, color: text), decoration: ruleInput(labels[field.key], accent))),
              if (!widget.cover) option,
            ])))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
            if (widget.cover) button('reset', () => _channel.invokeMethod('reset'))
            else button('test', _testing ? null : () => _test(labels)),
            const Spacer(),
            button('cancel', () => _channel.invokeMethod('cancel')),
            button('ok', () => _channel.invokeMethod('save', _values)),
          ])),
        ])));
    },
  );
}
