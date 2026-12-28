import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';

final diagnostics = Diagnostics();

class Diagnostics {
  final events = <String>[];
  final crashes = <String>[];
  File? _file;
  bool debug = false;

  void attach(Directory root) {
    final file = File('${root.path}/reader-errors.txt');
    if (_file?.path == file.path) return;
    _file = file;
    try {
      if (file.existsSync() && file.lengthSync() <= 128 << 10) {
        crashes.addAll(file.readAsStringSync().split('\n\n').where((row) => row.isNotEmpty).take(20));
      }
    } on FileSystemException {
      // Diagnostics must not prevent opening the library.
    } on FormatException {
      // A truncated write can leave an incomplete UTF-8 sequence.
    }
  }

  void record(String area, Object error, StackTrace? stack, {bool crash = false}) {
    // Never persist exception text, request data, file paths or book content.
    final frames = RegExp(r'package:funread_app_flutter/[\w/]+\.dart:\d+(?::\d+)?')
        .allMatches(stack?.toString() ?? '').take(12).map((m) => m[0]);
    final entry = ['${DateTime.now()}  $area  ${error.runtimeType}', ...frames].join('\n');
    final rows = crash ? crashes : events;
    rows.insert(0, entry);
    final limit = crash ? 20 : 100;
    if (rows.length > limit) rows.length = limit;
    if (crash) _persist();
  }

  void clear(bool crash) {
    if (crash) _file?.writeAsStringSync('');
    (crash ? crashes : events).clear();
  }

  void _persist() {
    try {
      _file?.writeAsStringSync(crashes.join('\n\n'));
    } on FileSystemException {
      // Keep the original error handler active even when storage is full.
    }
  }

  void install() {
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      record('Flutter', details.exception, details.stack, crash: true);
      report?.call(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final previous = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      record('Dart', error, stack, crash: true);
      return previous?.call(error, stack) ?? false;
    };
  }
}
