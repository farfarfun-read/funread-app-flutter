import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class DialogToolbar extends StatelessWidget {
  const DialogToolbar({super.key, required this.data, required this.channel, this.onAction});

  final Map data;
  final MethodChannel channel;
  final VoidCallback? onAction;

  Future<void> _menu(BuildContext anchor) async {
    final items = (data['items'] as List).cast<Map>();
    await channel.invokeMethod<void>('menu', true);
    int? selected;
    try {
      if (!anchor.mounted) return;
      selected = await readerActionMenu(anchor, items);
    } finally {
      await channel.invokeMethod<void>('menu', false);
    }
    if (anchor.mounted && selected != null) await channel.invokeMethod<void>('item', selected);
  }

  @override
  Widget build(BuildContext context) {
    final action = data['action'];
    return SizedBox(height: kToolbarHeight, child: AppBar(
      primary: false, automaticallyImplyLeading: false, elevation: 0,
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(data['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
        if ((data['subtitle'] as String?)?.isNotEmpty == true)
          Text(data['subtitle'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
      ]),
      actions: [
        if (action != null) IconButton(tooltip: action['title'], icon: ImageIcon(MemoryImage(data['icon'])),
          onPressed: onAction ?? () => channel.invokeMethod<void>('item', action['id'])),
        Builder(builder: (anchor) => IconButton(tooltip: data['more'],
          icon: const Icon(Icons.more_vert), onPressed: () => _menu(anchor))),
      ],
    ));
  }
}
