import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_pages.dart';

// ic_cursor_left / ic_cursor_right have a 16dp visible grip inside a 24dp view.
class ReaderCursorPainter extends CustomPainter {
  const ReaderCursorPainter(this.left, this.color);
  final bool left;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final top = left ? 4.0 : 4.208;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    if (!left) {
      canvas.translate(24, 0);
      canvas.scale(-1, 1);
    }
    final path = Path()
      ..moveTo(12, top)
      ..lineTo(20, top)
      ..lineTo(20, top + 8)
      ..cubicTo(20, top + 12.418, 16.418, top + 16, 12, top + 16)
      ..cubicTo(7.582, top + 16, 4, top + 12.418, 4, top + 8)
      ..cubicTo(4, top + 3.582, 7.582, top, 12, top)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ReaderCursorPainter oldDelegate) => left != oldDelegate.left || color != oldDelegate.color;
}

class ReaderActions extends StatelessWidget {
  const ReaderActions({super.key, required this.data, required this.channel, required this.more,
    this.handles = const []});
  final List<ReaderHandle> handles;
  final Map data;
  final MethodChannel channel;
  final String more;

  void _send(String action, [List<int> args = const []]) {
    channel.invokeMethod<void>('popup', [data['revision'], action, ...args]);
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.devicePixelRatioOf(context);
    final image = data['image'] as List;
    final Offset anchor;
    final bool above;
    if (image.isNotEmpty) {
      anchor = Offset(image[0] / scale, image[1] / scale);
      above = true;
    } else {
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
    final card = ReaderActionCard(
      anchor: anchor, above: above, items: (data['items'] as List).cast<String>(),
      expanded: data['expanded'] == true, more: more,
      text: Color(data['color']), background: Color(data['card']),
      choose: (i) => _send('choose', [i]), hold: image.isEmpty ? () => _send('hold') : null,
    );
    if (image.isEmpty) return card;
    return Stack(fit: StackFit.expand, children: [
      Listener(behavior: HitTestBehavior.opaque, onPointerDown: (_) => _send('dismiss')),
      card,
    ]);
  }
}

class ReaderActionCard extends StatefulWidget {
  const ReaderActionCard({
    super.key, required this.anchor, required this.above, required this.items,
    required this.text, required this.background, required this.choose,
    this.hold, this.expanded = true, this.more = '更多',
  });
  final Offset anchor;
  final bool above, expanded;
  final List<String> items;
  final Color text, background;
  final ValueChanged<int> choose;
  final VoidCallback? hold;
  final String more;

  @override
  State<ReaderActionCard> createState() => _ReaderActionCardState();
}

class _ReaderActionCardState extends State<ReaderActionCard> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final expanded = widget.expanded || items.length <= 5;
    final more = !expanded && _more;
    final color = widget.text;
    Widget item(int i) => Semantics(button: true, child: InkWell(
      onTap: () => widget.choose(i),
      onLongPress: widget.hold,
      child: Padding(padding: const EdgeInsets.all(5), child: Text(items[i], textAlign: TextAlign.center,
        maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color, fontSize: 14, height: 22 / 14, letterSpacing: 0))),
    ));
    final toggle = IconButton(
      constraints: const BoxConstraints.tightFor(width: 24, height: 24), padding: EdgeInsets.zero,
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap, minimumSize: const Size.square(24)),
      tooltip: more ? MaterialLocalizations.of(context).backButtonTooltip : widget.more,
      icon: Icon(more ? Icons.arrow_back : Icons.more_vert, color: color),
      onPressed: () => setState(() => _more = !_more),
    );
    return CustomSingleChildLayout(
      delegate: _Placement(widget.anchor, widget.above),
      child: Material(color: widget.background, borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias, child: SingleChildScrollView(
          padding: const EdgeInsets.all(5),
          child: more ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    anchor.dx.clamp(0.0, size.width - childSize.width).toDouble(),
    (anchor.dy - (above ? childSize.height : 0)).clamp(0.0, size.height - childSize.height).toDouble(),
  );

  @override
  bool shouldRelayout(_Placement oldDelegate) => anchor != oldDelegate.anchor || above != oldDelegate.above;
}
