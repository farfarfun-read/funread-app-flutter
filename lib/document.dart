import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:markdown/markdown.dart' as md;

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

// Markwon centers bullets in the 24 dp list indent. The HTML renderer
// reserves a 5 dp gap, so a 14 dp marker box shares the same center.
class _HelpFactory extends DocumentFactory {
  // Markwon uses the shorter Latin font metrics for labels such as urlRule.
  // The nested explanation starts a separate line with its own font metrics.
  static bool latinLabel(dom.Element item) {
    final label = item.nodes.takeWhile((node) =>
        node is! dom.Element || (node.localName != 'ul' && node.localName != 'ol'))
        .map((node) => node.text).join().trim();
    return label.isNotEmpty && label.codeUnits.every((unit) => unit < 128);
  }

  @override
  Widget? buildListMarker(BuildTree tree, InheritedProperties resolved, String listStyleType, int index) {
    if (listStyleType != 'disc' && listStyleType != 'circle') {
      return super.buildListMarker(tree, resolved, listStyleType, index);
    }
    final color = resolved.prepareTextStyle().color ?? Colors.black;
    final hollow = listStyleType == 'circle';
    return SizedBox(
      width: 14, height: 10,
      child: Center(child: SizedBox.square(
        dimension: hollow ? 9 : 8,
        child: DecoratedBox(decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: hollow ? null : color,
          border: hollow ? Border.all(color: color) : null,
        )),
      )),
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
    this.notes = false,
  });

  final Future<void> Function(String) link;
  final ValueChanged<int>? resize;
  final String content;
  final bool markdown;
  final Color color;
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
                    customStylesBuilder: !help ? null : (element) => switch (element.localName) {
                      'h1' || 'h2' => {
                        'border-bottom': '1px solid #aaa', 'font-weight': '600',
                        if (element.localName == 'h2') 'margin-top': '18px',
                        if (element.localName == 'h2' && element.previousElementSibling == null) 'padding-top': '2px',
                        'margin-bottom': '16px',
                        'line-height': element.localName == 'h2' ? '1.28' : '1.41',
                      },
                      'ul' || 'ol' => {'padding-left': '24px', 'line-height': '${20 / 14}'},
                      'li' when _HelpFactory.latinLabel(element) => {'line-height': '${16 / 14}'},
                      'h3' => {
                        'font-size': '16px', 'line-height': '1.5', 'font-weight': '600', 'margin-bottom': '16px',
                      },
                      'strong' => {'font-weight': '600'},
                      'p' when element.parent?.localName == 'blockquote' => {'margin': '0'},
                      // Android's quote span indents only the leading edge of the text.
                      'blockquote' => {
                        'border-left': '4px solid #ddd', 'margin-left': '4px', 'margin-right': '0',
                        'margin-top': '16px', 'padding-left': '16px',
                      },
                      _ => null,
                    },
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
