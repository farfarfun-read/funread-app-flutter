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
  final _values = <String?>[];
  Map? _config;

  @override
  void initState() {
    super.initState();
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
    _values.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final text = Color(config['text']);
    final accent = Color(config['accent']);
    final labels = config['labels'];
    return ReaderTheme(config: config, child: Center(child: Material(
      color: Color(config['background']), borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias, child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: kToolbarHeight, child: AppBar(
          primary: false, automaticallyImplyLeading: false,
          title: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: labels['ok'], onPressed: _send, icon: ImageIcon(MemoryImage(config['check']))),
            PopupMenuButton<String>(
              tooltip: labels['more'],
              onSelected: (key) => _channel.invokeMethod<void>(key),
              itemBuilder: (_) => [
                for (final key in ['header', 'remove', 'log']) PopupMenuItem(value: key, child: Text(labels[key])),
              ],
            ),
          ],
        )),
        Flexible(child: SingleChildScrollView(child: Padding(
          padding: const EdgeInsets.fromLTRB(3, 11, 3, 3),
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
        ))),
      ]),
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
  bool? _playing;
  int? _width;

  @override
  void initState() {
    super.initState();
    if (widget.browser) {
      _channel.setMethodCallHandler((call) async {
        if (!mounted) return;
        if (call.method == 'title') setState(() => _title = call.arguments as String);
        if (call.method == 'playing') setState(() => _playing = call.arguments as bool);
        if (call.method == 'width') setState(() => _width = call.arguments as int);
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
    final width = _width ?? (config['width'] as int?) ?? 0;
    final speech = (_playing ?? (config['playing'] == true)) ? 'stop' : 'read';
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
        if (width >= 360) action('share', 'share', 'share'),
        if (width >= 500) action(speech, speech, 'speech'),
      ],
      if (config['labels']['more'] != null) IconButton(
        tooltip: config['labels']['more'], icon: Icon(Icons.more_vert, color: foreground),
        onPressed: () => _channel.invokeMethod<void>('more'),
      ),
    ]));
  });
}
