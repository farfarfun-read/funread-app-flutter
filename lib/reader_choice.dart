import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ReaderChoicePanel extends StatefulWidget {
  const ReaderChoicePanel({super.key});

  @override
  State<ReaderChoicePanel> createState() => _ChoiceState();
}

class _ChoiceState extends State<ReaderChoicePanel> {
  static const _channel = MethodChannel('funread/readerChoice');
  final _config = _channel.invokeMapMethod('config');

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _config, builder: (context, snapshot) {
    final config = snapshot.data;
    if (config == null) return const SizedBox.shrink();
    final items = config['items'] as List;
    final selected = config['selected'] as int;
    final radio = selected != -2;
    final color = Color(config['text']);
    final accent = Color(config['accent']);
    return Material(color: Color(config['background']), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
          child: Text(config['title'], style: TextStyle(fontSize: 20, color: color,
            height: 1.2, fontWeight: FontWeight.w500))),
        Expanded(child: ListView.builder(padding: const EdgeInsets.only(bottom: 8),
          itemCount: items.length, itemBuilder: (context, index) => Semantics(
            checked: radio ? index == selected : null, inMutuallyExclusiveGroup: radio,
            child: InkWell(onTap: () => _channel.invokeMethod<void>('pick', index),
              child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48),
                child: Padding(padding: EdgeInsets.symmetric(horizontal: radio ? 16 : 24),
                  child: Row(children: [
                    if (radio) ...[
                      SizedBox(width: 40, child: Icon(index == selected
                          ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: index == selected ? accent : Color(config['secondary']))),
                      const SizedBox(width: 16),
                    ],
                    Expanded(child: Text(items[index], style: TextStyle(
                      fontSize: radio ? 18 : 16, color: color, letterSpacing: 0))),
                  ]))))))),
        if (radio) Align(alignment: AlignmentDirectional.centerEnd, child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 16),
          child: TextButton(onPressed: () => _channel.invokeMethod<void>('cancel'),
            child: Text((config['labels']['cancel'] as String).toUpperCase(), style: TextStyle(color: accent))),
        )),
      ],
    ));
  });
}
