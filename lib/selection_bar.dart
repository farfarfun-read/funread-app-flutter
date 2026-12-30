import 'package:flutter/material.dart';

import 'app_labels.dart';
import 'reader_theme.dart';

Future<bool> confirmSelectionDelete(BuildContext context, Map colors, {String? name}) async {
  final question = context.label('sure_del', '是否确认删除？');
  return await readerDialog<bool>(
    context: context,
    builder: (dialog) => readerAlert(colors, context.label('draw', '提醒'),
      Text(name == null ? question : '$question\n$name'), [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.label('no', '否'))),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('yes', '是'))),
      ]),
  ) == true;
}

String selectionCount(BuildContext context, int count, int total) {
  final format = count > 0 && count == total
      ? context.label('select_cancel_count', r'取消全选（%1$d/%2$d）')
      : context.label('select_all_count', r'全选（%1$d/%2$d）');
  return format.replaceAll(r'%1$d', '$count').replaceAll(r'%2$d', '$total');
}

// Match the management screens' Android PopupMenu, keeping extra Flutter actions discoverable.
Widget managementMenuButton<T extends Object>({
  required String tooltip, required Color text, required Map<T, String> menu,
  required ValueChanged<T> onSelected, int? moreFrom, bool enabled = true, Color? disabled,
}) => Builder(builder: (button) {
  Future<void> open({bool more = false}) async {
    final box = button.findRenderObject() as RenderBox;
    final end = moreFrom ?? menu.length;
    final entries = more ? menu.entries.skip(end) : menu.entries.take(end);
    var next = false;
    final item = await readerToolbarMenu<T>(
      context: button, rowHeight: box.size.height,
      anchor: box.localToGlobal(Offset(0, box.size.height)),
      items: [
        for (final entry in entries) readerMenuOption(text, entry.key, entry.value),
        if (!more && end < menu.length) PopupMenuItem<T>(
          onTap: () => next = true,
          child: Row(children: [
            Expanded(child: Text(button.label('more_menu', '更多'), style: TextStyle(color: text))),
            Icon(Icons.arrow_right, color: text),
          ]),
        ),
      ],
    );
    if (!button.mounted) return;
    if (next) return open(more: true);
    if (item != null) onSelected(item);
  }
  return IconButton(
    tooltip: tooltip, padding: const EdgeInsets.all(6),
    icon: Icon(Icons.more_vert, color: enabled ? text : disabled),
    onPressed: enabled ? open : null,
  );
});

class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.config, required this.selection,
    required this.mainLabel, required this.menu, required this.send, required this.onMenu, this.moreFrom});

  final Map config;
  final Map selection;
  final String mainLabel;
  final Map<int, String> menu;
  final int? moreFrom;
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
          final scale = MediaQuery.textScalerOf(context);
          final compact = available < 300 && RegExp(r'/[0-9]{3}').hasMatch(selection['count']);
          final stacked = available < 260 || compact && scale.scale(14) > 15;
          final width = available - (stacked ? 20 : 72);
          final minWidth = compact && !stacked ? 56.0 : 72.0;
          Widget action(String key, double fraction) {
            return Padding(padding: const EdgeInsets.all(5),
            child: InkWell(onTap: enabled ? () => send(key) : null, child: Container(
              constraints: BoxConstraints(minWidth: minWidth, maxWidth: width * fraction < minWidth ? minWidth : width * fraction),
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(3),
                border: Border.all(color: enabled ? accent : disabled)),
              child: Text(key == 'main' ? mainLabel : labels[key], textAlign: TextAlign.center, style: TextStyle(
                fontSize: 14, height: moreFrom == null ? 1.22 : 20 / 14,
                letterSpacing: moreFrom == null ? null : 0, color: enabled ? accent : disabled)),
            )));
          }
          final count = MergeSemantics(child: InkWell(onTap: () => send('all'),
              child: Row(children: [
                SizedBox(width: 32, child: Checkbox(value: all, activeColor: accent,
                  onChanged: (_) => send('all'))),
                Expanded(child: Padding(padding: const EdgeInsets.all(5),
                  child: Text(selection['count'], style: TextStyle(color: text, fontSize: 14, height: 20 / 14, letterSpacing: 0)))),
              ])));
          final buttons = [
            action('inverse', .38),
            action('main', .62),
            if (moreFrom != null) SizedBox.square(dimension: 36, child: managementMenuButton<int>(
              tooltip: labels['more'], text: text, menu: menu, moreFrom: moreFrom,
              enabled: enabled, disabled: disabled.withAlpha(0x24),
              onSelected: (item) => onMenu(item, selection['revision'] as int),
            )) else if (local) SizedBox.square(dimension: 36, child: PopupMenuButton<(int, int)>(
              enabled: enabled, tooltip: labels['more'], padding: EdgeInsets.zero,
              icon: Icon(Icons.more_vert, color: enabled ? text : disabled),
              itemBuilder: (_) => [for (final entry in menu.entries)
                PopupMenuItem(value: (entry.key, selection['revision'] as int), child: Text(entry.value))],
              onSelected: (choice) => onMenu(choice.$1, choice.$2),
            )),
          ];
          if (stacked) return Column(mainAxisSize: MainAxisSize.min, children: [count, Wrap(children: buttons)]);
          return Row(children: [Expanded(child: count), ...buttons]);
        }),
      )));
  }
}
