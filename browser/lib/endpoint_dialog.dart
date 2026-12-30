import 'package:flutter/material.dart';

import 'service.dart';
import 'system_text.dart';
import 'web_icon.dart';

class EndpointDialog extends StatefulWidget {
  const EndpointDialog({super.key, required this.night});
  final bool night;

  @override
  State<EndpointDialog> createState() => _EndpointDialogState();
}

class _EndpointDialogState extends State<EndpointDialog> {
  static const invalid = '输入的格式不对';
  // The current server is a hint. Only a URL entered here can change it.
  Uri? endpoint;
  String? problem;
  bool checking = false, focused = false;

  void change(String value) {
    endpoint = readEndpoint(value.trim());
    final error = endpoint == null ? invalid : null;
    if (error != problem) setState(() => problem = error);
  }

  Future<void> validate() async {
    if (checking) return;
    final uri = endpoint;
    if (uri == null) {
      setState(() => problem = invalid);
      return;
    }
    setState(() {
      checking = true;
      problem = null;
    });
    try {
      await Service(uri).request('getReadConfig');
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context, uri);
    } catch (_) {
      if (mounted) setState(() {
        problem = '后端连接失败，请检查趣读 Web 服务或者设置其它可用链接';
        checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final night = widget.night;
    final surface = Color(night ? 0xff141414 : 0xffffffff);
    final ink = Color(night ? 0xffe5eaf3 : 0xff303133);
    final text = Color(night ? 0xffcfd3dc : 0xff606266);
    final muted = Color(night ? 0xff8d9095 : 0xffa8abb2);
    final line = Color(night ? 0xff4c4d4f : 0xffdcdfe6);
    final blue = Color(night ? 0xff5e8bff : 0xff105ffa);
    const radius = BorderRadius.all(Radius.circular(4));

    void cancel() => Navigator.pop(context);
    Widget action(bool confirm) {
      final label = !confirm ? '取消' : checking ? '校验中……' : '确定';
      return TextButton(onPressed: !confirm ? cancel : checking ? null : validate,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.standard, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(60, 32), padding: const EdgeInsets.symmetric(horizontal: 16),
          backgroundColor: confirm ? blue : surface, disabledBackgroundColor: blue,
          side: BorderSide(color: confirm ? blue : line),
          shape: const RoundedRectangleBorder(borderRadius: radius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (confirm && checking) ...[
            const ExcludeSemantics(child: SizedBox.square(dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: Colors.white))),
            const SizedBox(width: 6),
          ],
          SystemLabel(label, 14, confirm ? Colors.white : text, Colors.transparent, weight: 500),
        ]));
    }

    return Dialog(insetPadding: const EdgeInsets.all(16), elevation: 0, backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(clipBehavior: Clip.none, child: Container(
        decoration: BoxDecoration(color: surface, borderRadius: radius, boxShadow: [
          BoxShadow(color: Color(night ? 0x5c000000 : 0x0a000000), offset: const Offset(0, 12), blurRadius: 32, spreadRadius: 4),
          BoxShadow(color: Color(night ? 0xb8000000 : 0x14000000), offset: const Offset(0, 8), blurRadius: 20),
        ]),
        child: Material(type: MaterialType.transparency, child: Stack(children: [
          Positioned(top: 0, right: 0, child: Semantics(label: 'Close this dialog',
            child: IconButton(onPressed: cancel, padding: EdgeInsets.zero, visualDensity: VisualDensity.standard,
              constraints: const BoxConstraints.tightFor(width: 40, height: 40),
              icon: const Icon(WebIcons.close, size: 16, color: Color(0xff909399))))),
          Padding(padding: const EdgeInsets.all(12), child: LayoutBuilder(builder: (_, size) =>
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              SystemLabel('提示', 18, ink, Colors.transparent, height: 24/18),
              const SizedBox(height: 12),
              SystemLabel('请输入 后端地址 ( 如：http://127.0.0.1:9527 或者通过内网穿透的地址)',
                14, text, Colors.transparent, maxWidth: size.maxWidth),
              const SizedBox(height: 12),
              Focus(canRequestFocus: false, includeSemantics: false, onFocusChange: (value) => setState(() => focused = value),
                child: Container(height: 32, padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(border: Border.all(color: focused ? blue : line), borderRadius: radius),
                  child: TextField(
                    enabled: !checking, autofocus: true, cursorColor: text, cursorWidth: 1, cursorHeight: 16,
                    style: TextStyle(color: text, fontSize: 14, height: 26/14),
                    decoration: InputDecoration.collapsed(hintText: service.base.toString(), hintStyle: TextStyle(color: muted)),
                    // Keep an invalid address editable. Submitting through onSubmitted
                    // restarts Flutter's browser input connection after this callback.
                    onEditingComplete: validate, onChanged: change))),
              if (problem != null) Semantics(liveRegion: true, child: SystemLabel(problem!, 12,
                const Color(0xfff56c6c), Colors.transparent, height: 2, maxWidth: size.maxWidth)),
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: Wrap(spacing: 12, alignment: WrapAlignment.end,
                children: [action(false), action(true)])),
            ]))),
        ])))));
  }
}
