import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_pages.dart';

class ReaderActions extends StatefulWidget {
  const ReaderActions({super.key, required this.data, required this.channel, required this.more,
    this.handles = const []});
  final List<ReaderHandle> handles;
  final Map data;
  final MethodChannel channel;
  final String more;

  @override
  State<ReaderActions> createState() => _ReaderActionsState();
}

class _ReaderActionsState extends State<ReaderActions> {
  bool _more = false;

  void _send(String action, [List<int> args = const []]) {
    widget.channel.invokeMethod<void>('popup', [widget.data['revision'], action, ...args]);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final items = (data['items'] as List).cast<String>();
    final expanded = data['expanded'] == true || items.length <= 5;
    final more = !expanded && _more;
    final color = Color(data['color']);
    final scale = MediaQuery.devicePixelRatioOf(context);
    final image = data['image'] as List;
    final Offset anchor;
    final bool above;
    if (image.isNotEmpty) {
      anchor = Offset(image[0] / scale, image[1] / scale);
      above = true;
    } else {
      final handles = widget.handles;
      if (handles.length != 2) return const SizedBox.shrink();
      final first = handles.first.edge == 0 ? handles.first : handles.last;
      final last = handles.last.edge == 1 ? handles.last : handles.first;
      final top = first.lineTop.toInt();
      final bottom = first.bounds.bottom.toInt();
      final end = last.bounds.bottom.toInt();
      final position = selectionAnchor(data['expanded'], top, bottom, end);
      above = position == 0;
      anchor = Offset(
        (position == 2 ? last.bounds.left : first.bounds.right).toInt() / scale,
        (above ? top : position == 1 ? bottom : end) / scale,
      );
    }
    Widget item(int i) => Semantics(button: true, child: InkWell(
      onTap: () => _send('choose', [i]),
      onLongPress: image.isNotEmpty ? null : () => _send('hold'),
      child: Padding(padding: const EdgeInsets.all(5), child: Text(items[i], textAlign: TextAlign.center,
        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 14))),
    ));
    final toggle = IconButton(
      constraints: const BoxConstraints.tightFor(width: 24, height: 24), padding: EdgeInsets.zero,
      tooltip: more ? MaterialLocalizations.of(context).backButtonTooltip : widget.more,
      icon: Icon(more ? Icons.arrow_back : Icons.more_vert, color: color),
      onPressed: () => setState(() => _more = !_more),
    );
    final card = CustomSingleChildLayout(
      delegate: _Placement(anchor, above),
      child: Material(color: Color(data['card']), borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias, child: SingleChildScrollView(
          padding: const EdgeInsets.all(5),
          child: more ? Column(mainAxisSize: MainAxisSize.min, children: [
            toggle, for (var i = 5; i < items.length; i++) item(i),
          ]) : Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Wrap(children: [
              for (var i = 0; i < (expanded ? items.length : 5); i++) item(i),
            ])),
            if (!expanded) toggle,
          ]),
        )),
    );
    if (image.isEmpty) return card;
    return Stack(fit: StackFit.expand, children: [
      Listener(behavior: HitTestBehavior.opaque, onPointerDown: (_) => _send('dismiss')),
      card,
    ]);
  }
}

class _Placement extends SingleChildLayoutDelegate {
  const _Placement(this.anchor, this.above);
  final Offset anchor;
  final bool above;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    anchor.dx.clamp(0.0, size.width - childSize.width).toDouble(),
    (anchor.dy - (above ? childSize.height : 0)).clamp(0.0, size.height - childSize.height).toDouble(),
  );

  @override
  bool shouldRelayout(_Placement oldDelegate) => anchor != oldDelegate.anchor || above != oldDelegate.above;
}
