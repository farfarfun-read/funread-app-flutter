import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'reader_cover.dart';

const _channel = MethodChannel('funread/editBook');

class EditBookScreen extends StatefulWidget {
  const EditBookScreen({super.key});

  @override
  State<EditBookScreen> createState() => _EditBookScreenState();
}

class _EditBookScreenState extends State<EditBookScreen> {
  final _fields = {
    for (final name in ['name', 'author', 'cover', 'intro']) name: TextEditingController(),
  };
  Map? _config;
  Map? _book;
  int _type = 0;
  String? _preview;
  int _revision = 0;
  bool _importingCover = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'book':
          _populate(call.arguments);
        case 'coverLoading':
          setState(() => _importingCover = call.arguments);
        case 'cover':
          setState(() {
            _fields['cover']!.text = call.arguments['url'];
            _preview = call.arguments['preview'];
            _revision++;
          });
      }
    });
    _load();
  }

  Future<void> _send(String action, [Object? args]) async {
    try {
      await _channel.invokeMethod(action, args);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _populate(Map? book) {
    if (book == null || _book != null) return;
    for (final entry in _fields.entries) {
      entry.value.text = book[entry.key] ?? '';
    }
    setState(() {
      _type = book['type'];
      _importingCover = book['importingCover'] == true;
      _preview = book['cover'];
      _book = book;
    });
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      config['artwork'] = await coverSettings(context, _channel);
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
      final book = await _channel.invokeMapMethod('ready');
      if (mounted) _populate(book);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_error != null) {
      return Material(child: Center(child: IconButton(
        icon: const Icon(Icons.refresh), tooltip: _error, onPressed: _load,
      )));
    }
    final book = _book;
    if (config == null || book == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final types = List<String>.from(config['types']);
    final accent = Color(config['accent']);
    final fg = Color(config['text']);
    final background = Color(config['background']);
    final secondary = Color(config['secondary'] ?? config['text']);
    Widget field(String name, {bool multi = false}) => TextField(
      controller: _fields[name], maxLines: multi ? null : 1, readOnly: name == 'cover' && _importingCover,
      textInputAction: multi ? TextInputAction.newline : TextInputAction.next,
      style: TextStyle(color: fg, fontSize: 18), cursorColor: accent,
      decoration: InputDecoration(
        labelText: labels[name], isDense: true,
        contentPadding: EdgeInsets.fromLTRB(4, multi ? 8 : 10, 4, multi ? 2 : 6),
        labelStyle: TextStyle(color: name == 'cover' ? accent : secondary),
        floatingLabelStyle: TextStyle(fontSize: 16, color: accent),
        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: secondary)),
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
      ),
    );
    return ReaderTheme(
      config: config,
      child: Scaffold(
        backgroundColor: background, resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: BackButton(onPressed: () => _send('back')),
          title: Text(labels['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: labels['save'], icon: ImageIcon(MemoryImage(config['save'])),
              onPressed: _importingCover ? null : () => _send('save', {
                'type': _type,
                for (final entry in _fields.entries) entry.key: entry.value.text,
              })),
          ],
        ),
        body: Column(children: [
          Padding(padding: const EdgeInsets.all(5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 90, height: 126, child: Semantics(
              label: labels['image'], image: true,
              child: _importingCover ? const Center(child: CircularProgressIndicator()) : ReaderCover(
                key: ValueKey(_revision), channel: _channel, settings: config['artwork'],
                path: _preview, name: book['name'], author: book['author'], accent: accent,
              ),
            )),
            Expanded(child: Padding(padding: const EdgeInsets.only(left: 5, right: 9), child: Column(children: [
              field('name'), field('author'),
            ]))),
          ])),
          Expanded(child: ListView(padding: EdgeInsets.zero, children: [
            Row(children: [
              const SizedBox(width: 12),
              Text(labels['type'], style: TextStyle(color: secondary)),
              const SizedBox(width: 10),
              Flexible(child: SizedBox(width: 87, child: DropdownButtonHideUnderline(child: DropdownButton<int>(
                value: _type, isDense: true, isExpanded: true, style: TextStyle(fontSize: 16, color: fg),
                items: [for (final (i, label) in types.indexed) DropdownMenuItem(value: i, child: Text(label))],
                onChanged: (value) { if (value != null) setState(() => _type = value); },
              )))),
            ]),
            const SizedBox(height: 7),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: field('cover', multi: true)),
            Padding(padding: const EdgeInsets.fromLTRB(5, 6, 5, 0), child: Wrap(spacing: 10, runSpacing: 5, children: [
              for (final key in ['choose', 'change', 'refresh'])
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: secondary, padding: const EdgeInsets.all(5),
                    minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    side: BorderSide(color: secondary), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(1)),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
                  ),
                  onPressed: _importingCover ? null : () => _send(key, key == 'refresh' ? _fields['cover']!.text : null),
                  child: Text(labels[key], style: const TextStyle(fontSize: 14)),
                ),
            ])),
            const SizedBox(height: 10),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: field('intro', multi: true)),
          ])),
        ]),
      ),
    );
  }
}
