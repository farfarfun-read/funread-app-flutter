import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class CheckSourcePanel extends StatefulWidget {
  const CheckSourcePanel({super.key});

  @override
  State<CheckSourcePanel> createState() => _CheckSourceState();
}

class _CheckSourceState extends State<CheckSourcePanel> {
  static const _channel = MethodChannel('funread/checkSource');
  static const _keys = ['search', 'discover', 'info', 'chapters', 'content'];
  final _content = GlobalKey();
  final _seconds = TextEditingController();
  final _checked = <String, bool>{};
  int _height = 0;
  late final _config = _channel.invokeMapMethod('config').then((config) {
    if (!mounted || config == null) return null;
    _seconds.text = config['seconds'];
    for (final key in _keys) {
      _checked[key] = config[key];
    }
    return config;
  });

  @override
  void dispose() {
    _seconds.dispose();
    super.dispose();
  }

  void _toggle(String key) {
    setState(() {
      final value = !_checked[key]!;
      _checked[key] = value;
      if (!value) {
        if (key == 'search') _checked['discover'] = true;
        if (key == 'discover') _checked['search'] = true;
        if (key == 'info') _checked['chapters'] = false;
        if (key == 'info' || key == 'chapters') _checked['content'] = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'];
      final accent = Color(config['accent']);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _content.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod('height', height);
        }
      });
      Widget option(String key) {
        final enabled = switch (key) {
          'chapters' => _checked['info']!,
          'content' => _checked['chapters']!,
          _ => true,
        };
        return MergeSemantics(child: InkWell(
          onTap: enabled ? () => _toggle(key) : null,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(dimension: 32, child: Checkbox(value: _checked[key], activeColor: accent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
              onChanged: enabled ? (_) => _toggle(key) : null)),
            Flexible(child: Text(labels[key], style: TextStyle(fontSize: 14,
              color: Color(config[enabled ? 'text' : 'secondary'])))),
          ]),
        ));
      }
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: SingleChildScrollView(child: Column(key: _content, crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: kToolbarHeight, child: AppBar(primary: false, automaticallyImplyLeading: false,
              elevation: 0, title: Text(labels['title']))),
            Padding(padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
              child: TextField(controller: _seconds, keyboardType: TextInputType.number,
                style: TextStyle(fontSize: 18, color: Color(config['text'])),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: ruleInput(labels['timeout'], accent))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(labels['items'], style: TextStyle(color: accent, fontSize: 14))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(alignment: WrapAlignment.spaceBetween, children: _keys.map(option).toList())),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(
              alignment: WrapAlignment.end, children: [
                for (final action in ['cancel', 'ok']) TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.all(12), minimumSize: Size.zero, foregroundColor: accent,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, height: 1.36)),
                  onPressed: () => action == 'cancel' ? _channel.invokeMethod('cancel')
                      : _channel.invokeMethod('save', {'seconds': _seconds.text, ..._checked}),
                  child: Text(labels[action])),
              ])),
          ]))));
    },
  );
}
