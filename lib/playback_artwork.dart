import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show Uint8List, rootBundle;
import 'package:path_provider/path_provider.dart';

/// audio_service can publish a private file without downloading the original
/// cover again. Only a small, re-encoded first frame leaves the reader.
class PlaybackArtwork {
  PlaybackArtwork({this.cache = getTemporaryDirectory});
  final Future<Directory> Function() cache;
  late final _directory = _prepare();
  File? _file;
  Uint8List? _preview;
  int _generation = 0;
  Uri? get uri => _file?.uri;
  Uint8List? get preview => _preview;

  Future<Directory> _prepare() async {
    final dir = Directory('${(await cache()).path}/funread-playback');
    await dir.create();
    if (await FileSystemEntity.type(dir.path, followLinks: false) != FileSystemEntityType.directory) {
      throw const FileSystemException('无效的通知临时目录');
    }
    // A previous Android process may have been killed without a stop event.
    final owned = RegExp(r'^cover-[a-f0-9]{32}\.png$');
    await for (final file in dir.list(followLinks: false)) {
      if (file is File && owned.hasMatch(file.uri.pathSegments.last)) await _remove(file);
    }
    return dir;
  }

  Future<void> _remove(File? file) async {
    if (file == null) return;
    try {
      await file.delete();
    } on FileSystemException {
      // Android can reclaim files from the cache at any time.
    }
  }

  Future<void> clear() async {
    _generation++;
    final previous = _file;
    _file = null;
    _preview = null;
    await _remove(previous);
  }

  Future<Uri?> load(Future<Uint8List>? cover) async {
    final request = ++_generation;
    Uint8List? thumbnail;
    if (cover != null) {
      try {
        final data = await cover;
        if (request != _generation) return null;
        if (data.isNotEmpty && data.length <= 8 << 20) thumbnail = await _thumbnail(data);
      } on Exception {
        // A broken shelf cover must not interrupt playback.
      }
    }
    final data = thumbnail ?? Uint8List.sublistView(await rootBundle.load('assets/icon_read_book.png'));
    if (request != _generation) return null;
    final dir = await _directory;
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final file = File('${dir.path}/cover-$id.png');
    await file.create(exclusive: true);
    try {
      await file.writeAsBytes(data);
      if (request != _generation) return null;
      final previous = _file;
      _file = file;
      _preview = thumbnail;
      await _remove(previous);
      return request == _generation ? file.uri : null;
    } finally {
      if (_file != file) await _remove(file);
    }
  }

  Future<Uint8List?> _thumbnail(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final image = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = image.width, h = image.height;
        if (w <= 16 || h <= 16 || w * h > 48000000) return null;
        final scale = min(1.0, 320 / max(w, h));
        final codec = await image.instantiateCodec(
          targetWidth: max(1, (w * scale).round()), targetHeight: max(1, (h * scale).round()),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
            return png == null ? null : Uint8List.sublistView(png);
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        image.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
}
