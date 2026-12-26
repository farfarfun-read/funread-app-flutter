import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/chapters');

class ChapterListScreen extends StatefulWidget {
  const ChapterListScreen({super.key});

  @override
  State<ChapterListScreen> createState() => _ChapterListScreenState();
}

class _ChapterListScreenState extends State<ChapterListScreen> {
  final _controller = ScrollController();
  final _pages = <int, Future<List?>>{};
  final _cached = <int>{};
  Map? _config;
  Map _state = {};
  late TextScaler _scale;
  late double _divider;
  bool get _picker => _config?['picker'] == true;
  bool _words = false;
  bool _failed = false;

  Color color(String key) => Color(_config![key]);
  String label(String key) => _config!['labels'][key];
  List get _meta => _state['meta'] ?? const [];

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'list':
          _replace(call.arguments);
        case 'cached':
          setState(() => _cached.add(call.arguments));
        case 'words':
          setState(() => _words = call.arguments);
      }
    });
    _load();
  }

  Future<void> _load() async {
    try {
      _config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      final state = await _channel.invokeMapMethod('ready');
      if (mounted && state != null) _replace(state);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _controller.dispose();
    super.dispose();
  }

  void _replace(Map state) {
    if ((_state['generation'] ?? 0) > (state['generation'] ?? 0)) return;
    setState(() {
      _failed = false;
      _state = state;
      _pages.clear();
      _cached.clear();
      _words = state['words'];
    });
    if (_meta.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(state, _state)) _jump(state['start']);
      });
    }
  }

  double _height(int index) {
    final second = _meta[index] == 1 || (_words && _meta[index] == 2);
    return 24 + _divider + math.max(24.0, (_scale.scale(14) * 1.4).ceilToDouble() +
        (second ? (_scale.scale(12) * 1.4).ceilToDouble() : 0.0));
  }

  void _jump(int index) {
    if (!_controller.hasClients || _meta.isEmpty) return;
    double offset = 0;
    for (var i = 0; i < math.min(index, _meta.length); i++) {
      offset += _height(i);
    }
    _controller.jumpTo(math.min(offset, _controller.position.maxScrollExtent));
  }

  Map<String, int> _arguments(int index) => {'position': index, 'generation': _state['generation']};

  Widget _row(int index) {
    final start = index - index % 48;
    final future = _pages.putIfAbsent(start, () =>
        _channel.invokeListMethod('page', _arguments(start)));
    return FutureBuilder<List?>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return IconButton(onPressed: () => setState(() => _pages.remove(start)),
              tooltip: label('retry'), icon: const Icon(Icons.refresh));
        }
        final page = snapshot.data;
        if (page == null || snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final row = page[index - start] as List;
        final current = row[0] == _state['current'];
        final volume = row[4] == true;
        final tag = volume ? '' : row[2] ?? '';
        final count = volume || !_words ? '' : row[3] ?? '';
        final secondary = color('secondary');
        final style = TextStyle(color: secondary, fontSize: 12, height: 1.4);
        return Material(
          color: volume ? color('volume') : color('background'),
          child: InkWell(
            onTap: () => _channel.invokeMethod('open', _arguments(index)),
            onLongPress: _picker ? null : () => _channel.invokeMethod('title', _arguments(index)),
            child: Column(children: [
              Expanded(child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  if (row[5]) Padding(padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Icon(Icons.lock_outline, size: 16, color: secondary)),
                  Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(row[1], maxLines: 1, overflow: TextOverflow.clip,
                          style: TextStyle(fontSize: 14, height: 1.4, color: color(current ? 'accent' : 'text'))),
                      if (tag.isNotEmpty || count.isNotEmpty) Row(children: [
                        if (count.isNotEmpty) Flexible(child: Padding(
                          padding: const EdgeInsetsDirectional.only(end: 18),
                          child: Text(count, maxLines: 1, overflow: TextOverflow.clip, style: style))),
                        if (tag.isNotEmpty) Flexible(child: Text(tag, maxLines: 1,
                            overflow: TextOverflow.clip, style: style)),
                      ]),
                    ],
                  )),
                  SizedBox(width: 24, child: current || (!row[6] && !_cached.contains(row[0]))
                      ? Icon(current ? Icons.check : Icons.cloud_outlined, size: 16, color: secondary,
                          semanticLabel: label('success')) : null),
                ]),
              )),
              if (!_picker) ReaderDivider(color: Color(_config!['divider'] ?? 0x8fe0e0e0)),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _scale = MediaQuery.textScalerOf(context);
    _divider = _picker ? 0 : 1 / MediaQuery.devicePixelRatioOf(context);
    if (_failed) return Material(child: Center(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh))));
    if (_config == null || _state['label'] == null) return const SizedBox.shrink();
    final bar = color(_picker ? 'background' : 'bar');
    final fg = readerBrightness(bar) == Brightness.dark ? Colors.white : Colors.black87;
    Widget arrow(bool up) => SizedBox.square(dimension: 36, child: IconButton(
      onPressed: () => _jump(up ? 0 : _meta.length),
      tooltip: label(up ? 'top' : 'bottom'),
      padding: EdgeInsets.zero,
      icon: Icon(up ? Icons.arrow_drop_up : Icons.arrow_drop_down, color: fg),
    ));
    return Material(color: color('background'), child: Column(children: [
      Expanded(child: ListView.builder(
        controller: _controller, padding: EdgeInsets.zero, itemCount: _meta.length,
        itemExtentBuilder: (index, _) => index < _meta.length ? _height(index) : null,
        itemBuilder: (_, index) => _row(index),
      )),
      if (!_picker) Material(color: bar, child: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          Expanded(child: InkWell(onTap: () => _jump(_state['focus'] ?? _state['current']), child: Container(
            height: 36, alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(_state['label'], maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: fg)),
          ))),
          arrow(true), arrow(false),
        ]),
      ))),
    ]));
  }
}
