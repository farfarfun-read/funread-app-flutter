import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'book':
          _populate(call.arguments);
        case 'cover':
          setState(() {
            _fields['cover']!.text = call.arguments['url'];
            _preview = call.arguments['preview'];
            _revision++;
          });
        case 'save':
          if (_book != null) {
            await _send('save', {
              'type': _type,
              for (final entry in _fields.entries) entry.key: entry.value.text,
            });
          }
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
      _preview = book['cover'];
      _book = book;
    });
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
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
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final types = List<String>.from(config['types']);
    final accent = Color(config['accent']);
    final fg = Color(config['text']);
    final background = Color(config['background']);
    final book = _book;
    Widget field(String name, {bool multi = false}) => TextField(
      controller: _fields[name], maxLines: multi ? null : 1,
      style: TextStyle(color: fg, fontSize: 18), cursorColor: accent,
      decoration: InputDecoration(
        labelText: labels[name], floatingLabelStyle: TextStyle(color: accent),
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
      ),
    );
    return Theme(
      data: ThemeData(useMaterial3: false, brightness: ThemeData.estimateBrightnessForColor(background)),
      child: Material(color: background, child: Column(children: [
        Padding(padding: const EdgeInsets.all(5), child: Row(children: [
          SizedBox(width: 90, height: 126, child: book == null ? null : Semantics(
            label: labels['image'], image: true, child: IgnorePointer(child: AndroidView(
              key: ValueKey(_revision), viewType: 'funread/cover',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: {'cover': _preview, 'name': book['name'], 'author': book['author'], 'origin': book['origin']},
            )),
          )),
          Expanded(child: Padding(padding: const EdgeInsets.all(5), child: Column(children: [
            field('name'), field('author'),
          ]))),
        ])),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          Row(children: [
            Text(labels['type'], style: TextStyle(color: fg)),
            const SizedBox(width: 3),
            Expanded(child: DropdownButton<int>(
              value: _type, isExpanded: true,
              items: [for (final (i, label) in types.indexed) DropdownMenuItem(value: i, child: Text(label))],
              onChanged: (value) { if (value != null) setState(() => _type = value); },
            )),
          ]),
          const SizedBox(height: 5),
          field('cover', multi: true),
          Wrap(alignment: WrapAlignment.end, spacing: 10, children: [
            for (final key in ['choose', 'change', 'refresh'])
              TextButton(
                style: TextButton.styleFrom(foregroundColor: accent, padding: const EdgeInsets.all(5)),
                onPressed: () => _send(key, key == 'refresh' ? _fields['cover']!.text : null),
                child: Text(labels[key]),
              ),
          ]),
          const SizedBox(height: 10),
          field('intro', multi: true),
        ])),
      ])),
    );
  }
}
