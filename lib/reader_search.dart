import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class ReaderSearchPanel extends StatefulWidget {
  const ReaderSearchPanel({super.key});

  @override
  State<ReaderSearchPanel> createState() => _ReaderSearchState();
}

class _ReaderSearchState extends State<ReaderSearchPanel> {
  static const _channel = MethodChannel('funread/readerSearch');
  final _config = _channel.invokeMapMethod('config');
  final _content = GlobalKey();
  String? _info;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'info') setState(() => _info = call.arguments as String);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final color = Color(config['text']);
    final style = TextStyle(color: color, fontSize: 12, height: 1.5, letterSpacing: 0);
    Widget icon(String key, double size) => Image.memory(config[key], color: color, height: size, width: size);
    Widget link(String key, Widget child) => InkWell(onTap: () => _channel.invokeMethod<void>(key), child: child);
    Widget arrow(String key) => Tooltip(message: labels[key], child: link(key,
      SizedBox.square(dimension: 36, child: Center(child: icon(key, 36)))));
    Widget action(String key, String label) => link(key, SizedBox(width: 60, child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        icon(key, 20), const SizedBox(height: 3),
        Text(label, style: style, maxLines: 1, overflow: TextOverflow.clip),
        const SizedBox(height: 7),
      ])));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod<void>('height', height);
      }
    });
    return Material(color: Color(config['background']), child: SingleChildScrollView(child: Column(
      key: _content, mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
          arrow('previous'), arrow('next'),
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
            child: middleEllipsis(_info ?? config['info'], style))),
        ])),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          action('results', '结果'), action('main', labels['main']), action('exit', '退出'),
        ]),
      ],
    )));
  });
}
