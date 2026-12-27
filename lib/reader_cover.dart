import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cover_text.dart';
export 'cover_text.dart';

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
        CoverText(widget.name, widget.settings['drawAuthor'] == true ? widget.author : null, widget.accent),
      child: Image.memory(_custom ?? widget.settings['image'], fit: BoxFit.cover, excludeFromSemantics: true),
    ),
  );
}
