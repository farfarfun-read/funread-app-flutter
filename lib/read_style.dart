import 'dart:typed_data';

import 'package:flutter/material.dart';

class ReadStyleControls extends StatefulWidget {
  const ReadStyleControls({super.key, required this.config, required this.sliders,
    required this.preview, required this.onAction});

  final Map config;
  final List<Widget> sliders;
  final Future<Uint8List?> Function(int) preview;
  final Future<void> Function(String, Object?) onAction;

  @override
  State<ReadStyleControls> createState() => _ReadStyleControlsState();
}

class _ReadStyleControlsState extends State<ReadStyleControls> {
  final _images = <int, Future<Uint8List?>>{};
  Map get config => widget.config;
  Map get labels => config['labels'];
  Color get text => Color(config['text']);
  Color get accent => Color(config['accent']);

  Future<void> _open(String key) async {
    final List? options = config['options'][key];
    if (options == null) return widget.onAction(key, null);
    final selected = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
      title: Text(labels[key]),
      children: [
        for (var i = 0; i < options.length; i++)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, i), child: Text(options[i])),
      ],
    ));
    if (mounted && selected != null) await widget.onAction(key, selected);
  }

  Widget _button(String key) {
    final String title = switch (key) {
      'weight' => labels['weightText'],
      'converter' => '简/繁',
      _ => labels[key],
    };
    final active = switch (key) {
      'weight' => (config['weight'] as int) * 2,
      'converter' => ((config['converter'] as int) - 1) * 2,
      _ => -1,
    };
    return Semantics(button: true, label: labels[key], excludeSemantics: true, onTap: () => _open(key),
      child: InkWell(onTap: () => _open(key), child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(border: Border.all(color: text.withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(8)),
        child: Text.rich(TextSpan(children: [
          for (var i = 0; i < title.length; i++)
            TextSpan(text: title[i], style: i == active ? TextStyle(color: accent) : null),
        ]), style: const TextStyle(fontSize: 13)),
      )));
  }

  Widget _animation(int index, String label) {
    final active = config['animation'] == index;
    return Expanded(child: Semantics(selected: active, inMutuallyExclusiveGroup: true,
      child: InkWell(onTap: () { if (!active) widget.onAction('animation', index); },
        child: Container(alignment: Alignment.center, margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? accent : text.withValues(alpha: .5))),
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(color: active ? accent : text)),
        ))));
  }

  Widget _preview(BuildContext context, int i) {
    final List styles = config['styles'];
    final add = i == styles.length;
    final active = !add && config['selected'] == i;
    final color = add ? text : Color(styles[i]['color']);
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(button: true, selected: active, child: ClipOval(child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => widget.onAction(add ? 'add' : 'select', add ? null : i),
        onLongPress: add ? null : () => widget.onAction('edit', i),
        child: Container(width: 48, clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: active ? accent : color)),
          child: add ? Icon(Icons.add, semanticLabel: labels['add'], color: color, size: 32)
              : Stack(fit: StackFit.expand, children: [
                  FutureBuilder<Uint8List?>(future: _images.putIfAbsent(i, () => widget.preview(i)),
                    builder: (_, image) => image.hasData
                        ? Image.memory(image.data!, fit: BoxFit.cover) : const SizedBox.shrink()),
                  Center(child: Text(styles[i]['name'], maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontWeight: active ? FontWeight.bold : FontWeight.normal))),
                ]),
        ),
      ))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rule = Divider(height: 17, indent: 16, endIndent: 16, color: Color(config['divider']));
    final List animations = config['animations'];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Wrap(
        alignment: WrapAlignment.spaceBetween, runSpacing: 4,
        children: [for (final key in ['weight', 'font', 'indent', 'converter', 'padding', 'tips']) _button(key)],
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: widget.sliders)),
      rule,
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Text(labels['animation'], style: const TextStyle(fontSize: 12))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(children: [for (var i = 0; i < animations.length; i++) _animation(i, animations[i])])),
      rule,
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
        Expanded(child: Text(labels['styles'], style: const TextStyle(fontSize: 12))),
        const SizedBox(width: 8),
        Flexible(child: Text(labels['share'])),
        Checkbox(value: config['share'], shape: const CircleBorder(), activeColor: accent,
          semanticLabel: labels['share'], onChanged: (value) => widget.onAction('share', value)),
      ])),
      SizedBox(height: 48, child: ListView.builder(scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12), itemExtent: 60,
        itemCount: (config['styles'] as List).length + 1, itemBuilder: _preview)),
      const SizedBox(height: 16),
    ]);
  }
}
