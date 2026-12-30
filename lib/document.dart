import 'package:flutter/gestures.dart' show GestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:markdown/markdown.dart' as md;

import 'reader_theme.dart';

Future<void> readerTextDialog(BuildContext context, Map colors, String title, String text, {
  required String close, required Future<void> Function(BuildContext, String)? link, bool help = true,
}) {
  final background = Color(colors['background']);
  final color = readerBrightness(background) == Brightness.dark ? const Color(0xb3ffffff) : const Color(0xa6000000);
  final foreground = readerBrightness(Color(colors['primary'])) == Brightness.dark ? Colors.white : Colors.black87;
  return readerDialog<void>(
    context: context,
    builder: (dialog) => ReaderTheme(config: colors, child: FractionallySizedBox(heightFactor: .9, child: Dialog(
      insetPadding: const EdgeInsets.all(16),
      elevation: help ? 20 : null,
      shadowColor: help ? Colors.black87 : null,
      backgroundColor: background,
      shape: const RoundedRectangleBorder(),
      child: Column(children: [
        AppBar(
          primary: false, automaticallyImplyLeading: false,
          elevation: help ? 0 : null,
          title: Text(title, style: help
              ? const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0) : null),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(52, 48), padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: TextStyle(fontSize: 14, fontWeight: help ? FontWeight.w600 : FontWeight.w500, letterSpacing: 0),
                foregroundColor: foreground),
              onPressed: () => Navigator.pop(dialog), child: Text(close),
            ),
          ],
        ),
        // Captured debug pages are untrusted source text, never render their HTML.
        Expanded(child: link == null
            ? Scrollbar(child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SizedBox(width: double.infinity, child: SelectableText(text, style: TextStyle(color: color))),
              ))
            : ReaderDocument(content: text, markdown: true, color: color,
                linkColor: Color(colors['accent'] ?? colors['primary']), link: (url) => link(dialog, url))),
      ]),
    ))),
  );
}

// Release notes may come from the network. Never resolve file or asset paths.
class DocumentFactory extends WidgetFactory {
  @override
  ImageProvider? imageProviderFromFileUri(String url) => null;

  @override
  ImageProvider? imageProviderFromAsset(String url) => null;

  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return null;
    }
    return super.imageProviderFromNetwork(url);
  }
}

class _HelpFactory extends DocumentFactory {
  // Android's monospace advance is 7 dp at the default 14 sp help size.
  @override
  InlineSpan? buildTextSpan({
    List<InlineSpan>? children, GestureRecognizer? recognizer, TextStyle? style, String? text,
  }) {
    if (style?.fontFamily == 'monospace' && style?.fontSize != null) {
      style = style!.copyWith(letterSpacing: style.fontSize! * (7 / (14 * .87) - .6));
    }
    return super.buildTextSpan(children: children, recognizer: recognizer, style: style, text: text);
  }

  // Markwon lays out code and tables within the TextView. Keep indentation
  // and explicit line breaks while allowing long examples to wrap.
  @override
  Widget? buildHorizontalScrollView(BuildTree tree, Widget child) => switch (tree.element.localName) {
    'pre' || 'table' => child,
    _ => super.buildHorizontalScrollView(tree, child),
  };

  // Markwon uses the shorter Latin font metrics for labels such as urlRule.
  // The nested explanation starts a separate line with its own font metrics.
  static bool latinLabel(dom.Element item) {
    final label = item.nodes.takeWhile((node) =>
        node is! dom.Element || (node.localName != 'ul' && node.localName != 'ol'))
        .map((node) => node.text).join().trim();
    return label.isNotEmpty && label.codeUnits.every((unit) => unit < 128);
  }

  static CustomStylesBuilder styles(Color color, Color? linkColor) {
    // Markwon applies the foreground RGB with alpha 75 for rules, 25 for
    // code and quotes, and 22 for alternating table rows.
    final rgb = (color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');
    final rule = '1px solid #${rgb}4b';
    final shade = '#${rgb}19';
    const codeFont = 'monospace, sans-serif';

    Map<String, String> cellStyle(dom.Element cell) {
      final row = cell.parent;
      final section = row?.parent;
      final first = row?.previousElementSibling == null && section?.previousElementSibling == null;
      final last = cell.nextElementSibling == null;
      final columns = row?.children.length ?? 0;
      // The HTML renderer includes each border in the inset. Draw shared
      // edges once and leave exactly 4 dp on all four sides of the text.
      return {
        'border-left': rule, 'border-bottom': rule,
        if (first) 'border-top': rule,
        if (last) 'border-right': rule,
        'padding': '${first ? 3 : 4}px ${last ? 3 : 4}px 3px 3px',
        'vertical-align': 'top',
        'text-align': cell.attributes['align'] ?? 'left',
        if (columns > 0) 'width': '${100 / columns}%',
        if (cell.localName == 'th') 'font-weight': '600',
        if (section != null && section.localName == 'tbody' && row != null && section.children.indexOf(row).isOdd)
          'background-color': '#${rgb}16',
      };
    }

    return (element) => switch (element.localName) {
      'a' when linkColor != null => {'color': '#${(linkColor.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}'},
      'h1' || 'h2' => {
        'border-bottom': rule, 'font-weight': '600',
        if (element.localName == 'h2') 'margin-top': '18px',
        if (element.localName == 'h2' && element.previousElementSibling == null) 'padding-top': '2px',
        'margin-bottom': '16px',
        'line-height': element.localName == 'h2' ? '1.28' : '1.41',
      },
      'ul' || 'ol' => {'padding-left': '24px', 'line-height': '${20 / 14}'},
      'li' when latinLabel(element) => {'line-height': '${16 / 14}'},
      'h3' => {
        'font-size': '16px', 'line-height': '1.5', 'font-weight': '600', 'margin-bottom': '16px',
      },
      'strong' => {'font-weight': '600'},
      'hr' => {'border-top': '4px solid $shade', 'margin': '22px 0'},
      'pre' => {
        'font-size': '0.87em', 'font-family': codeFont, 'background-color': shade,
        'line-height': '${16 / (14 * .87)}',
        'padding': '1.2em 0 ${element.text.endsWith('\n') ? '0' : '1.2em'} 8px', 'margin': '16px 0',
      },
      'code' when element.parent?.localName == 'pre' => {'font-family': codeFont},
      'code' => {
        'font-size': '0.87em', 'font-family': codeFont, 'background-color': shade,
        'padding': '0 .6em',
      },
      'table' => {'border-spacing': '0', 'width': '100%'},
      'td' || 'th' => cellStyle(element),
      'p' when element.parent?.localName == 'blockquote' => {'margin': '0'},
      // Android's quote span indents only the leading edge of the text.
      'blockquote' => {
        'border-left': '4px solid $shade', 'margin-left': '4px', 'margin-right': '0',
        'margin-top': '16px', 'padding-left': '16px',
      },
      _ => null,
    };
  }

  // Markwon centers bullets in the 24 dp list indent. The HTML renderer
  // reserves a 5 dp gap, so a 14 dp marker box shares the same center.
  @override
  Widget? buildListMarker(BuildTree tree, InheritedProperties resolved, String listStyleType, int index) {
    if (listStyleType != 'disc' && listStyleType != 'circle' && listStyleType != 'square') {
      return super.buildListMarker(tree, resolved, listStyleType, index);
    }
    final style = resolved.prepareTextStyle();
    final color = style.color ?? Colors.black;
    final side = ((style.fontSize ?? 14) * 8 / 14).floorToDouble().clamp(1.0, 12.0);
    final hollow = listStyleType == 'circle';
    return SizedBox(
      width: 14, height: side + 2,
      child: Transform.translate(offset: const Offset(0, 1.5), child: Center(child: SizedBox.square(
        dimension: hollow ? side + 1 : side,
        child: DecoratedBox(decoration: BoxDecoration(
          shape: listStyleType == 'square' ? BoxShape.rectangle : BoxShape.circle,
          color: hollow ? null : color,
          border: hollow ? Border.all(color: color) : null,
        )),
      ))),
    );
  }
}

class ReaderDocument extends StatefulWidget {
  const ReaderDocument({
    super.key,
    required this.link,
    this.resize,
    required this.content,
    required this.markdown,
    required this.color,
    this.linkColor,
    this.notes = false,
  });

  final Future<void> Function(String) link;
  final ValueChanged<int>? resize;
  final String content;
  final bool markdown;
  final Color color;
  final Color? linkColor;
  final bool notes;

  @override
  State<ReaderDocument> createState() => _ReaderDocumentState();
}

class _ReaderDocumentState extends State<ReaderDocument> {
  final _body = GlobalKey();
  int? _height;
  late String _html = _render();

  String _render() => widget.markdown
      ? md.markdownToHtml(widget.content, extensionSet: md.ExtensionSet.gitHubFlavored)
      : widget.content;

  @override
  void didUpdateWidget(ReaderDocument oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content || oldWidget.markdown != widget.markdown) {
      _html = _render();
    }
  }

  void _resize() {
    if (!widget.notes) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = _body.currentContext?.size;
      if (size == null) return;
      // The update dialog has a 56 dp toolbar and a 59 dp action row.
      final height = 115 + size.height.ceil().clamp(0, 360);
      if (height == _height) return;
      _height = height.toInt();
      widget.resize?.call(_height!);
    });
  }

  @override
  Widget build(BuildContext context) {
    _resize();
    final help = widget.markdown && !widget.notes;
    final scroll = Scrollbar(
      child: SingleChildScrollView(
        child: NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _resize();
            return false;
          },
          child: SizeChangedLayoutNotifier(
            child: SizedBox(
              key: _body,
              width: double.infinity,
              child: Padding(
                padding: widget.notes
                    ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
                    : EdgeInsets.zero,
                child: SelectionArea(
                  child: HtmlWidget(
                    _html,
                    factoryBuilder: help ? _HelpFactory.new : DocumentFactory.new,
                    customStylesBuilder: help ? _HelpFactory.styles(widget.color, widget.linkColor) : null,
                    textStyle: TextStyle(
                      fontSize: 14, color: widget.color, letterSpacing: 0,
                      height: widget.notes ? 1.35 : 20 / 14,
                    ),
                    onTapUrl: (url) async {
                      if (url.startsWith('#')) return false;
                      await widget.link(url);
                      return true;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // ScrollTextView clips scrolling text to the padded viewport.
    return widget.notes ? scroll : Padding(padding: const EdgeInsets.all(12), child: scroll);
  }
}
