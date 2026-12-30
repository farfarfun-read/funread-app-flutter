import 'package:web/web.dart' as web;

// The system font stack gives Latin-only names shorter line boxes than mixed CJK names.
double systemLineHeight(String text, int size, int weight) {
  final probe = web.HTMLSpanElement()
    // The Flutter engine can change the document language to the app locale.
    ..lang = 'zh-CN'
    ..style.cssText = 'position:fixed;visibility:hidden;white-space:nowrap;'
        'font:$weight ${size}px "PingFang SC","Hiragino Sans GB","Microsoft YaHei",'
        '-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif'
    ..textContent = text;
  web.document.body!.appendChild(probe);
  final height = probe.offsetHeight;
  probe.remove();
  return height > 0 ? height / size : 1.4;
}

final smallLabelHeight = systemLineHeight('共 1 项', 12, 400);
