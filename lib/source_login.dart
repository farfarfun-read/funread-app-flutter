import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'source_buttons.dart';

class SourceLoginFields extends StatefulWidget {
  const SourceLoginFields({super.key});

  @override
  State<SourceLoginFields> createState() => _LoginState();
}

class _LoginState extends State<SourceLoginFields> {
  static const _channel = MethodChannel('funread/sourceLogin');
  final _content = GlobalKey();
  final _values = <String?>[];
  Map? _config;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'submit' && _config != null) await _send();
    });
    _load();
  }

  Future<void> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (!mounted || config == null) return;
    for (final row in config['rows']) {
      _values.add(row['value']);
    }
    setState(() => _config = config);
  }

  Future<void> _send([int? index]) => _channel.invokeMethod<void>(
    index == null ? 'submit' : 'button', {'values': _values, 'index': ?index});

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _values.clear();
    super.dispose();
  }

  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod<void>('height', height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final text = Color(config['text']);
    _measure();
    return Material(color: Color(config['background']), child: SingleChildScrollView(
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _measure();
          return false;
        },
        child: SizeChangedLayoutNotifier(child: Padding(
          key: _content, padding: const EdgeInsets.fromLTRB(3, 11, 3, 3),
          child: LayoutBuilder(builder: (context, bounds) {
            final controls = <Widget>[];
            final buttons = <Map>[];
            void flush() {
              if (buttons.isEmpty) return;
              controls.add(sourceButtons(context, bounds.maxWidth, buttons, text,
                (row) => _send(row['index']), login: true));
              buttons.clear();
            }
            for (final row in config['rows']) {
              if (row['type'] == 'button') {
                buttons.add(row);
                continue;
              }
              final secret = row['type'] == 'password';
              if (!secret && row['type'] != 'text') continue;
              flush();
              final index = row['index'] as int;
              controls.add(Padding(padding: const EdgeInsets.only(top: 3), child: TextFormField(
                key: ValueKey(index), initialValue: _values[index], obscureText: secret,
                autocorrect: false, enableSuggestions: !secret, maxLines: secret ? 1 : null,
                style: TextStyle(color: text),
                decoration: InputDecoration(labelText: row['title']),
                onChanged: (value) => _values[index] = value,
              )));
            }
            flush();
            return Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: controls);
          }),
        )),
      ),
    ));
  }
}
