import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

const _serif = '"Songti SC","Noto Serif CJK SC","Source Han Serif SC",STSong,SimSun,Georgia,serif';
const systemSans = '"PingFang SC","Hiragino Sans GB","Microsoft YaHei",'
  '-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';

String cssColor(Color color) => color.a == 0 ? 'transparent' : '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

// The system font stack gives Latin-only names shorter line boxes than mixed CJK names.
double systemLineHeight(String text, int size, int weight) =>
  systemTextMetrics(text, size, weight).height / size;

({double width, double height, double baseline}) systemTextMetrics(String text, int size, int weight,
    {bool serif = false}) {
  final probe = web.HTMLSpanElement()
    // The Flutter engine can change the document language to the app locale.
    ..lang = 'zh-CN'
    ..style.cssText = 'position:fixed;visibility:hidden;white-space:nowrap;'
        'font:$weight ${size}px ${serif ? _serif : systemSans}'
    ..textContent = text;
  final marker = web.HTMLSpanElement()..style.display = 'inline-block';
  probe.appendChild(marker);
  web.document.body!.appendChild(probe);
  final bounds = probe.getBoundingClientRect();
  final baseline = marker.getBoundingClientRect().top - bounds.top;
  probe.remove();
  return (width: bounds.width, height: bounds.height > 0 ? bounds.height : size * 1.4, baseline: baseline);
}

final smallLabelHeight = systemLineHeight('共 1 项', 12, 400);

// CSS vertical-align: middle uses the parent baseline and x-height. It
// depends on the actual system face available to this browser.
double inlineImageShift(int font, String custom, TextStyle style) {
  final size = style.fontSize!, height = style.height!;
  final family = switch (font) {
    1 => _serif,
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

// A small number of static labels use the host's actual CSS font stack.
// Measure their intrinsic dimensions once per change of text or available width.
// Flutter keeps layout, link semantics and hit testing.
class SystemLabel extends StatefulWidget {
  const SystemLabel(this.text, this.size, this.color, this.background, {super.key, this.weight = 400, this.height,
    this.width, this.maxWidth, this.center = false, this.serif = false, this.letterSpacing = 0,
    this.transition, this.headingLevel, this.snapHeight = false, this.ellipsis = false, this.preWrap = false, this.suffix, this.panel});

  final String text;
  final double size;
  final Color color, background;
  final int weight;
  final double? height, width, maxWidth;
  final bool center, serif, snapHeight, preWrap, ellipsis;
  final ({String text, double size, Color color})? suffix;
  // A button sits on an opaque surface. A floating notice shows the
  // underlying page through its corners and has no focus outline.
  final ({web.Element icon, Color border, Color? outline, Color? surface})? panel;
  final String? transition;
  final int? headingLevel;
  final double letterSpacing;

  @override
  State<SystemLabel> createState() => _SystemLabelState();
}

class _SystemLabelState extends State<SystemLabel> {
  web.HTMLElement? element, buttonHost;
  late Size size;
  late String font;
  double? baselineOffset;
  bool clipped = false;

  void panelStyle(web.HTMLElement label) {
    final panel = widget.panel!;
    label
      ..className = panel.surface == null ? 'system-notice'
        : panel.outline == null ? 'system-button' : 'system-button source-tool-focus'
      ..style.borderColor = cssColor(panel.border);
    if (panel.surface case final surface?) {
      label.style.setProperty('--surface', cssColor(surface));
      if (widget.background.a == 0) label.classList.add('system-button-plain');
    }
    if (panel.outline case final outline?) label.style.setProperty('--outline', cssColor(outline));
  }

  void apply(web.HTMLElement label) {
    baselineOffset = null;
    label
      ..lang = 'zh-CN'
      ..setAttribute('aria-hidden', 'true')
      ..style.cssText = 'pointer-events:none;color:${cssColor(widget.color)};background:${cssColor(widget.background)};$font'
      ..setAttribute('data-system-label', widget.text);
    if (label.firstChild != null) label.textContent = '';
    if (label.className.isNotEmpty) label.className = '';
    if (widget.panel case final panel?) {
      panelStyle(label);
      label.appendChild((panel.icon.cloneNode(true) as web.Element)..removeAttribute('id'));
    }
    if (widget.suffix case final suffix?) {
      label
        ..setAttribute('data-system-suffix', suffix.text)
        ..style.setProperty('--suffix-color', cssColor(suffix.color))
        ..style.setProperty('--suffix-size', '${suffix.size}px')
        ..style.setProperty('--suffix-height', widget.height == null ? 'normal' : '${widget.size * widget.height!}px');
    } else {
      label.removeAttribute('data-system-suffix');
    }
    if (widget.ellipsis) {
      label.style.whiteSpace = 'nowrap';
      if (clipped) {
        label.style
          ..overflow = 'hidden'
          ..textOverflow = 'ellipsis';
      }
    }
    if (widget.preWrap) {
      label.style
        ..whiteSpace = 'pre-wrap'
        ..overflowWrap = 'break-word';
    }
    if (widget.maxWidth != null) label.style.maxWidth = '${widget.maxWidth}px';
    if (widget.transition != null) label.style.transition = widget.transition!;
  }

  void measure() {
    font = 'font:${widget.weight} ${widget.size}px/${widget.height ?? 'normal'} '
      '${widget.serif ? _serif : systemSans};'
      'text-align:${widget.center ? 'center' : 'left'};'
      'letter-spacing:${widget.letterSpacing}em;'
      'width:${widget.width == null ? 'max-content' : '${widget.width}px'}';
    final probe = web.HTMLDivElement();
    apply(probe);
    probe.style.position = 'fixed';
    probe.style.visibility = 'hidden';
    web.document.body!.appendChild(probe);
    final bounds = probe.getBoundingClientRect();
    // Clip only overflowing labels. An unnecessary clip changes how
    // Chromium rasterizes text against the tag's solid background.
    clipped = widget.ellipsis && probe.scrollWidth > probe.clientWidth;
    // Keep the downstream Flutter borders on whole pixels for fractional CSS line heights.
    size = Size(bounds.width, widget.snapHeight ? bounds.height.roundToDouble() : bounds.height);
    probe.remove();
  }

  @override
  void initState() {
    super.initState();
    measure();
  }

  @override
  void didUpdateWidget(SystemLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = widget.text != oldWidget.text || widget.width != oldWidget.width ||
      widget.maxWidth != oldWidget.maxWidth || widget.size != oldWidget.size ||
      widget.weight != oldWidget.weight || widget.height != oldWidget.height ||
      widget.center != oldWidget.center || widget.serif != oldWidget.serif ||
      widget.letterSpacing != oldWidget.letterSpacing || widget.snapHeight != oldWidget.snapHeight ||
      widget.ellipsis != oldWidget.ellipsis || widget.preWrap != oldWidget.preWrap || widget.suffix != oldWidget.suffix ||
      widget.panel?.icon != oldWidget.panel?.icon;
    if (changed) measure();
    if (element == null) return;
    if (changed || widget.transition != oldWidget.transition) {
      apply(element!);
    } else {
      if (widget.color != oldWidget.color) element!.style.color = cssColor(widget.color);
      if (widget.panel != null && (widget.panel != oldWidget.panel || widget.background != oldWidget.background)) {
        panelStyle(element!);
      }
      if (widget.background != oldWidget.background) element!.style.backgroundColor = cssColor(widget.background);
    }
  }

  // The browser snaps line boxes to document pixels. A separate platform
  // layer would round the label origin and each line independently. Keep
  // the fractional origin inside the line box and leave a 1px ink margin.
  void alignBaseline(Duration _) {
    if (!mounted || element == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    if (!top.isFinite) return;
    final dy = top - top.floorToDouble();
    if (baselineOffset == dy) return;
    baselineOffset = dy;
    if (widget.panel?.surface != null) {
      // Keep the button's original fractional edge inside a pixel-aligned
      // platform view, so neither its border nor its SVG is resampled.
      buttonHost?.style.transform = 'translateY(${-dy}px)';
      element!.style.top = '${dy}px';
      return;
    }
    element!.style
      ..transform = 'translateY(${-dy}px)'
      ..padding = '${1 + dy}px 1px 1px'
      ..margin = '-1px';
  }

  void scheduleAlignment() {
    if (widget.panel != null && widget.panel!.surface == null) return;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback(alignBaseline);
    // Platform views can arrive after the first layout has already finished.
    binding.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    if (element != null) scheduleAlignment();
    return Semantics(label: widget.text + (widget.suffix?.text ?? ''), headingLevel: widget.headingLevel, excludeSemantics: true,
      child: SizedBox.fromSize(size: size, child: ExcludeFocus(child: IgnorePointer(
        child: HtmlElementView.fromTagName(key: ValueKey(widget.panel?.surface != null), tagName: 'div', onElementCreated: (view) {
          if (!mounted) return;
          final host = view as web.HTMLElement;
          if (widget.panel?.surface != null) {
            buttonHost = host;
            element = web.HTMLDivElement();
            host
              ..setAttribute('aria-hidden', 'true')
              ..style.pointerEvents = 'none'
              ..appendChild(element!);
          } else {
            buttonHost = null;
            element = host;
          }
          apply(element!);
          scheduleAlignment();
        })))));
  }
}
