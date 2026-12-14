import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/changeSource');

class ChangeSourceResults extends StatefulWidget {
  const ChangeSourceResults({super.key});

  @override
  State<ChangeSourceResults> createState() => _ChangeSourceState();
}

class _ChangeSourceState extends State<ChangeSourceResults> {
  final _controller = ScrollController();
  Map? _config;
  List<Map> _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'rows') {
        final rows = List<Map>.from(call.arguments);
        final firstChanged = rows.isNotEmpty && _rows.isNotEmpty &&
            rows.first['url'] != _rows.first['url'] && rows.any((row) => row['url'] == _rows.first['url']);
        setState(() => _rows = rows);
        if (firstChanged) _scroll('top');
      } else if (call.method == 'dismissPicker' && mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      } else if (call.method == 'scroll') {
        _scroll(call.arguments);
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final rows = await _channel.invokeListMethod<Map>('ready');
      if (!mounted) return;
      setState(() {
        _config = config;
        _rows = rows!;
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _controller.dispose();
    super.dispose();
  }

  double _height(Map row) {
    final lines = 2 + (row['time'] == '' ? 0 : 1) + (row['words'] == '' ? 0 : 1);
    final line = (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble();
    return 20 + math.max(40.0, lines * line) + 1 / MediaQuery.devicePixelRatioOf(context);
  }

  void _scroll(String where) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final end = _controller.position.maxScrollExtent;
      double offset = where == 'bottom' ? end : 0;
      if (where == 'current') {
        final index = _rows.indexWhere((row) => row['current']);
        if (index < 0) return;
        offset = -60;
        for (final row in _rows.take(index)) {
          offset += _height(row);
        }
      }
      _controller.jumpTo(offset.clamp(0.0, end).toDouble());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _act(Map row, String action, [int? score]) async {
    final previous = row['score'];
    if (score != null) setState(() => row['score'] = score);
    try {
      await _channel.invokeMethod<void>(action, {
        'url': row['url'], 'source': row['source'], 'score': ?score,
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (score != null && row['score'] == score) setState(() => row['score'] = previous);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  Future<void> _menu(BuildContext context, Map row) async {
    final box = context.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    await _channel.invokeMethod<void>('pickerOpened');
    if (!context.mounted) {
      await _channel.invokeMethod<void>('pickerClosed');
      return;
    }
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(box.localToGlobal(Offset(0, box.size.height),
        ancestor: overlay) & Size(box.size.width, 0), Offset.zero & overlay.size),
      items: [
        for (final key in ['top', 'bottom', 'edit', 'disable', 'delete'])
          PopupMenuItem(value: key, child: Text(_config!['labels'][key])),
      ],
    ).whenComplete(() => _channel.invokeMethod<void>('pickerClosed'));
    if (mounted && action != null) await _act(row, action);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    if (config == null) return const SizedBox.shrink();
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      body: Scrollbar(controller: _controller, interactive: true, child: ListView.builder(
        padding: EdgeInsets.zero, controller: _controller, itemCount: _rows.length,
        itemExtentBuilder: (i, _) => _height(_rows[i]),
        itemBuilder: (_, i) => Builder(builder: (context) => _item(context, _rows[i], config)),
      )),
    ));
  }

  Widget _item(BuildContext context, Map row, Map config) {
    final int score = row['score'];
    final bool current = row['current'];
    final text = Color(config['text']);
    final secondary = Color(config['secondary']);
    Widget line(String key, [bool primary = false]) => Text(row[key],
      maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: primary ? text : secondary, fontSize: 14, height: 1.35));
    Widget rate(int value, String label, String light, String active) => Expanded(child: Semantics(
      button: true, selected: score == value, label: config['labels'][label],
      child: InkWell(onTap: () => _act(row, 'score', score == value ? 0 : value),
        child: Center(child: Transform.flip(flipY: value < 0, child: Image.memory(config['praise'],
          color: Color(config[score == 0 ? light : active]), width: 20, height: 20)))),
    ));
    return InkWell(
      onTap: current && !config['chapter'] ? null : () => _act(row, 'select'),
      onLongPress: () => _menu(context, row),
      child: Column(children: [
        Expanded(child: Row(children: [
          SizedBox(width: 30, child: Padding(padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(children: [
              if (score >= 0) rate(1, 'like', 'lightRed', 'red'),
              if (score <= 0) rate(-1, 'dislike', 'lightBlue', 'blue'),
            ]))),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(children: [
                Expanded(child: line('name', true)),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: line('author')),
              ]),
              line('last'),
              if (row['words'] != '') line('words'),
              if (row['time'] != '') line('time'),
            ])),
          SizedBox(width: 40, child: current ? Center(child: Image.memory(config['check'],
            width: 24, height: 24, color: text)) : null),
        ])),
        const ReaderDivider(),
      ]),
    );
  }
}
