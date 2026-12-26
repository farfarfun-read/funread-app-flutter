import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<Map> coverSettings(BuildContext context, MethodChannel channel) async {
  final settings = (await channel.invokeMapMethod('artwork'))!;
  if (context.mounted) await precacheImage(MemoryImage(settings['image']), context);
  return settings;
}

Future<Map> coverListConfig(MethodChannel channel) async {
  final config = (await channel.invokeMapMethod('config'))!;
  config['artwork'] = (await channel.invokeMapMethod('artwork'))!;
  return config;
}

class ReaderCover extends StatefulWidget {
  const ReaderCover({super.key, required this.channel, required this.settings,
    required this.name, this.author, this.path, this.request, this.onImage, required this.accent});

  factory ReaderCover.row(MethodChannel channel, Map config, Map row) {
    final key = row['key'] ?? row['url'];
    final folder = row['folder'];
    return ReaderCover(
      key: ValueKey((key, folder, row['origin'], row['cover'], row['wifi'], config['artwork']['defaultOnly'])),
      channel: channel, settings: config['artwork'], accent: Color(config['accent']),
      name: folder == null ? row['name'] : '', author: row['author'], path: row['cover'],
      request: {'key': key, 'folder': folder, 'origin': row['origin'], 'cover': row['cover']},
    );
  }

  final MethodChannel channel;
  final Map settings;
  final String? path;
  final ValueChanged<Uint8List>? onImage;
  final Map? request;
  final String name;
  final String? author;
  final Color accent;

  @override
  State<ReaderCover> createState() => _ReaderCoverState();
}

class _ReaderCoverState extends State<ReaderCover> {
  Uint8List? _custom;

  @override
  void initState() {
    super.initState();
    if (widget.settings['defaultOnly'] != true && widget.path?.isNotEmpty == true &&
        widget.path != 'use_default_cover') {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.channel.invokeMethod<Uint8List>('preview', widget.request ?? widget.path);
      if (!mounted || bytes == null) return;
      var failed = false;
      await precacheImage(MemoryImage(bytes), context, onError: (_, _) => failed = true);
      if (mounted && !failed) {
        setState(() => _custom = bytes);
        widget.onImage?.call(bytes);
      }
    } on PlatformException {
      // Keep the configured default artwork when the file or network image is unavailable.
    }
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: CustomPaint(
      foregroundPainter: _custom != null || widget.settings['drawName'] != true ? null :
        _CoverText(widget.name, widget.settings['drawAuthor'] == true ? widget.author : null, widget.accent),
      child: Image.memory(_custom ?? widget.settings['image'], fit: BoxFit.cover, excludeFromSemantics: true),
    ),
  );
}

class _CoverText extends CustomPainter {
  _CoverText(this.name, this.author, this.accent);
  final String name;
  final String? author;
  final Color accent;
  static final _punctuation = RegExp(r'\p{P}+', unicode: true);

  @override
  void paint(Canvas canvas, Size size) {
    void draw(String text, bool title) {
      final letters = text.replaceAll(_punctuation, '').trim().runes.toList();
      var font = size.width / (title ? 6 : 10);
      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = font / 5
        ..color = Colors.white;
      final fill = Paint()..color = accent;
      final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: 1);
      void layout(String letter, Paint paint) {
        painter.text = TextSpan(text: letter, style: TextStyle(fontSize: font, foreground: paint,
          fontWeight: title ? FontWeight.bold : FontWeight.normal));
        painter.layout();
      }
      layout('M', fill);
      var x = size.width * (title ? .2 : .8);
      var y = title ? size.height * .2 :
        (size.height * .95 - letters.length * painter.height).clamp(size.height * .3, size.height).toDouble();
      for (var i = 0; i < letters.length; i++) {
        final letter = String.fromCharCode(letters[i]);
        for (final paint in [outline, fill]) {
          layout(letter, paint);
          final baseline = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
          painter.paint(canvas, Offset(x - painter.width / 2, y - baseline));
        }
        y += painter.height;
        if (!title && y > size.height * .95) break;
        if (title && y > size.height * .8) {
          x += font;
          if (x > size.width + font) break;
          font = size.width / 10;
          layout('M', fill);
          y = (size.height - (letters.length - i - 1) * painter.height) / 2;
        }
      }
      painter.dispose();
    }
    draw(name, true);
    if (author != null) draw(author!, false);
  }

  @override
  bool shouldRepaint(_CoverText old) => old.name != name || old.author != author || old.accent != accent;
}
