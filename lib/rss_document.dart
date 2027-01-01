import 'dart:convert';
import 'dart:typed_data';

import 'package:csslib/parser.dart' as css;
import 'package:csslib/visitor.dart' as ast;
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:mime/mime.dart';

import 'app_labels.dart';
import 'document.dart';
import 'file_manager.dart';
import 'photo.dart';
import 'source_reader.dart';

Future<Uint8List> rssImage(String url, Map request, {void Function(VoidCallback)? cancel}) async {
  final Uint8List bytes;
  if (url.startsWith('data:')) {
    if (!url.startsWith('data:image/') || url.length > 16 << 20) throw const FormatException('图片格式或大小有误');
    bytes = UriData.parse(url).contentAsBytes();
  } else {
    bytes = await sourceImage(url, request, cancel: cancel);
  }
  if (bytes.length > 2 &&
      (bytes[0] == 0x1f && bytes[1] == 0x8b ||
          utf8.decode(bytes.take(1024).toList(), allowMalformed: true).trimLeft().startsWith('<'))) {
    return renderSvg(bytes);
  }
  return bytes;
}

// Build only the media controls. Never execute script or event attributes from
// an extracted article under the origin of the article URL.
String rssVideoHtml(List<Uri> sources) {
  const escape = HtmlEscape(HtmlEscapeMode.attribute);
  final tracks = sources.map((url) => '<source src="${escape.convert(url.toString())}">').join();
  return '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>body{margin:0;background:black}video{width:100%;height:100vh}</style>'
      '<video controls autoplay playsinline>$tracks</video>';
}

Widget? rssMedia(dom.Element element, Uri? base, void Function(List<Uri>, bool) open) {
  final video = element.localName == 'video';
  if (!video && element.localName != 'iframe') return null;
  final urls = <Uri>{};
  for (final node in [element, if (video) ...element.children.where((child) => child.localName == 'source')]) {
    for (final key in ['src', 'data-src']) {
      final value = node.attributes[key]?.trim();
      if (value == null || value.isEmpty) continue;
      try {
        urls.add(sourceUri(value, base));
        break;
      } on FormatException {
        // A lazy player can have a placeholder or an invalid first source.
      }
    }
  }
  if (urls.isEmpty) return null;
  return OutlinedButton.icon(
    onPressed: () => open(urls.toList(), video),
    icon: Icon(video ? Icons.play_circle_outline : Icons.open_in_browser),
    label: Text(video ? '播放视频' : '打开嵌入页面'),
  );
}

class RssDocumentFactory extends DocumentFactory {
  RssDocumentFactory(this.request, {this.style = ''});

  final Map request;
  final String style;
  SaveDocument? _save;
  dom.DocumentFragment? _fragment;
  final _styles = <dom.Element, StylesMap>{};

  @override
  StylesMap? customStylesBuilder(dom.Element element) {
    if (style.isEmpty || style.length > 65536) return null;
    final root = element.parentNode;
    if (root is dom.DocumentFragment && root != _fragment) {
      _fragment = root;
      _styles.clear();
      try {
        _applyStyle(root);
      } catch (_) {
        // Malformed optional styles must not prevent the article from opening.
      }
    }
    return _styles[element];
  }

  void _applyStyle(dom.DocumentFragment root) {
    final rules = css.parse(style).topLevels.whereType<ast.RuleSet>();
    final weights = <dom.Element, Map<String, int>>{};
    var selectors = 0, remaining = 100000;
    for (final rule in rules) {
      final declarations = <(String, String, bool)>[];
      for (final item in rule.declarationGroup.declarations.whereType<ast.Declaration>()) {
        final text = item.span.text;
        final value = text
            .substring(text.indexOf(':') + 1)
            .trim()
            .replaceFirst(RegExp(r'\s*!important$', caseSensitive: false), '');
        if (value.isEmpty ||
            value.length > 1024 ||
            value.contains(RegExp(r'[;{}\\]|url\s*\(', caseSensitive: false))) {
          continue;
        }
        declarations.add((item.property.toLowerCase(), value, item.important));
      }
      if (declarations.isEmpty || rule.selectorGroup == null) continue;
      for (final selector in rule.selectorGroup!.selectors) {
        if (++selectors > 128) return;
        final name = selector.span?.text.trim() ?? '';
        if (name.isEmpty || name.length > 512 || selector.length > 32) continue;
        final isBody = name == 'body' || name == 'html';
        final List<dom.Element> matches;
        try {
          matches = isBody
              ? root.children
              : root.querySelectorAll(name.replaceFirst(RegExp(r'^(?:html\s+)?body\s+'), ''));
        } catch (_) {
          continue;
        }
        var weight = 0;
        if (!isBody) {
          for (final step in selector.simpleSelectorSequences) {
            final part = step.simpleSelector;
            weight += part is ast.IdSelector
                ? 4096
                : part is ast.ElementSelector
                ? 1
                : 64;
          }
        }
        for (final node in matches) {
          remaining -= declarations.length;
          if (remaining < 0) return;
          final priority = weights.putIfAbsent(node, () => {});
          for (final (property, value, important) in declarations) {
            final rank = weight + (important ? 1 << 20 : 0);
            if ((priority[property] ?? -1) > rank) continue;
            priority[property] = rank;
            (_styles[node] ??= {})[property] = value;
          }
        }
      }
    }
  }

  // CSS backgrounds must not start a separate unfiltered HTTP request.
  @override
  ImageProvider? imageProviderFromNetwork(String url) => null;

  @override
  Widget? buildImageWidget(BuildTree tree, ImageSource src) {
    final uri = Uri.tryParse(src.url);
    if (uri == null) return null;
    if (uri.scheme == 'data') {
      if (!src.url.startsWith('data:image/') || src.url.length > 16 << 20) return null;
    } else if (uri.userInfo.isNotEmpty || uri.host.isEmpty || !{'http', 'https'}.contains(uri.scheme)) {
      return null;
    }
    return _Picture(
      key: ObjectKey(src),
      uri: uri,
      request: request,
      linked: tree.element.parent?.localName == 'a',
      label: src.image?.alt ?? src.image?.title ?? '图片',
      hold: _hold,
    );
  }

  Future<void> _hold(BuildContext context, Uint8List bytes) async {
    final colors = exportColors(context);
    final choice = await fileActions(context, colors, context.label('image', '图片'), [
      context.label('action_save', '保存'),
      context.label('select_folder', '选择文件夹'),
    ]);
    if (!context.mounted || choice == null) return;
    try {
      final save = choice == 0 && _save != null ? _save : await pickExportFolder(context, colors);
      if (save == null || !context.mounted) return;
      _save = save;
      if (choice == 1) return;
      final mime = lookupMimeType('', headerBytes: bytes);
      final extension = mime == null ? null : extensionFromMime(mime);
      if (mime == null || !mime.startsWith('image/') || extension == null) {
        throw const FormatException('图片格式无法识别');
      }
      await save('FunRead_${DateTime.now().millisecondsSinceEpoch}.$extension', bytes, mime);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('保存成功')));
    } catch (_) {
      _save = null;
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('保存图片出错，请重新选择文件夹')));
      }
    }
  }
}

class _Picture extends StatefulWidget {
  const _Picture({
    super.key,
    required this.uri,
    required this.request,
    required this.linked,
    required this.label,
    required this.hold,
  });

  final Uri uri;
  final Map request;
  final bool linked;
  final String label;
  final Future<void> Function(BuildContext context, Uint8List bytes) hold;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  VoidCallback? _cancel;
  late final Future<Uint8List> _image = _load();

  Future<Uint8List> _load() async {
    return rssImage(
      widget.uri.toString(),
      widget.request,
      cancel: (cancel) {
        if (!mounted) return cancel();
        _cancel = cancel;
      },
    );
  }

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _image,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Text(widget.label);
      final bytes = snapshot.data;
      if (bytes == null) return const SizedBox.shrink();
      return GestureDetector(
        onTap: widget.linked ? null : () => showPhoto(context, load: () => _image, label: widget.label),
        onLongPress: () => widget.hold(context, bytes),
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          semanticLabel: widget.label,
          errorBuilder: (_, _, _) => Text(widget.label),
        ),
      );
    },
  );
}
