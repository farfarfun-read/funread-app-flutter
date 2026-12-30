import 'dart:async';

import 'package:flutter/material.dart';

import 'service.dart';
import 'web_icon.dart';

Widget noticeBox(String value, {bool success = false, bool info = false, bool warning = false, VoidCallback? onClose}) {
  final surface = Color(service.config['theme'] == 6 ? 0xff141414 : 0xffffffff);
  final (tint, icon) = info ? (const Color(0xff909399), WebIcons.infoFilled)
    : success ? (const Color(0xff67c23a), WebIcons.successFilled)
    : warning ? (const Color(0xffe6a23c), WebIcons.warningFilled)
    : (const Color(0xfff56c6c), WebIcons.circleCloseFilled);
  return Padding(padding: const EdgeInsets.only(top: 16),
    child: Semantics(container: true, liveRegion: true, explicitChildNodes: onClose != null, child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      decoration: BoxDecoration(color: Color.lerp(surface, tint, .1),
        border: Border.all(color: Color.lerp(surface, tint, .2)!), borderRadius: BorderRadius.circular(4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: tint, size: 16),
        const SizedBox(width: 8),
        Flexible(child: Text(value.replaceAll(RegExp(r'[ \t\r\n]+'), ' '),
          style: TextStyle(fontSize: 14, height: 1, color: tint, fontFamilyFallback: const ['Emoji']))),
        if (onClose != null) ...[
          const SizedBox(width: 8),
          Semantics(container: true, button: true, label: '关闭提示', child: InkWell(onTap: onClose,
            child: Icon(WebIcons.close, size: 16, color: Color(service.config['theme'] == 6 ? 0xff8d9095 : 0xffa8abb2)))),
        ],
      ]))));
}

mixin NoticeOverlay<T extends StatefulWidget> on State<T> {
  OverlayEntry? _notice;
  Timer? _timeout;

  void notify(String message, {bool info = false, bool warning = false}) {
    dismissNotice();
    final entry = OverlayEntry(builder: (_) => IgnorePointer(child: Align(alignment: Alignment.topCenter,
      child: Material(type: MaterialType.transparency,
        child: noticeBox(message, info: info, warning: warning)))));
    Overlay.of(context).insert(entry);
    _notice = entry;
    _timeout = Timer(const Duration(seconds: 3), dismissNotice);
  }

  void dismissNotice() {
    _timeout?.cancel();
    _notice?.remove();
    _notice?.dispose();
    _notice = null;
  }

  @override
  void dispose() {
    dismissNotice();
    super.dispose();
  }
}

class LoadingIndicator extends StatefulWidget {
  const LoadingIndicator(this.label, {super.key});
  final String label;

  @override
  State<LoadingIndicator> createState() => _LoadingIndicatorState();
}

class _LoadingIndicatorState extends State<LoadingIndicator> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(service.config['theme'] == 6 ? 0xffa3aab8 : 0xff5a606c);
    // Element Plus centers the spinner itself and places the caption below it.
    return Stack(fit: StackFit.expand, children: [
      Center(child: RotationTransition(turns: controller, child: Icon(WebIcons.loading, size: 42, color: color))),
      Center(child: Transform.translate(offset: const Offset(0, 44),
        child: Semantics(container: true, liveRegion: true,
          child: Text(widget.label, style: TextStyle(color: color, fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w500))))),
    ]);
  }
}
