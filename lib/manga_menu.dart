import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';

class MangaMenu extends StatelessWidget {
  const MangaMenu({super.key, required this.data, required this.controls, required this.channel});

  final Map data;
  final Widget controls;
  final MethodChannel channel;

  @override
  Widget build(BuildContext context) {
    final closing = data['closing'] as bool;
    final revision = data['revision'] as int;
    final duration = data['animate'] == true ? (closing ? 180 : 220) : 0;
    final icons = data['icons'] as Map;
    final actions = (data['actions'] as List).cast<Map>();
    final ink = data['ink'] == true;
    final primary = ink ? Colors.white : Color(data['primary']);
    final dark = !ink && readerBrightness(primary) == Brightness.dark;
    final text = dark ? Colors.white : Colors.black87;
    final divider = BorderSide(color: Color(data['divider']));
    final insets = MediaQuery.viewPaddingOf(context);

    void select(int id) => channel.invokeMethod<void>('action', id);

    final top = Material(
      color: primary,
      elevation: ink ? 0 : (data['elevation'] as num?)?.toDouble() ?? 0,
      shape: ink ? Border(bottom: divider) : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(insets.left, insets.top, insets.right, 0),
        child: SizedBox(height: 56, child: IconTheme(
          data: IconThemeData(color: text),
          child: Row(children: [
            BackButton(onPressed: () => channel.invokeMethod<void>('back')),
            Expanded(child: InkWell(
              onTap: () => channel.invokeMethod<void>('info'),
              child: Align(alignment: Alignment.centerLeft, child: Text(data['title'],
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: text))),
            )),
            for (final item in actions)
              if (icons.containsKey(item['id'].toString()))
                IconButton(
                  tooltip: item['title'],
                  onPressed: () => select(item['id']),
                  icon: ImageIcon(MemoryImage(icons[item['id'].toString()])),
                ),
            PopupMenuButton<int>(
              tooltip: data['more'],
              onOpened: () => channel.invokeMethod<void>('opened'),
              onCanceled: () => channel.invokeMethod<void>('closed'),
              onSelected: (id) {
                channel.invokeMethod<void>('closed');
                select(id);
              },
              itemBuilder: (_) => [
                for (final item in actions)
                  if (!icons.containsKey(item['id'].toString()))
                    PopupMenuItem<int>(value: item['id'], child: Row(children: [
                      Expanded(child: Text(item['title'])),
                      if (item.containsKey('checked'))
                        IgnorePointer(child: Checkbox(value: item['checked'], onChanged: (_) {})),
                    ])),
              ],
            ),
          ]),
        )),
      ),
    );
    final bottom = ColoredBox(color: Color(data['background']), child: Padding(
      padding: EdgeInsets.fromLTRB(insets.left, 0, insets.right, insets.bottom),
      child: controls,
    ));

    return ReaderTheme(config: data, child: TweenAnimationBuilder<double>(
      key: ValueKey(revision),
      duration: Duration(milliseconds: duration),
      curve: closing ? const Cubic(.4, 0, 1, 1) : Curves.fastOutSlowIn,
      tween: Tween(begin: closing ? 1.0 : 0.0, end: closing ? 0.0 : 1.0),
      onEnd: () {
        if (closing) channel.invokeMethod<void>('hidden', revision);
      },
      builder: (context, value, _) => Stack(fit: StackFit.expand, children: [
        Semantics(button: true, label: data['content'], child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: value == 1 ? () => channel.invokeMethod<void>('dismiss') : null,
        )),
        for (final upper in [true, false])
          Align(alignment: upper ? Alignment.topCenter : Alignment.bottomCenter,
            child: FractionalTranslation(
              translation: Offset(0, upper ? value - 1 : 1 - value),
              child: Opacity(opacity: value, child: upper ? top : bottom),
            )),
      ]),
    ));
  }
}
