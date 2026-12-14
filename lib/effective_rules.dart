import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

const _channel = MethodChannel('funread/effectiveRules');

class EffectiveRulesPanel extends StatefulWidget {
  const EffectiveRulesPanel({super.key});

  @override
  State<EffectiveRulesPanel> createState() => _EffectiveRulesState();
}

class _EffectiveRulesState extends State<EffectiveRulesPanel> {
  late final _settings = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _settings,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Material(child: Center(child: Text(snapshot.error.toString())));
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final rows = List<String>.from(config['rules']);
      return ReaderTheme(config: config, child: Material(color: Color(config['background']),
        child: Column(children: [
          AppBar(automaticallyImplyLeading: false, elevation: 0, title: Text(config['labels']['title'])),
          Expanded(child: ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: rows.length,
            itemBuilder: (_, index) => InkWell(
              onTap: () => _channel.invokeMethod<void>('open', index),
              child: Padding(padding: const EdgeInsets.all(6), child: Text(rows[index],
                style: TextStyle(color: Color(config['text']), fontSize: 14, height: 20 / 14),
                maxLines: 1, overflow: TextOverflow.ellipsis,
              )),
            ),
          )),
        ]),
      ));
    },
  );
}
