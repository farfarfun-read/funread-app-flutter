import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'confirmation.dart';
import 'reader_theme.dart';

class ReaderMenuOverlay extends StatelessWidget {
  const ReaderMenuOverlay({super.key, required this.data, required this.controls, required this.channel});

  final Map data;
  final Widget controls;
  final MethodChannel channel;

  @override
  Widget build(BuildContext context) {
    final closing = data['closing'] as bool;
    final revision = data['revision'] as int;
    final icons = data['icons'] as Map;
    final actions = (data['actions'] as List).cast<String>();
    final labels = data['labels'] as Map;
    final checks = data['checks'] as Map;
    String title(String id) => data['titles']?[id] ?? labels[id];
    const nested = {
      'change_source': ['chapter_change_source', 'book_change_source'],
      'refresh': ['refresh_dur', 'refresh_after', 'refresh_all'],
    };
    const source = {'login', 'chapter_pay', 'edit_source', 'disable_source'};
    final sourceActions = actions.where(source.contains);
    final overflow = actions.where((id) => !icons.containsKey(id) && !source.contains(id)
        && !nested.values.any((children) => children.contains(id)));
    final ink = data['ink'] == true;
    final primary = ink ? Colors.white : Color(data['primary']);
    final dark = !ink && readerBrightness(primary) == Brightness.dark;
    final manga = data['manga'] == true;
    final text = !ink && data['titleText'] != null ? Color(data['titleText'])
        : dark ? Colors.white : Colors.black87;
    final divider = BorderSide(color: Color(data['divider']));
    final insets = MediaQuery.viewPaddingOf(context);

    void select(String id) => channel.invokeMethod<void>('action', id);

    void opened() => channel.invokeMethod<void>('opened');
    void closed() => channel.invokeMethod<void>('closed');

    List<PopupMenuEntry<String>> entries(Iterable<String> items) => [
      for (final id in items)
        PopupMenuItem<String>(value: id, child: Row(children: [
          Expanded(child: Text(title(id))),
          if (checks[id] case final bool checked)
            IgnorePointer(child: Checkbox(value: checked, onChanged: (_) {})),
        ])),
    ];

    Widget popup(Iterable<String> items, {Widget? child}) => PopupMenuButton<String>(
      tooltip: child == null ? data['more'] : data['source'],
      onOpened: opened, onCanceled: closed,
      onSelected: (id) {
        closed();
        select(id);
      },
      itemBuilder: (_) => entries(items),
      child: child,
    );

    Widget action(String id) {
      final children = nested[id]?.where(actions.contains);
      final icon = ImageIcon(MemoryImage(icons[id]), color: text);
      if (children == null || children.isEmpty) {
        return IconButton(tooltip: title(id), onPressed: () => select(id), icon: icon);
      }
      return Builder(builder: (anchor) => Semantics(button: true, label: title(id),
        child: InkWell(
          onTap: () => select(id),
          onLongPress: () async {
            final box = anchor.findRenderObject() as RenderBox;
            final overlay = Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
            final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
            opened();
            String? selected;
            try {
              selected = await showMenu<String>(context: anchor, items: entries(children),
                position: RelativeRect.fromRect(rect, Offset.zero & overlay.size));
            } finally {
              closed();
            }
            if (selected != null && anchor.mounted) select(selected);
          },
          child: SizedBox.square(dimension: 48, child: Center(child: icon)),
        )));
    }

    final top = Material(
      color: primary,
      elevation: ink ? 0 : (data['elevation'] as num?)?.toDouble() ?? 0,
      shape: ink ? Border(bottom: divider) : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(insets.left, insets.top, insets.right, 0),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: 56, child: IconTheme(
          data: IconThemeData(color: text),
          child: Row(children: [
            SizedBox(width: 56, child: Center(child:
              BackButton(onPressed: () => channel.invokeMethod<void>('back')))),
            const SizedBox(width: 16),
            Expanded(child: InkWell(
              onTap: () => channel.invokeMethod<void>('info'),
              child: Align(alignment: Alignment.centerLeft, child: Text(data['title'],
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: text))),
            )),
            for (final item in actions)
              if (icons.containsKey(item))
                action(item),
            if (overflow.isNotEmpty) popup(overflow),
          ]),
        )),
        if (data['addition'] == true) Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final key in ['chapter', 'url'])
              if ((data[key] as String).isNotEmpty)
                InkWell(
                  onTap: () => channel.invokeMethod<void>('chapter'),
                  onLongPress: manga || data['source'] == '' ? null : () async {
                    final useBrowser = await showReaderPrompt(context, channel, data, 'browserPrompt');
                    if (context.mounted && useBrowser != null) channel.invokeMethod<void>('browser', useBrowser);
                  },
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(data[key], maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: text, fontSize: 14, height: 19 / 14))),
                ),
          ])),
          if ((data['source'] as String).isNotEmpty && sourceActions.isNotEmpty)
            popup(sourceActions, child: Container(
              constraints: const BoxConstraints(maxWidth: 120),
              margin: const EdgeInsets.all(1), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
              decoration: BoxDecoration(color: Color(data['accent']), borderRadius: BorderRadius.circular(2)),
              child: Text(data['source'], maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14, height: 18 / 14)),
            )),
        ]),
      ])),
    );
    final bottom = ColoredBox(color: manga ? Color(data['background']) : Colors.transparent,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Padding(padding: EdgeInsets.only(left: insets.left, right: insets.right),
          child: controls)),
        ColoredBox(color: Color(data['background']),
          child: SizedBox(height: insets.bottom, width: double.infinity)),
      ]));

    return ReaderTheme(config: data, child: readerMenuTransition(
      key: ValueKey(revision),
      closing: closing, animate: data['animate'] == true,
      top: top, bottom: bottom,
      middle: data['brightnessVisible'] == true ? _Brightness(data: data, channel: channel) : null,
      content: data['content'], dismiss: () => channel.invokeMethod<void>('dismiss'),
      onEnd: () {
        if (closing || !manga) channel.invokeMethod<void>(closing ? 'hidden' : 'shown', revision);
      },
    ));
  }
}

Widget readerMenuTransition({
  Key? key, required bool closing, required bool animate,
  required Widget top, required Widget bottom, Widget? middle,
  required String content, required VoidCallback dismiss, VoidCallback? onEnd,
}) => TweenAnimationBuilder<double>(
  key: key,
  duration: Duration(milliseconds: animate ? (closing ? 180 : 220) : 0),
  curve: closing ? const Cubic(.4, 0, 1, 1) : Curves.fastOutSlowIn,
  tween: Tween(begin: closing ? 1.0 : 0.0, end: closing ? 0.0 : 1.0),
  onEnd: onEnd,
  builder: (context, value, _) => Stack(fit: StackFit.expand, children: [
    Semantics(button: true, label: content, child: GestureDetector(
      behavior: HitTestBehavior.opaque, onTap: value == 1 && !closing ? dismiss : null,
    )),
    LayoutBuilder(builder: (_, bounds) => IgnorePointer(ignoring: closing, child: Opacity(
      opacity: value, child: Column(children: [
        FractionalTranslation(translation: Offset(0, value - 1), child: top),
        Expanded(child: middle ?? const SizedBox.shrink()),
        FractionalTranslation(translation: Offset(0, 1 - value), child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: bounds.maxHeight * .65), child: bottom)),
      ]),
    ))),
  ]),
);

class _Brightness extends StatefulWidget {
  const _Brightness({required this.data, required this.channel});
  final Map data;
  final MethodChannel channel;

  @override
  State<_Brightness> createState() => _BrightnessState();
}

class _BrightnessState extends State<_Brightness> {
  int? drag;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final automatic = data['automatic'] == true;
    final accent = Color(data['accent']);
    Widget button(String key, Color color) => IconButton(
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      tooltip: data['labels'][key],
      onPressed: () => widget.channel.invokeMethod<void>(key),
      icon: ImageIcon(MemoryImage(data['icons'][key]), color: color),
    );
    return Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Align(alignment: data['right'] == true ? Alignment.centerRight : Alignment.centerLeft,
        child: LayoutBuilder(builder: (_, bounds) {
          final height = bounds.maxHeight < 144 ? 144.0 : bounds.maxHeight;
          return Material(color: Color(data['floating']).withValues(alpha: .85),
            borderRadius: BorderRadius.circular(16), clipBehavior: Clip.antiAlias,
            child: SizedBox(width: 44, child: SingleChildScrollView(child: SizedBox(height: height,
              child: Column(children: [
                button('automatic', automatic ? accent : Color(data['disabled'])),
                Expanded(child: RotatedBox(quarterTurns: 3, child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6,
                      disabledThumbRadius: 4, elevation: 0),
                    trackHeight: 2,
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                  ),
                  child: Slider(
                    activeColor: accent, max: 255, value: (drag ?? data['brightness'] as int).toDouble(),
                    onChanged: automatic ? null : (v) {
                      setState(() => drag = v.round());
                      widget.channel.invokeMethod<void>('brightness', drag);
                    },
                    onChangeEnd: (v) {
                      setState(() => drag = null);
                      widget.channel.invokeMethod<void>('saveBrightness', v.round());
                    },
                )))),
                button('side', Color(data['text'])),
              ])))));
        })));
  }
}
