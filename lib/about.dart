import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'document.dart';
import 'reader_theme.dart';

const _channel = MethodChannel('funread/about');

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  Map? _config;
  bool _checking = false;
  String? _error;

  String label(String key) => _config!['labels'][key];
  Color color(String key) => Color(_config![key]);

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'checking') setState(() => _checking = call.arguments);
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (mounted) {
        setState(() {
          _config = config;
          _checking = config!['checking'];
          _error = null;
        });
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  Future<void> _invoke(String key) async {
    try {
      await _channel.invokeMethod<void>(key);
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  Widget _card() {
    final accent = color('accent');
    final onAccent = accent.computeLuminance() > .22 ? Colors.black : Colors.white;
    final tinted = accent.withValues(alpha: color('pill').a);
    final String version = _config!['version'];
    final name = label('name');
    final description = label('description');
    final start = description.indexOf(name);
    Widget pill(String text, bool primary) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: primary ? tinted : color('pill')),
      child: Text(text, style: TextStyle(fontSize: 12, height: 1.4,
        color: primary ? onAccent : color('secondary'), fontWeight: primary ? FontWeight.bold : FontWeight.normal)),
    );
    Widget button(bool update) {
      final key = update ? 'check_update' : 'update_log';
      final busy = update && _checking;
      return Opacity(opacity: busy ? .65 : 1, child: Material(
        color: update ? tinted : color('pill'), shape: const StadiumBorder(), clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: busy ? null : () => _invoke(key), child: Container(
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: update ? 20 : 17),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (update) ...[
              ImageIcon(MemoryImage(_config!['update']), color: onAccent, size: 24),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label(busy ? 'checking' : key), textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: update ? onAccent : color('text'),
                height: update ? null : 1.12,
                fontWeight: update ? FontWeight.bold : FontWeight.normal))),
          ]),
        )),
      ));
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(color: color('card'), borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 1, offset: Offset(0, .5))]),
      child: Column(children: [
        ClipRRect(borderRadius: BorderRadius.circular(16),
          child: Image.memory(_config!['icon'], width: 68, height: 68, excludeFromSemantics: true)),
        const SizedBox(height: 12),
        Text(name, style: TextStyle(fontSize: 21, height: 1.35, color: color('text'), fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
          pill(version.toLowerCase().startsWith('v') ? version : 'v$version', true),
          pill(label('license'), false),
        ]),
        const SizedBox(height: 12),
        Text.rich(TextSpan(children: [
          if (start < 0) TextSpan(text: description) else ...[
            TextSpan(text: description.substring(0, start)),
            TextSpan(text: name, style: TextStyle(color: accent)),
            TextSpan(text: description.substring(start + name.length)),
          ],
        ]), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.55,
          letterSpacing: 0, color: color('secondary'))),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(flex: 3, child: button(true)),
          const SizedBox(width: 10),
          Flexible(child: button(false)),
        ]),
      ]),
    );
  }

  Widget _row(Map row) {
    if (row['key'] == null) {
      return Semantics(header: true, child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(row['title'], style: TextStyle(fontSize: 13, height: 1.4,
          fontWeight: FontWeight.bold, color: color('accent'))),
      ));
    }
    return InkWell(onTap: () => _invoke(row['key']), child: Container(
      alignment: AlignmentDirectional.centerStart,
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(row['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 16, height: 1.4, letterSpacing: 0, color: color('text'))),
        if (row['description'] != null)
          Padding(padding: const EdgeInsets.only(top: 3),
            child: Text(row['description'], style: TextStyle(fontSize: 13, height: 1.4, letterSpacing: 0, color: color('summary')))),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return Scaffold(body: Center(child: _error == null ? const CircularProgressIndicator()
        : TextButton(onPressed: _load, child: Text(_error!))));
    }
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: color('background'),
      appBar: AppBar(
        leading: const BackButton(onPressed: SystemNavigator.pop),
        title: Text(label('title'), style: const TextStyle(letterSpacing: 0, fontWeight: FontWeight.bold)),
        actionsIconTheme: IconThemeData(color: color('menuColor')),
        actions: [
          for (final key in ['share', 'scoring']) IconButton(
            tooltip: label(key), icon: ImageIcon(MemoryImage(config[key])), onPressed: () => _invoke(key)),
        ],
      ),
      body: ListView(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
        children: [_card(), for (final row in config['rows']) _row(row)]),
    ));
  }
}

class UpdatePanel extends StatefulWidget {
  const UpdatePanel({super.key});

  @override
  State<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<UpdatePanel> {
  static const _channel = MethodChannel('funread/update');
  late final _config = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final labels = config['labels'];
      final accent = Color(config['accent']);
      final onAccent = readerBrightness(accent) == Brightness.light ? Colors.black : Colors.white;
      final pill = Color(config['pill']);
      void download() => _channel.invokeMethod<void>('download');
      Widget button(bool primary) => Flexible(child: Material(
        // Android tints the original pill with SRC_IN, preserving the drawable alpha.
        color: primary ? accent.withValues(alpha: accent.a * pill.a) : pill,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Semantics(button: true, child: InkWell(
          onTap: primary ? download : () => _channel.invokeMethod<void>('page'),
          child: Container(height: 36,
            padding: EdgeInsets.symmetric(horizontal: primary ? 18 : 14),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(labels[primary ? 'now' : 'page'],
              style: TextStyle(fontSize: 13, letterSpacing: 0,
                fontWeight: primary ? FontWeight.bold : FontWeight.normal,
                color: primary ? onAccent : Color(config['text']))))),
        )),
      ));
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          SizedBox(height: kToolbarHeight, child: AppBar(
            primary: false, automaticallyImplyLeading: false, elevation: 0,
            title: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [Builder(builder: (context) => TextButton(
              onPressed: download,
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).appBarTheme.foregroundColor),
              child: Text((labels['download'] as String).toUpperCase()),
            ))],
          )),
          Expanded(child: ReaderDocument(channel: _channel, content: config['content'],
            markdown: true, notes: true, color: Color(config['secondary']))),
          ColoredBox(color: Color(config['divider']), child: const SizedBox(width: double.infinity, height: 1)),
          Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.end,
              children: [button(false), const SizedBox(width: 10), button(true)])),
        ]),
      ));
    },
  );
}
