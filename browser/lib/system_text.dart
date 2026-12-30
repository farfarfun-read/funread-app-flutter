import 'package:flutter/widgets.dart';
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

// CSS vertical-align: middle uses the parent baseline and x-height. It
// depends on the actual system face available to this browser.
double inlineImageShift(int font, String custom, TextStyle style) {
  final size = style.fontSize!, height = style.height!;
  final family = switch (font) {
    1 => '"Songti SC","Noto Serif CJK SC","Source Han Serif SC",STSong,SimSun,Georgia,serif',
    2 => '"Kaiti SC",STKaiti,KaiTi,BiauKai,"Noto Serif CJK SC",serif',
    -1 => custom,
    _ => '"PingFang SC","Microsoft YaHei","Hiragino Sans GB",-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif',
  };
  final probe = web.HTMLDivElement()
    ..lang = 'zh-CN'
    ..style.cssText = 'position:fixed;visibility:hidden;white-space:nowrap;font-size:${size}px;line-height:$height'
    ..style.fontFamily = family
    ..textContent = '文';
  final image = web.HTMLSpanElement()
    ..style.cssText = 'display:inline-block;width:1px;height:1em;vertical-align:middle';
  probe.appendChild(image);
  web.document.body!.appendChild(probe);
  final top = image.getBoundingClientRect().top - probe.getBoundingClientRect().top;
  probe.remove();
  // CanvasKit centers the placeholder using its own font metrics. Measure
  // the same strut and inline box as the paragraph before shifting its paint.
  final painter = TextPainter(textDirection: TextDirection.ltr,
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true, leading: 0),
    text: TextSpan(style: style, children: const [
      TextSpan(text: '文'), WidgetSpan(alignment: PlaceholderAlignment.middle, child: SizedBox()),
    ]));
  painter.setPlaceholderDimensions([
    PlaceholderDimensions(size: Size(1, size), alignment: PlaceholderAlignment.middle)
  ]);
  painter.layout();
  final flutterTop = painter.inlinePlaceholderBoxes!.single.top;
  painter.dispose();
  return top - flutterTop;
}

// Match native title attributes without adding a Flutter overlay. Removing
// an overlay while editing can detach the active HTML input and lose focus.
class BrowserTitle extends StatefulWidget {
  const BrowserTitle(this.title, {super.key, required this.child, this.label = false});
  final String title;
  final Widget child;
  final bool label;

  @override
  State<BrowserTitle> createState() => _BrowserTitleState();
}

class _BrowserTitleState extends State<BrowserTitle> {
  web.Element? target;

  void clear() {
    target?.removeAttribute('title');
    target = null;
  }

  @override
  void didUpdateWidget(BrowserTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) target?.setAttribute('title', widget.title);
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (event) {
      clear();
      final element = web.document.elementFromPoint(event.position.dx, event.position.dy);
      if (element == null || element.hasAttribute('title')) return;
      target = element..setAttribute('title', widget.title);
    },
    onExit: (_) => clear(),
    child: widget.label ? Semantics(label: widget.title, child: widget.child) : widget.child,
  );
}
