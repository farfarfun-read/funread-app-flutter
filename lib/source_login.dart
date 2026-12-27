import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'notice.dart';
import 'reader_theme.dart';
import 'source_buttons.dart';

class SourceLoginFields extends StatefulWidget {
  const SourceLoginFields({super.key});

  @override
  State<SourceLoginFields> createState() => _LoginState();
}

class _LoginState extends State<SourceLoginFields> {
  static const _channel = MethodChannel('funread/sourceLogin');
  final _fields = <TextEditingController?>[];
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
      final input = row['type'] == 'text' || row['type'] == 'password';
      _fields.add(input ? TextEditingController(text: row['value']) : null);
    }
    setState(() => _config = config);
  }

  Future<void> _send([int? index]) => _channel.invokeMethod<void>(
    index == null ? 'submit' : 'button',
    {'values': [for (final field in _fields) field?.text], 'index': ?index});

  @override
  void dispose() {
    for (final field in _fields) {
      field?.dispose();
    }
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
                key: ValueKey(index), controller: _fields[index], obscureText: secret,
                autocorrect: false, enableSuggestions: !secret, maxLines: secret ? 1 : null,
                cursorColor: accent, style: TextStyle(fontSize: 18, height: 1.17, color: text, letterSpacing: 0),
                decoration: ruleInput(row['title'], accent),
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
  const WebLoginActions({super.key});

  @override
  State<WebLoginActions> createState() => _WebLoginState();
}

class _WebLoginState extends State<WebLoginActions> {
  static const _channel = MethodChannel('funread/browserActions');
  Map? _config;
  final _changes = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted) setState(() => _changes[call.method] = call.arguments);
    });
    _channel.invokeMapMethod('config').then((value) {
      if (mounted) setState(() => _config = value);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_config == null) return const SizedBox.shrink();
    final config = {..._config!, ..._changes};
    final dimensions = config['dimensions'] as List;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final top = (dimensions[0] as int) / pixelRatio;
    final height = (dimensions[1] as int) / pixelRatio;
    final login = config['login'] == true;
    final progress = config['progress'] as int;
    final notice = config['notice'] as Map?;
    final primary = config['ink'] == true ? Colors.white : Color(config['primary']);
    final foreground = readerBrightness(primary) == Brightness.light ? Colors.black87 : Colors.white;
    final star = config['star'];
    final width = dimensions[2] as int;
    final speech = config['playing'] == true ? 'stop' : 'read';
    Widget action(String label, String icon, String method) => IconButton(
      tooltip: config['labels'][label],
      icon: Image.memory(config[icon], width: 24, height: 24, color: foreground),
      onPressed: () => _channel.invokeMethod<void>(method),
    );
    final buttons = Row(children: [
      if (!login) SizedBox(width: 56, child: BackButton(
        color: foreground, onPressed: () => _channel.invokeMethod<void>('back'),
      )),
      const SizedBox(width: 16),
      Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Flexible(child: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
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
      if (!login) IconButton(
        tooltip: config['labels']['more'], icon: Icon(Icons.more_vert, color: foreground),
        onPressed: () => _channel.invokeMethod<void>('more'),
      ),
    ]);
    return Stack(children: [
      if (height > 0) ...[
        Positioned(top: 0, left: 0, right: 0, height: top + height,
          child: Material(color: primary, elevation: (config['elevation'] as num).toDouble(),
            child: Padding(padding: EdgeInsets.only(top: top), child: buttons))),
        if (config['ink'] == true) Positioned(top: top + height - 1, left: 0, right: 0, height: 1,
          child: const ColoredBox(color: Color(0x66666666))),
      ],
      if (progress > 0 && progress < 100) Positioned(
        top: height > 0 ? top + height : 0, left: 0, right: 0, height: 1,
        child: FractionallySizedBox(widthFactor: progress / 100, alignment: Alignment.centerLeft,
          child: ColoredBox(color: Color(config['accent']))),
      ),
      if (notice != null) Positioned(left: 0, right: 0, bottom: MediaQuery.viewInsetsOf(context).bottom,
        child: ReaderNotice(
          key: ValueKey(notice['id']), message: notice['text'], label: notice['label'],
          onTop: (y) => _channel.invokeMethod<void>('noticeTop', {'id': notice['id'], 'top': y}),
          accept: () => _channel.invokeMethod<void>('accept', {'id': notice['id']}),
          close: () => _channel.invokeMethod<void>('dismiss', {'id': notice['id']}),
        )),
    ]);
  }
}
