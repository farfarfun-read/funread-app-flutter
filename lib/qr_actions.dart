import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class QrActions extends StatefulWidget {
  const QrActions({super.key});

  @override
  State<QrActions> createState() => _QrActionsState();
}

class _QrActionsState extends State<QrActions> {
  static const _channel = MethodChannel('funread/qrActions');
  final _config = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final primary = config['ink'] == true ? Colors.white : Color(config['primary']);
    final light = readerBrightness(primary) == Brightness.light;
    final color = light ? Colors.black87 : Colors.white;
    final labels = config['labels'];
    return Material(color: primary, child: Row(children: [
      SizedBox(width: 56, child: BackButton(color: light ? Colors.black54 : Colors.white70,
        onPressed: () => _channel.invokeMethod<void>('back'))),
      const SizedBox(width: 16),
      Expanded(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(labels['title'],
        maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0)))),
      TextButton(onPressed: () => _channel.invokeMethod<void>('gallery'),
        child: Text((labels['gallery'] as String).toUpperCase(), style: TextStyle(
          color: color, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: .4))),
    ]));
  });
}
