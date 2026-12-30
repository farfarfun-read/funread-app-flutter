import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'system_text.dart';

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
  static final badgeHeight = systemLineHeight('FunRead Web Service', 13, 600);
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
    final soft = accent.withAlpha(dark ? 38 : 26);
    final width = MediaQuery.sizeOf(context).width;
    final pad = (width * .05).clamp(20.0, 48.0).toDouble();
    final font = (width * .05).clamp(28.0, 40.0).toDouble();
    Widget tile(String route, String title, String description) {
      final active = hover == route;
      final focused = focus == route;
      return Semantics(link: true, child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), curve: Curves.ease, transform: Matrix4.translationValues(0, active ? -3 : 0, 0),
        decoration: BoxDecoration(color: tone(0xffffffff, 0xff1a1f2b),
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
            await Navigator.pushNamed(context, route);
            if (mounted) web.document.title = '趣读 · FunRead Web 服务';
          },
          borderRadius: BorderRadius.circular(16), hoverColor: Colors.transparent, focusColor: Colors.transparent,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center, child: CustomPaint(size: const Size.square(22), painter: ServiceIcon(route, accent))),
              Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ink)),
              Text(description, style: TextStyle(fontSize: 13, height: 1.55, color: secondary)),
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
                decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(24)),
                child: Text('FunRead Web Service', style: TextStyle(color: accent, fontWeight: FontWeight.w600,
                  fontSize: 13, height: badgeHeight))),
              const SizedBox(height: 14),
              Text('趣读 · 书香随行', textAlign: TextAlign.center, style: TextStyle(fontSize: font, letterSpacing: font * .04,
                color: ink, fontFamily: 'Noto Serif CJK SC', fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text('局域网书架同步、在线阅读、书源与订阅源编辑及 WiFi 传书一站式入口', textAlign: TextAlign.center,
                style: TextStyle(color: secondary, fontSize: 15, height: 1.6)),
              const SizedBox(height: 36),
              LayoutBuilder(builder: (_, size) {
                final columns = ((size.maxWidth + 16) ~/ 236).clamp(1, 3);
                final itemWidth = (size.maxWidth - 16 * (columns - 1)) / columns;
                // Each row stretches to its longest description, like the service page's CSS grid.
                return Column(spacing: 16, children: [
                  for (var row = 0; row < entries.length; row += columns)
                    IntrinsicHeight(child: Row(spacing: 16, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final (route, title, description) in entries.skip(row).take(columns))
                        SizedBox(width: itemWidth, child: tile(route, title, description)),
                    ])),
                ]);
              }),
              const SizedBox(height: 32),
              Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 18, children: [
                for (final (label, url) in [
                  ('帮助文档', 'help/index.html'),
                  ('FunRead GitHub', 'https://github.com/farfarfun-read/funread-app'),
                  ('farfarfun', 'https://github.com/farfarfun'),
                ]) Semantics(link: true, child: InkWell(hoverColor: Colors.transparent,
                  onHover: (value) => setState(() => hover = value ? url : null), onTap: () {
                  if (url.startsWith('https:')) {
                    web.window.open(url, '_blank', 'noopener,noreferrer');
                  } else {
                    web.window.location.assign(url);
                  }
                }, child: AnimatedDefaultTextStyle(duration: const Duration(milliseconds: 150), curve: Curves.ease,
                  style: TextStyle(color: hover == url ? accent : secondary, fontSize: 13), child: Text(label)))),
              ]),
            ]),
          )),
        ),
      )),
    ));
  }
}
