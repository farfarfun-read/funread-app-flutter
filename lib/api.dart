import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

@Native<Bool Function(Uint32)>(symbol: 'funread_color_light', isLeaf: true)
external bool colorLight(int argb);

@Native<Pointer<Utf8> Function(Uint32, Pointer<Utf8>)>(symbol: 'funread_json')
external Pointer<Utf8> _run(int operation, Pointer<Utf8> input);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'funread_free')
external void _free(Pointer<Utf8> output);

Object? ruleData(String input) => _process<Object?>(13, jsonEncode(input));

Map<String, dynamic> recordPage(String json) => _process(0, json);
List<dynamic> bookmarkSections(String json) => _process(1, json);
String bookmarkMarkdown(String json) => _process(2, json);
Map<String, dynamic> favoriteGroups(String json) => _process(3, json);
Map<String, dynamic> favoriteEdit(Map original, Map<String, String> draft) => _process(4, jsonEncode([
  {'title': original['title'], 'group': original['group']}, draft,
]));

T _process<T>(int operation, String json) {
  final input = json.toNativeUtf8();
  try {
    final output = _run(operation, input);
    if (output == nullptr) {
      throw const FormatException('Invalid FunRead data');
    }
    try {
      return jsonDecode(output.toDartString()) as T;
    } finally {
      _free(output);
    }
  } finally {
    malloc.free(input);
  }
}

@Native<Float Function(Float, Int32, Int32, Float)>(symbol: 'funread_manga_pan', isLeaf: true)
external double mangaPan(double scale, int half, int initialHalf, double offset);

List<List<double>> mangaTones(int filter) {
  final layers = _process<List>(7, jsonEncode(filter));
  return [for (final layer in layers) (layer as List).cast<double>()];
}

@Native<Float Function(Float)>(symbol: 'funread_photo_rotation', isLeaf: true)
external double photoRotation(double degrees);

@Native<Int32 Function(Float, Float, Float)>(symbol: 'funread_photo_offset', isLeaf: true)
external int photoOffset(double start, double end, double extent);

@Native<Float Function(Float, Float, Float, Float, Float)>(symbol: 'funread_photo_left', isLeaf: true)
external double photoLeft(double center, double source, double extent, double fit, double scale);

@Native<Float Function(Float, Float, Float, Float, Int32)>(symbol: 'funread_photo_drag', isLeaf: true)
external double photoDrag(double start, double end, double extent, double delta, int limit);

@Native<Void Function(Float, Float, Float, Float, Float, Pointer<Float>)>(
  symbol: 'funread_curl_geometry', isLeaf: true)
external void _curlGeometry(double width, double cx, double cy, double x, double y, Pointer<Float> output);

Float32List curlGeometry(Map turn) {
  final output = Float32List(23);
  final corner = turn['corner'] as List;
  _curlGeometry(turn['width'].toDouble(), corner[0].toDouble(), corner[1].toDouble(),
    turn['x'], turn['y'], output.address);
  return output;
}

@Native<Int32 Function(Int32, Int32, Float, Float, Int32, Bool, Bool)>(
    symbol: 'funread_reader_touch', isLeaf: true)
external int readerTouch(int state, int event, double dx, double dy, int slop, bool selected, bool moved);

@Native<Int32 Function(Float, Float, Float, Float, Int32, Int32, Int32, Float)>(
    symbol: 'funread_horizontal_drag', isLeaf: true)
external int horizontalDrag(double sx, double sy, double x, double y, int pointers,
    int threshold, int direction, double last);

@Native<Bool Function(Float, Float, Int32)>(symbol: 'funread_page_drag', isLeaf: true)
external bool pageDrag(double x, double y, int threshold);

@Native<Int32 Function(Float, Int32)>(symbol: 'funread_fling_pixels', isLeaf: true)
external int flingPixels(double time, int distance);

@Native<Bool Function(Pointer<Double>, Int32, Int32, Int64, Bool)>(
  symbol: 'funread_auto_page_step', isLeaf: true)
external bool _autoPageStep(Pointer<Double> motion, int height, int seconds, int elapsed, bool scroll);

bool autoPageStep(Float64List motion, int height, int seconds, int elapsed, bool scroll) {
  if (motion.length != 3) throw ArgumentError.value(motion.length, 'length');
  return _autoPageStep(motion.address, height, seconds, elapsed, scroll);
}

@Native<Bool Function(Int32, Float, Bool, Bool, Pointer<Float>)>(
  symbol: 'funread_turn_layers', isLeaf: true)
external bool _turnLayers(int width, double offset, bool forward, bool cover, Pointer<Float> output);

Float32List? turnLayers(int width, double offset, bool forward, bool cover) {
  final output = Float32List(3);
  return _turnLayers(width, offset, forward, cover, output.address) ? output : null;
}
