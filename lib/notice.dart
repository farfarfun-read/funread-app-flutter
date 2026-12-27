import 'dart:async';

import 'package:flutter/material.dart';

class ReaderNotice extends StatefulWidget {
  const ReaderNotice({super.key, required this.message, this.label, this.accept,
    this.close, this.onTop});

  final String message;
  final String? label;
  final VoidCallback? accept, close;
  final ValueChanged<int>? onTop;

  @override
  State<ReaderNotice> createState() => _ReaderNoticeState();
}

class _ReaderNoticeState extends State<ReaderNotice> {
  Timer? _timeout;
  final _bar = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timeout?.cancel();
    final close = widget.close;
    if (close != null && (widget.label == null || !MediaQuery.accessibleNavigationOf(context))) {
      _timeout = Timer(Duration(milliseconds: widget.label == null ? 1500 : 2750), close);
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final report = widget.onTop;
    if (report != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = _bar.currentContext?.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) report((box.localToGlobal(Offset.zero).dy * ratio).floor());
      });
    }
    return Semantics(key: _bar, liveRegion: true, onDismiss: widget.close,
      child: Material(elevation: 6, color: const Color(0xff323232),
        child: SafeArea(top: false, child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(widget.message, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: Colors.white)))),
              if (widget.label != null) TextButton(
                onPressed: widget.accept, style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: Text(widget.label!),
              ),
            ]),
          ),
        )),
      ),
    );
  }
}
