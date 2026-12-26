import 'dart:async';

import 'package:flutter/material.dart';

import 'service.dart';

Widget noticeBox(String value, {bool success = false, bool info = false, bool warning = false}) {
  final surface = Color(service.config['theme'] == 6 ? 0xff1a1f2b : 0xffffffff);
  final (tint, icon) = info ? (const Color(0xff909399), Icons.info)
    : success ? (const Color(0xff67c23a), Icons.check_circle)
    : warning ? (const Color(0xffe6a23c), Icons.warning)
    : (const Color(0xfff56c6c), Icons.cancel);
  return Padding(padding: const EdgeInsets.only(top: 16),
    child: Semantics(container: true, liveRegion: true, child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      decoration: BoxDecoration(color: Color.lerp(surface, tint, .1),
        border: Border.all(color: Color.lerp(surface, tint, .2)!), borderRadius: BorderRadius.circular(4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: tint, size: 16),
        const SizedBox(width: 8),
        Flexible(child: Text(value.replaceAll(RegExp(r'[ \t\r\n]+'), ' '),
          style: TextStyle(fontSize: 14, height: 1, color: tint, fontFamilyFallback: const ['Emoji']))),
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
