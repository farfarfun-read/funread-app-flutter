import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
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
    final accent = Color(config['accent']);
    _measure();
    return ReaderTheme(config: config, child: Material(color: Color(config['background']),
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
      clipBehavior: Clip.antiAlias, child: SingleChildScrollView(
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
                (row) => _send(row['index']), loginColor: Color(config['button']), pressed: Color(config['pressed'])));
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
              controls.add(Padding(padding: const EdgeInsets.fromLTRB(4, 3, 4, 0), child: TextFormField(
                key: ValueKey(index), initialValue: _values[index], obscureText: secret,
                autocorrect: false, enableSuggestions: !secret, maxLines: secret ? 1 : null,
                cursorColor: accent, style: TextStyle(fontSize: 18, height: 1.17, color: text, letterSpacing: 0),
                decoration: ruleInput(row['title'], accent),
                onChanged: (value) => _values[index] = value,
              )));
            }
            flush();
            return Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: controls);
          }),
        )),
      ),
    )));
  }
}

class WebLoginActions extends StatefulWidget {
  const WebLoginActions({super.key}) : browser = false;
  const WebLoginActions.browser({super.key}) : browser = true;
  final bool browser;

  @override
  State<WebLoginActions> createState() => _WebLoginState();
}

class _WebLoginState extends State<WebLoginActions> {
  late final _channel = MethodChannel(widget.browser ? 'funread/browserActions' : 'funread/webLogin');
  late final _config = _channel.invokeMapMethod('config');
  String? _title;
  String? _star;

  @override
  void initState() {
    super.initState();
    if (widget.browser) {
      _channel.setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'title') setState(() => _title = call.arguments as String);
        if (call.method == 'star') setState(() => _star = call.arguments as String);
      });
    }
  }

  @override
  void dispose() {
    if (widget.browser) _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final primary = config['ink'] == true ? Colors.white : Color(config['primary']);
    final foreground = readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white;
    final star = _star ?? config['star'];
    Widget action(String label, String icon, String method) => IconButton(
      tooltip: config['labels'][label],
      icon: Image.memory(config[icon], width: 24, height: 24, color: foreground),
      onPressed: () => _channel.invokeMethod<void>(method),
    );
    return Material(color: primary, child: Row(children: [
      if (!widget.browser) const SizedBox(width: 16),
      Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Flexible(child: Text(_title ?? config['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: foreground, fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: 0))),
        if ((config['subtitle'] as String?)?.isNotEmpty == true)
          Flexible(child: Text(config['subtitle'], maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: foreground, fontSize: 14, letterSpacing: 0))),
      ])),
      if (star == null) action('ok', 'check', 'confirm') else ...[
        action('refresh', 'refresh', 'refresh'),
        if (star != '') action(star, star, 'favorite'),
      ],
    ]));
  });
}
