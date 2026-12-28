import 'package:flutter/material.dart';

class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.config, required this.selection,
    required this.mainLabel, required this.menu, required this.send, required this.onMenu});

  final Map config;
  final Map selection;
  final String mainLabel;
  final Map<int, String> menu;
  final ValueChanged<String> send;
  final void Function(int item, int revision) onMenu;

  @override
  Widget build(BuildContext context) {
    final labels = config['labels'];
    final bool enabled = selection['enabled'];
    final bool all = selection['all'];
    final local = menu.isNotEmpty;
    final accent = Color(config['accent']);
    final text = Color(config['bottomText']);
    final disabled = Color(config['disabled']);
    return Material(color: Color(config['bottom']), elevation: (config['elevation'] as num).toDouble(),
      child: SafeArea(top: false, left: false, right: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: LayoutBuilder(builder: (context, constraints) {
          final available = constraints.maxWidth - (local ? 36 : 0);
          final stacked = available < 260;
          final width = available - (stacked ? 20 : 72);
          Widget action(String key, double fraction) {
            final active = enabled || (key == 'inverse' && selection['canInvert'] == true);
            return Padding(padding: const EdgeInsets.all(5),
            child: InkWell(onTap: active ? () => send(key) : null, child: Container(
              constraints: BoxConstraints(minWidth: 72, maxWidth: width * fraction < 72 ? 72 : width * fraction),
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(3),
                border: Border.all(color: active ? accent : disabled)),
              child: Text(key == 'main' ? mainLabel : labels[key], textAlign: TextAlign.center, style: TextStyle(
                fontSize: 14, height: 1.22, color: active ? accent : disabled)),
            )));
          }
          final count = MergeSemantics(child: InkWell(onTap: () => send('all'),
              child: Row(children: [
                SizedBox(width: 32, child: Checkbox(value: all, activeColor: accent,
                  onChanged: (_) => send('all'))),
                Expanded(child: Padding(padding: const EdgeInsets.all(5),
                  child: Text(selection['count'], style: TextStyle(color: text, fontSize: 14, height: 16 / 14)))),
              ])));
          final buttons = [
            action('inverse', .38),
            action('main', .62),
            if (local) SizedBox.square(dimension: 36, child: PopupMenuButton<(int, int)>(
              enabled: enabled, tooltip: labels['more'], padding: EdgeInsets.zero,
              icon: Icon(Icons.more_vert, color: enabled ? text : disabled),
              itemBuilder: (_) => [for (final entry in menu.entries)
                PopupMenuItem(value: (entry.key, selection['revision'] as int), child: Text(entry.value))],
              onSelected: (choice) => onMenu(choice.$1, choice.$2),
            )),
          ];
          if (stacked) return Column(children: [count, Wrap(children: buttons)]);
          return Row(children: [Expanded(child: count), ...buttons]);
        }),
      )));
  }
}
