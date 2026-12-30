import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'navigation.dart';
import 'system_text.dart';

// Keep the browser's shadow blur and dashed outline in the same CSS coordinate space.
class _Panel extends StatefulWidget {
  const _Panel(this.style, this.child);
  final String style;
  final Widget child;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  web.HTMLDivElement? element;

  void applyStyle() {
    element?.style.cssText = 'pointer-events:none;box-sizing:border-box;width:100%;height:100%;${widget.style}';
  }

  @override
  void didUpdateWidget(_Panel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style) applyStyle();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
    Positioned.fill(child: IgnorePointer(child: HtmlElementView.fromTagName(
      tagName: 'div', onElementCreated: (view) {
        element = view as web.HTMLDivElement;
        element!.setAttribute('aria-hidden', 'true');
        applyStyle();
      },
    ))),
    widget.child,
  ]);
}

class _Transfer {
  _Transfer(web.File source) : file = source, name = source.name, bytes = source.size;

  web.File? file;
  final String name;
  // A compact Latin fallback must still leave room for the bundled CJK glyphs.
  late final nameHeight = math.max(1.35, systemLineHeight(name, 14, 500));
  static final sizeHeight = systemLineHeight('1.00 MB', 12, 400);
  final int bytes;
  String message = '等待上传…';
  int progress = 0;
  bool? success;

  String get size => bytes < 1024 ? '$bytes B' : bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '${(bytes / 1048576).toStringAsFixed(2)} MB';
}

class UploadBooks extends StatefulWidget {
  const UploadBooks({super.key});

  @override
  State<UploadBooks> createState() => _UploadBooksState();
}

class _UploadBooksState extends State<UploadBooks> {
  final tasks = <_Transfer>[];
  final zone = GlobalKey();
  final input = web.HTMLInputElement()
    ..type = 'file'..multiple = true..accept = '.txt,.epub,.umd,.pdf,.mobi,.azw,.azw3,.cbz,.cbr,.zip,.rar,.7z';
  web.XMLHttpRequest? active;
  bool hovering = false;
  late final JSFunction drag;
  static const events = ['dragenter', 'dragover', 'dragleave', 'drop'];

  @override
  void initState() {
    super.initState();
    input.setAttribute('hidden', '');
    web.document.body!.appendChild(input);
    input.onchange = ((web.Event _) {
      enqueue(input.files);
      input.value = '';
    }).toJS;
    drag = ((web.DragEvent event) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      event.preventDefault();
      final box = zone.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final point = box.globalToLocal(Offset(event.clientX.toDouble(), event.clientY.toDouble()));
      final inside = box.size.contains(point);
      final highlight = inside && (event.type == 'dragenter' || event.type == 'dragover');
      if (highlight != hovering) setState(() => hovering = highlight);
      if (inside && event.type == 'drop') enqueue(event.dataTransfer?.files);
    }).toJS;
    for (final event in events) {
      web.document.addEventListener(event, drag);
    }
  }

  @override
  void dispose() {
    for (final event in events) {
      web.document.removeEventListener(event, drag);
    }
    input.remove();
    active?.abort();
    super.dispose();
  }

  void enqueue(web.FileList? files) {
    if (!mounted || files == null || files.length == 0) return;
    setState(() {
      for (var i = 0; i < files.length; i++) {
        tasks.add(_Transfer(files.item(i)!));
      }
    });
    next();
  }

  void next() {
    if (!mounted || active != null) return;
    final task = tasks.where((t) => t.file != null).firstOrNull;
    if (task == null) return;
    final xhr = active = web.XMLHttpRequest();
    void finish(String? error) {
      if (!mounted || active != xhr) return;
      setState(() {
        task.file = null;
        task.success = error == null;
        task.message = error ?? '上传成功，已导入书架';
        if (error == null) task.progress = 100;
        active = null;
      });
      next();
    }

    try {
      final form = web.FormData()
        ..append('fileName', task.name.toJS)
        ..append('fileData', task.file!);
      // The standalone v1.3.1 uploader always targets the server hosting this page.
      xhr.open('POST', Uri.base.resolve('../addLocalBook').toString());
      xhr.upload.onprogress = ((web.ProgressEvent event) {
        if (!mounted || active != xhr || !event.lengthComputable || event.total <= 0) return;
        setState(() {
          task.progress = math.min(99, (event.loaded * 100 / event.total).round());
          task.message = '正在上传 ${task.progress}%';
        });
      }).toJS;
      xhr.onload = ((web.Event _) {
        try {
          final data = jsonDecode(xhr.responseText.isEmpty ? '{}' : xhr.responseText);
          if (xhr.status >= 200 && xhr.status < 300 && data is Map && data['isSuccess'] == true) {
            finish(null);
          } else {
            final message = data is Map ? data['errorMsg'] : null;
            finish('上传失败：${message is String && message.isNotEmpty ? message : 'HTTP ${xhr.status}'}');
          }
        } on FormatException {
          finish('上传失败：响应解析错误 (HTTP ${xhr.status})');
        }
      }).toJS;
      xhr.onerror = ((web.Event _) => finish('网络错误，请检查手机端 Web 服务是否开启')).toJS;
      setState(() => task.message = '正在上传…');
      xhr.send(form);
    } catch (_) {
      finish('网络错误，请检查手机端 Web 服务是否开启');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    Color tone(int light, int night) => Color(dark ? night : light);
    final surface = dark ? '#1a1f2b' : '#ffffff';
    final subtle = tone(0xfff1f3f9, 0xff222838);
    final border = tone(0xffe5e7eb, 0xff2a3142);
    final ink = tone(0xff1f2329, 0xffe5e7eb);
    final secondary = tone(0xff5a606c, 0xffa3aab8);
    final accent = tone(0xff105ffa, 0xff5e8bff);
    final soft = accent.withAlpha(dark ? 36 : 26);
    final done = tasks.where((t) => t.success == true).length;
    final failed = tasks.where((t) => t.success == false).length;
    final pending = tasks.length - done - failed;
    final canClear = done + failed > 0;
    final summary = tasks.isEmpty ? '等待选择文件' : [
      '共 ${tasks.length} 项', '成功 $done', if (failed > 0) '失败 $failed', if (pending > 0) '进行中/等待 $pending',
    ].join(' · ');
    String css(Color color) => '#${color.toARGB32().toRadixString(16).substring(2)}';
    final shadow = dark ? '0 10px 28px rgba(0,0,0,.45)' : '0 8px 24px rgba(15,23,42,.08)';
    final highlight = dark ? 'rgba(94,139,255,.14)' : 'rgba(16,95,250,.1)';
    Widget card(Widget child) => _Panel(
      'border:1px solid ${css(border)};border-radius:16px;background:$surface;box-shadow:$shadow',
      Padding(padding: const EdgeInsets.all(25), child: child));
    Widget label(String text, double size, {Color? color, bool bold = false, double? height}) =>
      Text(text, style: TextStyle(fontSize: size, color: color ?? secondary,
        height: height ?? (size == 12 ? smallLabelHeight : null), fontWeight: bold ? FontWeight.w600 : FontWeight.normal));
    Widget row(_Transfer task) {
      final color = switch (task.success) {
        true => tone(0xff16a34a, 0xff4ade80), false => tone(0xffdc2626, 0xfff87171), null => accent,
      };
      return Container(key: ObjectKey(task), margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: subtle, border: Border.all(color: border), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          Row(spacing: 12, children: [
            Expanded(child: Tooltip(message: task.name, child: Text(task.name, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ink, fontSize: 14, height: task.nameHeight, fontWeight: FontWeight.w500)))),
            label(task.size, 12, height: _Transfer.sizeHeight),
          ]),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: task.progress / 100), duration: const Duration(milliseconds: 150),
            curve: Curves.ease, builder: (_, value, _) => LinearProgressIndicator(
              value: value, color: color, backgroundColor: border,
              borderRadius: BorderRadius.circular(4), minHeight: 6)),
          label(task.message, 12, color: task.success == null ? secondary : color),
        ]));
    }
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final pad = (MediaQuery.sizeOf(context).width * .04).clamp(16.0, 40.0).toDouble();
    return Title(title: 'WiFi 传书 · FunRead', color: ink, child: Scaffold(
      backgroundColor: tone(0xfff6f7fb, 0xff12151d),
      body: SingleChildScrollView(padding: EdgeInsets.all(pad), child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720), child: Column(
          spacing: 20, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(spacing: 12, children: [
              Expanded(child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('WiFi 传书', style: TextStyle(fontSize: 24, height: 35/24, fontFamily: 'Noto Serif CJK SC',
                  fontWeight: FontWeight.bold, color: ink)), Padding(padding: const EdgeInsets.only(top: 8), child: label('FunRead 局域网传输', 13)),
              ])),
              TextButton(onPressed: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                } else {
                  Navigator.pushReplacementNamed(context, '/navigation');
                }
              },
                style: TextButton.styleFrom(backgroundColor: soft, foregroundColor: accent,
                  visualDensity: VisualDensity.standard, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: const Size(76, 31), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  textStyle: const TextStyle(fontSize: 13, letterSpacing: 0)),
                child: const Text('返回导航')),
            ]),
            card(Semantics(label: '选择或拖拽电子书文件上传', button: true, child: InkWell(
              key: zone, onTap: () => input.click(), onHover: (value) => setState(() => hovering = value),
              child: _Panel(
                'border:2px dashed ${css(hovering ? accent : border)};border-radius:14px;'
                'transition:border-color .2s ease,background-color .2s ease;'
                'background:${hovering ? highlight : "transparent"}',
                Padding(padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 22),
                child: DefaultTextStyle.merge(textAlign: TextAlign.center, child: Column(children: [
                  Container(width: 52, height: 52, decoration: BoxDecoration(
                    color: soft, borderRadius: BorderRadius.circular(14)), alignment: Alignment.center,
                    child: CustomPaint(size: const Size.square(26), painter: ServiceIcon('/uploadBook', accent))),
                  const SizedBox(height: 14),
                  label('拖拽电子书文件到此处，或点击选择文件', 17, color: ink, bold: true),
                  const SizedBox(height: 8),
                  label('支持 TXT、EPUB、UMD、PDF、MOBI、AZW3、CBZ、ZIP/RAR/7Z 等本地书籍格式', 13, height: 1.6),
                  const SizedBox(height: 18),
                  Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
                    TextButton(onPressed: () => input.click(), style: TextButton.styleFrom(
                      backgroundColor: accent, foregroundColor: Colors.white, shape: shape,
                      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      minimumSize: const Size(122, 40), visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap), child: const Text('选择书籍文件')),
                    // A disabled button must still consume taps inside the clickable drop zone.
                    GestureDetector(excludeFromSemantics: true, onTap: canClear ? null : () {},
                      child: Opacity(opacity: canClear ? 1 : .45, child: OutlinedButton(
                        onPressed: canClear ? () => setState(() => tasks.removeWhere((t) => t.success != null)) : null,
                        style: OutlinedButton.styleFrom(side: BorderSide(color: border), foregroundColor: ink,
                          disabledForegroundColor: ink, textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          backgroundColor: subtle, shape: shape, minimumSize: const Size(108, 40),
                          visualDensity: VisualDensity.standard, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        child: const Text('清空已完成')))),
                  ]),
                ])),
              ))))),
            card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                label('传输列表', 15, color: ink, bold: true, height: 21/15),
                Semantics(liveRegion: true, child: label(summary, 12)),
              ]),
              SizedBox(height: tasks.isEmpty ? 14 : 4),
              if (tasks.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                child: Center(child: label('暂无传输任务，上传后的书籍会自动导入手机书架', 13))),
              for (final task in tasks.reversed) row(task),
            ])),
            label('提示：请确保当前设备与手机连接在同一局域网，且 FunRead 的 Web 服务保持开启状态。', 12, height: 1.7),
          ]),
      )))));
  }
}
