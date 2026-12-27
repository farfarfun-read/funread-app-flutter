import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

const _channel = MethodChannel('funread/keyboardAssists');

class KeyboardAssists extends StatefulWidget {
  const KeyboardAssists({super.key});

  @override
  State<KeyboardAssists> createState() => _KeyboardAssistsState();
}

class _KeyboardAssistsState extends State<KeyboardAssists> {
  Map? _config;
  List<Map> _rows = [];
  int _revision = 0;
  bool _busy = false;
  bool _failed = false;
  bool _editing = false;

  String label(String key) => _config!['labels'][key];

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && _editing && call.method == 'dismissPicker') Navigator.pop(context);
    });
    _send('load');
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _send(String action, [Map? data]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _config ??= await _channel.invokeMapMethod('config');
      final state = (await _channel.invokeMapMethod(action,
          data == null ? null : {...data, 'revision': _revision}))!;
      final rows = await compute(storedRows, (state['store'] as int, 'keyboardAssists'));
      if (!mounted) return;
      setState(() {
        _revision = state['revision'];
        _rows = rows;
        _failed = false;
      });
    } on Exception {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(BuildContext context, [int? index]) async {
    if (_busy || _editing) return;
    var key = index == null ? '' : _rows[index]['key'] as String;
    var value = index == null ? '' : _rows[index]['value'] as String;
    _editing = true;
    _channel.invokeMethod<void>('open');
    final ok = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      scrollable: true, title: Text(label(index == null ? 'add' : 'edit')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(initialValue: key, onChanged: (text) => key = text,
          decoration: const InputDecoration(labelText: 'key')),
        TextFormField(initialValue: value, onChanged: (text) => value = text, maxLines: null,
          decoration: const InputDecoration(labelText: 'value')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(label('cancel'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(label('ok'))),
      ],
    ));
    _editing = false;
    if (!mounted) return;
    await _channel.invokeMethod<void>('close');
    if (mounted && ok == true) {
      await _send('save', {'index': ?index, 'key': key, 'value': value});
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_failed) {
      return Material(child: Center(child: TextButton.icon(
        icon: const Icon(Icons.refresh), label: Text(config == null ? 'Retry' : label('retry')),
        onPressed: _busy ? null : () => _send('load'))));
    }
    if (config == null) return const Center(child: CircularProgressIndicator());
    return ReaderTheme(config: config, child: Builder(builder: (context) => Scaffold(
      backgroundColor: Color(config['background']),
      appBar: AppBar(automaticallyImplyLeading: false, primary: false,
        title: Text(label('title')), actions: [
          IconButton(tooltip: label('add'), icon: const Icon(Icons.add),
            onPressed: _busy ? null : () => _edit(context)),
        ]),
      body: AbsorbPointer(absorbing: _busy, child: ReorderableListView.builder(
        padding: EdgeInsets.zero, buildDefaultDragHandles: false, itemCount: _rows.length,
        onReorderItem: (from, to) {
          if (from != to) _send('move', {'index': from, 'target': to});
        },
        itemBuilder: (context, index) {
          final row = _rows[index];
          return ReorderableDelayedDragStartListener(
            key: ValueKey((row['type'], row['key'])), index: index,
            child: DecoratedBox(decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(config['divider'])))),
              child: ListTile(onTap: () => _edit(context, index),
                contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
                title: Text(row['key'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: Color(config['text']))),
                trailing: IconButton(tooltip: label('delete'), icon: const Icon(Icons.clear_all),
                  onPressed: () => _send('delete', {'index': index})))));
        },
      )),
    )));
  }
}

Future<List<Map>> keyboardKeys(int store) async {
  if (store == 0) return [];
  try {
    final rows = await compute(storedRows, (store, 'keyboardAssists'));
    return rows.where((row) => row['type'] == 0).toList();
  } on FormatException {
    return [];
  }
}

class KeyboardBar extends StatelessWidget {
  const KeyboardBar({super.key, required this.channel, required this.rows, required this.insert});

  final MethodChannel channel;
  final Future<List<Map>>? rows;
  final ValueChanged<String> insert;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset <= 0) return const SizedBox.shrink();
    return FutureBuilder<List<Map>>(
      future: rows, builder: (context, snapshot) => _bar(context, inset, snapshot.data ?? const []),
    );
  }

  Widget _bar(BuildContext context, double inset, List<Map> rows) {
    final theme = Theme.of(context);
    return Padding(padding: EdgeInsets.only(bottom: inset), child: Material(
      color: theme.cardColor,
      child: SizedBox(height: 48, child: ListView.builder(
        scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 5),
        itemCount: rows.length + 1,
        itemBuilder: (_, index) {
          final help = index == 0;
          return Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
            child: Material(color: theme.focusColor, borderRadius: BorderRadius.circular(16),
              child: InkWell(borderRadius: BorderRadius.circular(16),
                onTap: () {
                  if (help) {
                    channel.invokeMethod<void>('keyboardHelp');
                  } else {
                    final value = rows[index - 1]['value'] as String;
                    if (value.trim().isNotEmpty) insert(value);
                  }
                },
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(child: Text(help ? '❓' : rows[index - 1]['key'], maxLines: 1,
                    style: const TextStyle(fontSize: 14)))))));
        },
      )),
    ));
  }
}
