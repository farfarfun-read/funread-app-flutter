import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ReaderActions extends StatefulWidget {
  const ReaderActions({super.key, required this.data, required this.channel, required this.more});
  final Map data;
  final MethodChannel channel;
  final String more;

  @override
  State<ReaderActions> createState() => _ReaderActionsState();
}

class _ReaderActionsState extends State<ReaderActions> {
  final _card = GlobalKey();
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
    final anchor = Offset(data['x'] / scale, data['y'] / scale);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _card.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) return;
      final rect = box.localToGlobal(Offset.zero, ancestor: context.findRenderObject()) & box.size;
      _send('bounds', [(rect.left * scale).floor(), (rect.top * scale).floor(),
        (rect.right * scale).ceil(), (rect.bottom * scale).ceil()]);
    });

    Widget item(int i) => Semantics(button: true, child: InkWell(
      onTap: () => _send('choose', [i]),
      onLongPress: data['image'] == true ? null : () => _send('hold'),
      child: Padding(padding: const EdgeInsets.all(5), child: Text(items[i], textAlign: TextAlign.center,
        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 14))),
    ));
    final toggle = IconButton(
      constraints: const BoxConstraints.tightFor(width: 24, height: 24), padding: EdgeInsets.zero,
      tooltip: more ? MaterialLocalizations.of(context).backButtonTooltip : widget.more,
      icon: Icon(more ? Icons.arrow_back : Icons.more_vert, color: color),
      onPressed: () => setState(() => _more = !_more),
    );
    return CustomSingleChildLayout(
      delegate: _Placement(anchor, data['above'] == true),
      child: Material(key: _card, color: Color(data['card']), borderRadius: BorderRadius.circular(14),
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
  }
}

class _Placement extends SingleChildLayoutDelegate {
  const _Placement(this.anchor, this.above);
  final Offset anchor;
  final bool above;

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    anchor.dx.clamp(0.0, size.width - childSize.width).toDouble(),
    (anchor.dy - (above ? childSize.height : 0)).clamp(0.0, size.height - childSize.height).toDouble(),
  );

  @override
  bool shouldRelayout(_Placement oldDelegate) => anchor != oldDelegate.anchor || above != oldDelegate.above;
}
