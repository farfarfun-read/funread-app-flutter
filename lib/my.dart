import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/my');

class MyScreen extends StatefulWidget {
  const MyScreen({super.key});

  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<dynamic, dynamic>? _config;
  Map<dynamic, dynamic>? _service;
  String? _theme;
  bool _failed = false;

  bool get running => _service?['running'] == true;
  Color color(String key) => Color(_config![key] as int);
  String label(String key) => _config!['labels'][key] as String;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'service') setState(() => _service = call.arguments);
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
      final data = (await _channel.invokeMapMethod('config'))!;
      if (mounted) {
        setState(() {
          _config = data;
          _service ??= data['service'];
          _theme = data['theme'];
        });
      }
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _invoke(String action, [Object? value]) async {
    try {
      await _channel.invokeMethod<void>(action, value);
      if (mounted && action == 'themeMode') setState(() => _theme = value as String);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? error.code)),
        );
      }
    }
  }

  Future<void> _chooseTheme(String title) async {
    final choices = _config!['choices'] as List;
    final values = _config!['values'] as List;
    final value = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          RadioGroup<String>(
            groupValue: _theme,
            onChanged: (value) => Navigator.pop(context, value),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, name) in choices.indexed)
                RadioListTile<String>(
                  title: Text(name), value: values[i], activeColor: color('accent'),
                ),
            ]),
          ),
          Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(
            onPressed: () => Navigator.pop(context), child: Text(label('cancel')),
          )),
        ],
      ),
    );
    if (value != null && mounted) await _invoke('themeMode', value);
  }

  Future<void> _address() async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'copy'), child: const Text('复制地址')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'open'), child: const Text('浏览器打开')),
      ]),
    );
    if (mounted && running && action != null) await _invoke(action);
  }

  Widget _row(Map entry) {
    final key = entry['key'] as String?;
    final title = entry['title'] as String;
    if (key == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 21, 16, 6),
        child: Text(title, style: TextStyle(
          fontSize: 13, fontWeight: FontWeight.bold, color: color('accent'),
        )),
      );
    }
    final service = key == 'webService';
    final address = running ? _service!['address'] as String? : null;
    final hasAddress = service && address != null && address.isNotEmpty;
    final summary = hasAddress ? address : entry['description'];
    final selected = (_config!['values'] as List).indexOf(_theme);
    return MergeSemantics(child: InkWell(
      onTap: () {
        if (key == 'themeMode') {
          _chooseTheme(title);
        } else {
          _invoke(key, service ? !running : null);
        }
      },
      onLongPress: hasAddress ? _address : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        child: Row(children: [
          if (entry['icon'] != null) ...[
            Image.memory(entry['icon'], width: 24, height: 24, color: color('accent'),
              excludeFromSemantics: true),
            const SizedBox(width: 16),
          ],
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, color: color('text'))),
            if (summary != null && summary != '') ...[
              const SizedBox(height: 3),
              Text(summary, style: TextStyle(fontSize: 13, color: color('secondary'))),
            ],
          ])),
          if (service)
            Switch(value: running, activeThumbColor: color('accent'),
              onChanged: (value) => _invoke(key, value)),
          if (key == 'themeMode' && selected >= 0)
            Flexible(fit: FlexFit.loose, child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0x10000000), borderRadius: BorderRadius.circular(6),
                ),
                child: Text(_config!['choices'][selected], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: color('text'))),
              ),
            )),
        ]),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_config == null) {
      return Center(child: _failed
          ? IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
          : const CircularProgressIndicator());
    }
    final primary = color('primary');
    final background = color('background');
    final rows = _config!['rows'] as List;
    return Theme(
      data: ThemeData(brightness: readerBrightness(background), useMaterial3: false),
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          automaticallyImplyLeading: false, toolbarHeight: kToolbarHeight,
          shadowColor: const Color(0x55000000),
          elevation: (_config!['elevation'] as num?)?.toDouble(),
          title: Text(label('title')), backgroundColor: primary,
          foregroundColor: readerBrightness(primary) == Brightness.dark
              ? Colors.white : Colors.black87,
          actions: [
            IconButton(tooltip: label('help'), icon: const Icon(Icons.help),
              onPressed: () => _invoke('help')),
          ],
        ),
        body: ListView.builder(
          padding: EdgeInsets.zero, itemCount: rows.length,
          itemBuilder: (_, i) => _row(rows[i]),
        ),
      ),
    );
  }
}
