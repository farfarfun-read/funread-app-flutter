import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import 'system_text.dart';

const projectUrl = 'https://github.com/farfarfun-read/funread-android';

// A real href enables the native context menu, middle click and modified
// clicks. Flutter owns ordinary activations, including Enter on a link.
bool get modifiedLink {
  final keys = HardwareKeyboard.instance;
  return keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed || keys.isAltPressed;
}

void bindBrowserLinks() {
  web.document.addEventListener('click', ((web.MouseEvent event) {
    final target = event.target;
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey ||
        target == null || !target.isA<web.Element>()) return;
    if ((target as web.Element).closest('flutter-view a[href]:not([download])') != null) event.preventDefault();
  }).toJS, true.toJS);
}

void openBrowserTab(String url) {
  if (!modifiedLink) web.window.open(url, '_blank', 'noopener,noreferrer');
}

// A material button normally publishes a separate semantics node. A link
// must own its child's focus and activation as well as its destination.
class BrowserLink extends StatelessWidget {
  const BrowserLink(this.url, {super.key, this.label, required this.child});
  final String url;
  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(link: true, linkUrl: Uri.parse(url), label: label, child: child));
}

class ServiceIcon extends CustomPainter {
  const ServiceIcon(this.route, this.color);
  final String route;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final path = switch (route) {
      '/' => (Path()
        ..moveTo(4, 19.5)..lineTo(4, 4.5)..arcToPoint(const Offset(6.5, 2), radius: const Radius.circular(2.5))
        ..lineTo(20, 2)..lineTo(20, 22)..lineTo(6.5, 22)
        ..arcToPoint(const Offset(6.5, 17), radius: const Radius.circular(2.5))..lineTo(20, 17)),
      '/bookSource' => (Path()
        ..moveTo(16, 18)..lineTo(22, 12)..lineTo(16, 6)
        ..moveTo(8, 6)..lineTo(2, 12)..lineTo(8, 18)),
      '/rssSource' => (Path()
        ..moveTo(4, 11)..arcToPoint(const Offset(13, 20), radius: const Radius.circular(9))
        ..moveTo(4, 4)..arcToPoint(const Offset(20, 20), radius: const Radius.circular(16))
        ..addOval(const Rect.fromLTWH(4, 18, 2, 2))),
      _ => (Path()
        ..moveTo(21, 15)..lineTo(21, 19)..arcToPoint(const Offset(19, 21), radius: const Radius.circular(2))
        ..lineTo(5, 21)..arcToPoint(const Offset(3, 19), radius: const Radius.circular(2))..lineTo(3, 15)
        ..moveTo(17, 8)..lineTo(12, 3)..lineTo(7, 8)..moveTo(12, 3)..lineTo(12, 15)),
    };
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke
      ..strokeWidth = 2..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(ServiceIcon oldDelegate) => route != oldDelegate.route || color != oldDelegate.color;
}

class ServiceNavigation extends StatefulWidget {
  const ServiceNavigation({super.key});
  @override
  State<ServiceNavigation> createState() => _ServiceNavigationState();
}

class _ServiceNavigationState extends State<ServiceNavigation> {
  String? hover, focus;
  static const entries = [
    ('/', '网页书架', '浏览同步书架、搜索在线书籍，在电脑或平板浏览器中沉浸阅读'),
    ('/bookSource', '书源管理', '可视化编辑、导入导出与实时调试书源规则，支持快捷键高效操作'),
    ('/rssSource', '订阅源管理', '管理与调试 RSS 订阅源规则，快速同步推送至手机端 FunRead'),
    ('/uploadBook', 'WiFi 传书', '拖拽或选择本地 TXT、EPUB、UMD、PDF 等电子书文件一键传至手机'),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    Color tone(int light, int night) => Color(dark ? night : light);
    final background = tone(0xfff6f7fb, 0xff12151d);
    final ink = tone(0xff1f2329, 0xffe5e7eb);
    final secondary = tone(0xff5a606c, 0xffa3aab8);
    final accent = tone(0xff105ffa, 0xff5e8bff);
    final card = tone(0xffffffff, 0xff1a1f2b);
    final badge = tone(0xffdfe7fa, 0xff1d263e);
    final soft = tone(0xffe7effe, 0xff242f4a);
    final width = MediaQuery.sizeOf(context).width;
    final pad = (width * .05).clamp(20.0, 48.0).toDouble();
    final font = (width * .05).clamp(28.0, 40.0).toDouble();
    final heroWidth = (width - 2 * pad).clamp(1.0, 820.0);
    Widget tile(String route, String title, String description, double itemWidth) {
      final active = hover == route;
      final focused = focus == route;
      return Semantics(link: true, linkUrl: Uri.parse('#$route'), child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), curve: Curves.ease, transform: Matrix4.translationValues(0, active ? -3 : 0, 0),
        decoration: BoxDecoration(color: card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: active ? accent : tone(0xffe5e7eb, 0xff2a3142)),
          boxShadow: [
            if (active) BoxShadow(color: tone(0x140f172a, 0x66000000), blurRadius: dark ? 23.4 : 19.9,
              offset: Offset(0, dark ? 10 : 8)),
            if (focused) ...[
              BoxShadow(color: accent, spreadRadius: 4),
              BoxShadow(color: background, spreadRadius: 2),
            ],
          ]),
        child: Material(type: MaterialType.transparency, child: InkWell(
          onHover: (value) => setState(() => hover = value ? route : null),
          onFocusChange: (value) => setState(() => focus = value ? route : null),
          onTap: () async {
            if (modifiedLink) return;
            await Navigator.pushNamed(context, route);
            if (mounted) web.document.title = '趣读 · FunRead Web 服务';
          },
          borderRadius: BorderRadius.circular(16), hoverColor: Colors.transparent, focusColor: Colors.transparent,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center, child: CustomPaint(size: const Size.square(22), painter: ServiceIcon(route, accent))),
              SystemLabel(title, 18, ink, card, weight: 700),
              SystemLabel(description, 13, secondary, card, height: 1.55, width: (itemWidth - 46).clamp(1.0, 820.0)),
            ])),
        )),
      ));
    }
    return Title(title: '趣读 · FunRead Web 服务', color: ink, child: Scaffold(
      backgroundColor: background,
      body: LayoutBuilder(builder: (_, viewport) => SingleChildScrollView(
        padding: EdgeInsets.all(pad), child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: (viewport.maxHeight - pad * 2).clamp(0.0, double.infinity).toDouble()),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
                decoration: BoxDecoration(color: badge, borderRadius: BorderRadius.circular(24)),
                child: SystemLabel('FunRead Web Service', 13, accent, badge, weight: 600)),
              const SizedBox(height: 14),
              SystemLabel('趣读 · 书香随行', font, ink, background, weight: 700, serif: true, letterSpacing: .04,
                headingLevel: 1, center: true, width: heroWidth),
              const SizedBox(height: 10),
              SystemLabel('局域网书架同步、在线阅读、书源与订阅源编辑及 WiFi 传书一站式入口',
                15, secondary, background, height: 1.6, center: true, width: heroWidth),
              const SizedBox(height: 36),
              LayoutBuilder(builder: (_, size) {
                final columns = ((size.maxWidth + 16) ~/ 236).clamp(1, 3);
                final itemWidth = (size.maxWidth - 16 * (columns - 1)) / columns;
                // Each row stretches to its longest description, like the service page's CSS grid.
                return Column(spacing: 16, children: [
                  for (var row = 0; row < entries.length; row += columns)
                    IntrinsicHeight(child: Row(spacing: 16, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final (route, title, description) in entries.skip(row).take(columns))
                        SizedBox(width: itemWidth, child: tile(route, title, description, itemWidth)),
                    ])),
                ]);
              }),
              const SizedBox(height: 32),
              Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 18, children: [
                for (final (label, url) in [
                  ('帮助文档', 'help/index.html'),
                  ('FunRead GitHub', projectUrl),
                  ('farfarfun', 'https://github.com/farfarfun'),
                ]) Semantics(link: true, linkUrl: Uri.parse(url), child: InkWell(hoverColor: Colors.transparent,
                  onHover: (value) => setState(() => hover = value ? url : null), onTap: () {
                  if (url.startsWith('https:')) {
                    openBrowserTab(url);
                  } else if (!modifiedLink) {
                    web.window.location.assign(url);
                  }
                }, child: SystemLabel(label, 13, hover == url ? accent : secondary, background, transition: 'color .15s ease'))),
              ]),
            ]),
          )),
        ),
      )),
    ));
  }
}
