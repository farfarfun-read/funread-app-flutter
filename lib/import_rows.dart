import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/importRows');

class ImportRowsPanel extends StatefulWidget {
  const ImportRowsPanel({super.key});

  @override
  State<ImportRowsPanel> createState() => _ImportRowsState();
}

class _ImportRowsState extends State<ImportRowsPanel> {
  Map? _config;
  Map _state = const {};
  List _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'changed') _accept(call.arguments);
      if (call.method == 'dismissPicker') {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
      }
    });
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  void _accept(Map data) {
    if (data['revision'] <= (_state['revision'] ?? -1)) return;
    setState(() {
      _state = data;
      if (data['rows'] != null) {
        _rows = data['rows'];
      } else {
        final index = data['index'] as int;
        if (index >= 0 && index < _rows.length) _rows[index] = data['row'];
      }
    });
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      final state = await _channel.invokeMapMethod('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
      _accept(state!);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _send(String action, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(action, args);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  String label(String key) => _config!['labels'][key];

  Future<void> _menu(BuildContext anchor) async {
    final keys = [if (_state['book'] == true) ...['new', 'updated'], 'name', 'keepGroup', 'enabled'];
    final items = <Map>[
      for (final (id, key) in keys.indexed)
        {'id': id, 'title': label(key), 'checkable': _state.containsKey(key), 'checked': _state[key]},
    ];
    await _send('menu', true);
    try {
      if (!anchor.mounted) return;
      final id = await readerActionMenu(anchor, items);
      if (mounted && id != null) await _send(keys[id]);
    } finally {
      if (mounted) await _send('menu', false);
    }
  }

  Widget _toolbar(BuildContext context) {
    final group = _state['group'];
    return SizedBox(height: kToolbarHeight, child: AppBar(
      primary: false, automaticallyImplyLeading: false, title: Text(label('title'), maxLines: 1),
      actions: [
        if (group != null) ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .45),
          child: Builder(builder: (context) => TextButton(
            onPressed: () => _send('group'),
            child: Text(group, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: IconTheme.of(context).color)),
          ))),
        if (_state.containsKey('book')) Builder(builder: (anchor) => IconButton(
          tooltip: label('more'), icon: const Icon(Icons.more_vert), onPressed: () => _menu(anchor))),
      ],
    ));
  }

  Widget _row(BuildContext context, int index) {
    final config = _config!;
    final secondary = TextStyle(color: Color(config['secondary']), fontSize: 14);
    final row = _rows[index] as List;
    void toggle() => _send('toggle', index);
    return Padding(padding: const EdgeInsets.only(left: 8, right: 20), child: Row(children: [
      Expanded(child: MergeSemantics(child: InkWell(
        onTap: toggle,
        child: Row(children: [
          SizedBox(width: 32, height: 40, child: Checkbox(
            value: row[2], activeColor: Color(config['accent']),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
            onChanged: (_) => toggle(),
          )),
          Flexible(child: Text(row[0], maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Color(config['text']), fontSize: 14))),
          Padding(padding: const EdgeInsets.all(8), child: Text(row[1], style: secondary)),
        ]),
      ))),
      Semantics(button: true, child: InkWell(
        onTap: () => _send('open', index),
        child: Padding(padding: const EdgeInsets.all(8), child: Text(label('open'), style: secondary)),
      )),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: TextButton(onPressed: _load, child: Text(_error!)));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final busy = _state['busy'] == true;
    final accent = Color(config['accent']);
    final secondary = Color(config['secondary']);
    final extent = (36 + MediaQuery.textScalerOf(context).scale(16)).ceilToDouble().clamp(52.0, double.infinity);
    return ReaderTheme(config: config, child: Material(
      color: Color(config['background']),
      child: Column(children: [
        _toolbar(context),
        if (busy) LinearProgressIndicator(color: accent),
        if (_state['error'] != null) Flexible(flex: _rows.isEmpty ? 1 : 2,
          child: SingleChildScrollView(padding: const EdgeInsets.all(16),
            child: Semantics(liveRegion: true, child: Text(_state['error'], style: TextStyle(color: secondary))))),
        if (_rows.isNotEmpty) Expanded(flex: 4, child: AbsorbPointer(absorbing: busy, child:
          Scrollbar(interactive: true, child: ListView.builder(
            itemExtent: extent, padding: EdgeInsets.zero, itemCount: _rows.length, itemBuilder: _row,
          ))))
        else if (_state['error'] == null) const Spacer(),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          Expanded(child: Align(alignment: Alignment.centerLeft, child: _rows.isEmpty ? null :
            TextButton(onPressed: busy ? null : () => _send('all'),
              child: Text(_state['count'], style: TextStyle(color: accent), maxLines: 2)))),
          TextButton(onPressed: busy && _rows.isNotEmpty ? null : () => _send('cancel'),
            child: Text(label('cancel'), style: TextStyle(color: secondary))),
          TextButton(onPressed: busy || _rows.isEmpty ? null : () => _send('ok'),
            child: Text(label('ok'), style: TextStyle(color: accent))),
        ])),
      ]),
    ));
  }
}
