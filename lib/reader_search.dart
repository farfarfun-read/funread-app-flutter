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
  final _state = <Object?, Object?>{};

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state') setState(() => _state.addAll(call.arguments as Map));
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    if (!snapshot.hasData) return const SizedBox.shrink();
    final config = {...snapshot.data!, ..._state};
    final closing = config['closing'] == true;
    final revision = config['revision'] as int;
    final background = Color(config['background']);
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
    Widget side(bool previous) => Positioned(
      left: previous ? 16 : null, right: previous ? null : 16,
      child: Semantics(button: true, label: previous ? '上个结果' : '下个结果', child: Material(
        color: background, shape: const CircleBorder(), elevation: 2,
        child: link(previous ? 'previous' : 'next', SizedBox.square(dimension: 40,
          child: Center(child: RotatedBox(quarterTurns: previous ? 2 : 0, child: icon('arrow', 24))))),
      )),
    );
    final info = "${labels['size']}: ${config['count']} / 当前章节: ${config['chapter']}";
    final bottom = Material(color: background, child: SafeArea(top: false,
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
          arrow('previous'), arrow('next'),
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
            child: middleEllipsis(info, style))),
        ])),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          action('results', '结果'), action('main', labels['main']), action('exit', '退出'),
        ]),
      ]))));
    return Stack(alignment: Alignment.center, fit: StackFit.expand, children: [
      if (config['open'] == true)
        Semantics(button: true, label: labels['content'], child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: closing ? null : () => _channel.invokeMethod<void>('dismiss'),
        )),
      if (config['count'] > 0) ...[side(true), side(false)],
      if (config['open'] == true) Align(alignment: Alignment.bottomCenter,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(revision),
          duration: Duration(milliseconds: closing ? 180 : 220),
          curve: closing ? const Cubic(.4, 0, 1, 1) : Curves.fastOutSlowIn,
          tween: Tween(begin: closing ? 1.0 : 0.0, end: closing ? 0.0 : 1.0),
          onEnd: () => _channel.invokeMethod<void>(closing ? 'hidden' : 'shown', revision),
          builder: (_, value, child) => FractionalTranslation(translation: Offset(0, 1 - value),
            child: Opacity(opacity: value, child: child)),
          child: bottom,
        )),
    ]);
  });
}
