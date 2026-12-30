import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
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
                    factoryBuilder: DocumentFactory.new,
                    customStylesBuilder: !widget.markdown || widget.notes ? null : (element) => switch (element.localName) {
                      'h1' || 'h2' => {
                        'border-bottom': '1px solid #aaa', 'font-weight': 'bold', 'margin-bottom': '14px',
                        if (element.localName == 'h2') 'line-height': '1.38',
                      },
                      'ul' || 'ol' => {'padding-left': '24px'},
                      'h3' => {
                        'font-size': '16px', 'line-height': '1.5', 'font-weight': 'bold', 'margin-bottom': '14px',
                      },
                      'strong' => {'font-weight': 'bold'},
                      'p' when element.parent?.localName == 'blockquote' => {'margin': '0'},
                      // Android's quote span indents only the leading edge of the text.
                      'blockquote' => {
                        'border-left': '4px solid #ddd', 'margin-left': '4px', 'margin-right': '0',
                        'margin-top': '15px', 'padding-left': '16px',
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
