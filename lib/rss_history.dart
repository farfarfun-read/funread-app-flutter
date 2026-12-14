import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/rssHistory');

class RssHistoryPanel extends StatefulWidget {
  const RssHistoryPanel({super.key});

  @override
  State<RssHistoryPanel> createState() => _RssHistoryState();
}

class _RssHistoryState extends State<RssHistoryPanel> {
  Map? _config;
  List<Map> _rows = [];
  bool _failed = false;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'cleared') setState(() => _rows = []);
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
      final rows = await _channel.invokeListMethod<Map>('rows');
      if (!mounted) return;
      setState(() {
        _config = config;
        _rows = rows!;
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget _record(int index) {
    final row = _rows[index];
    final String record = row['record'];
    final links = row['links'] as List;
    final parts = <Widget>[];
    var cursor = 0;
    for (var i = 0; i < links.length; i++) {
      final int start = links[i][0], end = links[i][1];
      if (cursor < start) parts.add(Text(record.substring(cursor, start)));
      parts.add(Semantics(link: true, child: InkWell(
        onTap: () => _channel.invokeMethod('open', {'index': index, 'link': i}),
        child: Text(record.substring(start, end), style: TextStyle(
          color: Color(_config!['accent']), decoration: TextDecoration.underline)),
      )));
      cursor = end;
    }
    if (cursor < record.length) parts.add(Text(record.substring(cursor)));
    return Padding(padding: const EdgeInsets.all(6), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Text(row['title'], maxLines: 1)),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: parts)),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return Material(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh)));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final primary = Color(config['primary']);
    final onPrimary = ThemeData.estimateBrightnessForColor(primary) == Brightness.light
        ? Colors.black87 : Colors.white;
    final lineHeight = (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble();
    final extent = 2 * lineHeight + 12;
    final height = (kToolbarHeight + extent * _rows.length).ceil();
    if (_height != height) {
      _height = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _channel.invokeMethod('height', height);
      });
    }
    return Material(
      color: Color(config['background']),
      textStyle: TextStyle(color: Color(config['secondary']), fontSize: 14, height: 1.35),
      child: Column(children: [
        Material(color: primary, child: SizedBox(height: kToolbarHeight, child: Row(children: [
          const SizedBox(width: 16),
          Expanded(child: Text(config['labels']['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 20, color: onPrimary, fontWeight: FontWeight.w500))),
          TextButton(onPressed: () => _channel.invokeMethod('clear'),
            child: Text((config['labels']['clear'] as String).toUpperCase(), style: TextStyle(color: onPrimary))),
        ]))),
        Expanded(child: ListView.builder(
          padding: EdgeInsets.zero, itemExtent: extent, itemCount: _rows.length,
          itemBuilder: (_, i) => _record(i),
        )),
      ]),
    );
  }
}
