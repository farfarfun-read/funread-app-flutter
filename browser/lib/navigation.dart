import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class ServiceNavigation extends StatefulWidget {
  const ServiceNavigation({super.key});
  @override
  State<ServiceNavigation> createState() => _ServiceNavigationState();
}

class _ServiceNavigationState extends State<ServiceNavigation> {
  String? hover, focus;
  static const entries = [
    ('/', Icons.menu_book_outlined, '网页书架', '浏览同步书架、搜索在线书籍，在电脑或平板浏览器中沉浸阅读'),
    ('/bookSource', Icons.edit_outlined, '书源管理', '可视化编辑、导入导出与实时调试书源规则，支持快捷键高效操作'),
    ('/rssSource', Icons.rss_feed, '订阅源管理', '管理与调试 RSS 订阅源规则，快速同步推送至手机端 FunRead'),
    ('/uploadBook', Icons.upload_outlined, 'WiFi 传书', '拖拽或选择本地 TXT、EPUB、UMD、PDF 等电子书文件一键传至手机'),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    Color tone(int light, int night) => Color(dark ? night : light);
    final ink = tone(0xff1f2329, 0xffe5e7eb);
    final secondary = tone(0xff5a606c, 0xffa3aab8);
    final accent = tone(0xff105ffa, 0xff5e8bff);
    final soft = accent.withAlpha(dark ? 38 : 26);
    final width = MediaQuery.sizeOf(context).width;
    final pad = (width * .05).clamp(20.0, 48.0).toDouble();
    final font = (width * .05).clamp(28.0, 40.0).toDouble();
    Widget tile(String route, IconData icon, String title, String description) {
      final active = hover == route;
      final focused = focus == route;
      return Semantics(link: true, child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), transform: Matrix4.translationValues(0, active ? -3 : 0, 0),
        decoration: BoxDecoration(color: tone(0xffffffff, 0xff1a1f2b),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: active || focused ? accent : tone(0xffe5e7eb, 0xff2a3142)),
          boxShadow: [if (active) BoxShadow(color: tone(0x140f172a, 0x66000000), blurRadius: 24, offset: const Offset(0, 8))]),
        child: Material(type: MaterialType.transparency, child: InkWell(
          onHover: (value) => setState(() => hover = value ? route : null),
          onFocusChange: (value) => setState(() => focus = value ? route : null),
          onTap: () async {
            await Navigator.pushNamed(context, route);
            if (mounted) web.document.title = '趣读 · FunRead Web 服务';
          },
          borderRadius: BorderRadius.circular(16), hoverColor: Colors.transparent,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 22, color: accent)),
              Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ink)),
              Text(description, style: TextStyle(fontSize: 13, height: 1.55, color: secondary)),
            ])),
        )),
      ));
    }
    return Title(title: '趣读 · FunRead Web 服务', color: ink, child: Scaffold(
      backgroundColor: tone(0xfff6f7fb, 0xff12151d),
      body: LayoutBuilder(builder: (_, viewport) => SingleChildScrollView(
        padding: EdgeInsets.all(pad), child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: (viewport.maxHeight - pad * 2).clamp(0.0, double.infinity).toDouble()),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
                decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(24)),
                child: Text('FunRead Web Service', style: TextStyle(color: accent, fontWeight: FontWeight.w600, fontSize: 13))),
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
                return SizedBox(width: size.maxWidth, child: Wrap(spacing: 16, runSpacing: 16, children: [
                  for (final (route, icon, title, description) in entries)
                    SizedBox(width: itemWidth, child: tile(route, icon, title, description)),
                ]));
              }),
              const SizedBox(height: 32),
              Wrap(alignment: WrapAlignment.center, spacing: 18, children: [
                for (final (label, url) in [
                  ('帮助文档', '../help/index.html'),
                  ('FunRead GitHub', 'https://github.com/farfarfun-read/funread-app'),
                  ('farfarfun', 'https://github.com/farfarfun'),
                ]) Semantics(link: true, child: InkWell(onTap: () {
                  if (url.startsWith('https:')) {
                    web.window.open(url, '_blank', 'noopener,noreferrer');
                  } else {
                    web.window.location.assign(url);
                  }
                }, child: Text(label, style: TextStyle(color: secondary, fontSize: 13)))),
              ]),
            ]),
          )),
        ),
      )),
    ));
  }
}
