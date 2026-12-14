import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/ruleEdit');

class RuleEditPanel extends StatefulWidget {
  const RuleEditPanel({super.key});

  @override
  State<RuleEditPanel> createState() => _RuleEditState();
}

class _RuleEditState extends State<RuleEditPanel> {
  final _fields = <String, TextEditingController>{};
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
        final keys = config!['serverType'] != null ? ['name', 'url', 'username', 'password']
            : config['labels']['regex'] == null ? ['name', 'url', 'show'] : ['name', 'regex', 'example'];
        for (final key in keys) {
          _fields.putIfAbsent(key, TextEditingController.new).text = row[key] ?? '';
        }
        setState(() {
          _config = config;
          _error = null;
        });
      } else {
        if (method == 'save') setState(() => _saving = true);
        final accepted = await _channel.invokeMethod<bool>(method,
          method == 'cancel' ? null : _fields.map((key, value) => MapEntry(key, value.text)));
        if (mounted && accepted == false) setState(() => _saving = false);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (method == 'save' && _config?['serverType'] == null) {
        await _channel.invokeMethod<void>('cancel');
        return;
      }
      setState(() {
        _saving = false;
        _error = e.message ?? e.code;
      });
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
    final serverType = config['serverType'] as String?;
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
                if (serverType == null) SizedBox(width: 42, child: PopupMenuButton<String>(
                  tooltip: labels['more'], enabled: !_saving, onSelected: _action,
                  itemBuilder: (_) => [
                    for (final key in ['copy', 'paste']) PopupMenuItem(value: key, child: Text(labels[key])),
                  ],
                )),
              ],
            )),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.only(top: 6), child: Column(children: [
              for (final field in _fields.entries) ...[
                if (field.key == 'url' && serverType != null) Row(children: [
                  Padding(padding: const EdgeInsets.all(6), child: Text('TYPE', style: TextStyle(color: accent))),
                  DropdownButtonHideUnderline(child: DropdownButton<String>(
                    value: serverType, onChanged: _saving ? null : (_) {},
                    items: [DropdownMenuItem(value: serverType, child: Text(serverType))])),
                ]),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: TextField(
                  controller: field.value, maxLines: field.key == 'password' ? 1 : null, enabled: !_saving,
                  obscureText: field.key == 'password', enableSuggestions: field.key != 'password',
                  autocorrect: field.key != 'password',
                  style: TextStyle(fontSize: 18, color: Color(config['text'])),
                  cursorColor: accent,
                  textAlignVertical: TextAlignVertical.bottom,
                  decoration: ruleInput(labels[field.key] ?? field.key, accent),
                )),
              ],
              if (_error != null) Text(_error!),
            ]))),
          ]),
        ),
      )),
    ]));
  }
}
