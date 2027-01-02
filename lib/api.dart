import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show rootBundle;

part 'library.dart';

@Native<Bool Function(Uint32)>(symbol: 'funread_color_light', isLeaf: true)
external bool colorLight(int argb);

@Native<Pointer<Utf8> Function(Uint32, Pointer<Utf8>)>(symbol: 'funread_json')
external Pointer<Utf8> _run(int operation, Pointer<Utf8> input);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'funread_free')
external void _free(Pointer<Utf8> output);

@Native<Pointer<Utf8> Function(Pointer<Uint8>, Size, Uint32, Uint32, Size, Bool)>(symbol: 'funread_scan')
external Pointer<Utf8> _scan(Pointer<Uint8> bytes, int length, int width, int height, int stride, bool gallery);

String? scanCode(Uint8List bytes, int width, int height, int stride, {required bool gallery}) {
  if (bytes.isEmpty || width <= 0 || height <= 0 || stride <= 0) return null;
  final data = malloc<Uint8>(bytes.length);
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    final output = _scan(data, bytes.length, width, height, stride, gallery);
    if (output == nullptr) return null;
    try {
      return jsonDecode(output.toDartString()) as String;
    } finally {
      _free(output);
    }
  } finally {
    malloc.free(data);
  }
}

Map sourceDraft(Map source,List<Map<String,String>> tabs,bool rss,List options,bool complete)=>_process<Map>(10,jsonEncode({
 'source':source,'tabs':tabs,'rss':rss,'options':options,'autoComplete':complete,'foldLongS':true,'imageClasses':[],
}));

Future<List<List<int>>> searchGroups(String key, bool precision, List<List<String>> rows) => Isolate.run(() {
  final List groups = sourcePolicy({'action': 'search', 'key': key, 'precision': precision, 'rows': rows})['groups'];
  return [for (final group in groups) List<int>.from(group)];
});

List<String> pageTips(int chapter, int chapters, int page, int pages) =>
    _process<List>(40, jsonEncode([chapter, chapters, page, pages])).cast<String>();

List sourceManagementOrder(int mode, bool ascending, List values, List labels) =>
    _process<List>(43, jsonEncode([mode, ascending, values, labels]));

Map sourcePolicy(Map input) => _process<Map>(39, jsonEncode(input));
Map backupPlan(List<String> groups) => _process<Map>(49, jsonEncode(groups));
List<Map> parseFeed(String document) => _process<List>(24, jsonEncode(document)).cast<Map>();
String decodeSource(String charset, List<int> data) => _process<String>(25, jsonEncode([charset, base64Encode(data)]));

Future<List> renderChapter(String text, int mode, int indent) async {
  Future<List?> convert([String? data]) =>
      Isolate.run(() => _process<List?>(35, jsonEncode([text, mode, indent, data])));
  return await convert() ??
      await convert(await rootBundle.loadString('assets/chinese/${mode == 1 ? 't2s' : 's2t'}.txt', cache: false)) ??
      (throw const FormatException('无法载入简繁词典'));
}

const androidTapActions = {-1: -1, 0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 15, 6: 16, 7: 5, 8: 17, 9: 18, 10: 10, 11: 19, 12: 20, 13: 13};

List<int> defaultTaps([Map preferences = const {}]) => [
  for (final cell in _process<List>(17, '[]'))
    androidTapActions[preferences[cell[0]]] ?? cell[1],
];

Map<String, int> androidTaps(List taps) {
  final reverse = {for (final entry in androidTapActions.entries) entry.value: entry.key};
  return {
    for (final (i, cell) in _process<List>(17, '[]').indexed)
      cell[0]: reverse[taps[i]] ?? cell[1],
  };
}

int tapAction(double x,double y,double width,double height,List<int> cells,bool playing)=>
    _process<int>(36,jsonEncode([x,y,width,height,cells,playing]));

List<int> measuredPages(int height, List<List<double>> lines) =>
    _process<List>(23, jsonEncode([height, lines])).cast<int>();

Map? storedRule((int, bool, String) request) =>
    _process<List>(14, jsonEncode([request.$1, request.$2, request.$3])).firstOrNull as Map?;

Map? storedReplacement((int, int) request) =>
    _process<Map?>(14, jsonEncode([request.$1, 'replacement', request.$2]));

Map? clipboardReplacement(String input) => _process<Map?>(18, jsonEncode(input));

Map? clipboardRule(String input) => _process<Map?>(16, jsonEncode(input));

List<Map> storedArticles((int, String, String) request) =>
    _process<List>(14, jsonEncode([request.$1, 'articles', request.$2, request.$3])).cast<Map>();

Map homeSources((int, String, String) request) =>
    _process<Map>(14, jsonEncode([request.$1, request.$2, request.$3]));

List<Map> storedRows((int, String) request) =>
    _process<List>(14, jsonEncode([request.$1, request.$2])).cast<Map>();

Map<String, Object> ruleMove(Map snapshot, List<Map> rows, int from, int to) {
  final result = _process<List>(15, jsonEncode([
    [for (final row in rows) row['order']], from, to, snapshot['direction'],
    snapshot['books'], snapshot['picker'], snapshot['filtered'],
  ]));
  final changes = result[1] as List;
  return {
    'revision': snapshot['revision'], 'direction': snapshot['direction'], 'renumber': result[0],
    'orders': <String, int>{
      for (var i = 0; i < changes.length; i += 2) rows[changes[i]]['id']: changes[i + 1],
    },
  };
}

Object? ruleData(String input) => _process<Object?>(13, jsonEncode(input));

Map<String, dynamic> recordPage((int, int, String) request) =>
    _process(14, jsonEncode([request.$1, request.$2, request.$3]));
List<dynamic> shelfRows((int, Map) request) {
  final (store, state) = request;
  final now = DateTime.now();
  return _process(14, jsonEncode([store, {
    for (final key in ['group', 'sort', 'folders', 'showTime', 'showUnread']) key: state[key],
    'now': now.millisecondsSinceEpoch, 'today': [now.year, now.month, now.day],
  }]));
}

List<dynamic> bookmarkSections(int store, {bool showTitle = true}) =>
    _process(14, jsonEncode([store, showTitle ? 'bookmarks' : 'bookmarksNoTitle']));
String bookmarkMarkdown(String json) => _process(2, json);
String bookMarkdown(String name, String author, List rows) => _process(5, jsonEncode([name, author, rows]));
Map<String, dynamic> favoriteGroups(int store) => _process(14, jsonEncode([store, 'favorites']));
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

@Native<Int32 Function(Float, Float, Float, Float, Float, Bool)>(symbol: 'funread_manga_tap', isLeaf: true)
external int mangaTap(double x, double y, double width, double height, double density, bool disabled);

String progressFile(Map book) => _process<String>(31,jsonEncode([book['name'],book['author']]));
List<Map> davEntries(String xml) => _process<List>(12,xml).cast<Map>();

class ScriptRequest implements Exception {
  ScriptRequest(this.address);
  final String address;
  @override
  String toString()=>'此规则需要额外的网络请求';
}

class ScriptDictionary implements Exception {
  const ScriptDictionary(this.mode);
  final int mode;
}

dynamic sourceScript(String code, Map variables, {
  String library = '',
  bool url = false,
  int page = 1,
  Map replies = const {},
  void Function(Map<String, String?>)? onPut,
  void Function(Map<String, String?>)? onBookPut,
  void Function(bool)? onReverseToc,
  Object? Function(List)? query,
  List<String>? logs,
}) {
  final queries = <String, String>{};
  var remaining = 8 << 20;
  final elapsed = Stopwatch()..start();
  late List result;
  while (true) {
    result = _process<List>(29,jsonEncode({
      'script':code,'variables':variables,'library':library,'url':url,'page':page,'replies':replies,
      if (queries.isNotEmpty) 'queries': queries,
      if (logs != null && logs.length < 64) 'debug': true,
    }));
    if (result.length != 2 || result.first != 'query') break;
    final String key = result.last;
    if (query == null || queries.containsKey(key) || queries.length >= 32 || elapsed.elapsedMilliseconds > 3000) {
      throw const FormatException('书源脚本本地查询不可用或超出限制');
    }
    final args = jsonDecode(key);
    if (args is! List) throw const FormatException('无效的书源查询');
    final value = jsonEncode(query(args));
    remaining -= utf8.encode(key).length + utf8.encode(value).length;
    if (remaining < 0) throw const FormatException('书源脚本本地查询过大');
    queries[key] = value;
  }
  if (result case ['log', List lines, List output]) {
    if (logs != null) logs.addAll(lines.cast<String>().take(64 - logs.length));
    result = output;
  }
  if (result case ['dictionary', 's2t' || 't2s']) throw ScriptDictionary(result.last == 's2t' ? 2 : 1);
  if(result.length==2 && result.first=='ajax')throw ScriptRequest(result.last);
  if (result.length >= 3 && result.length <= 5 && result.first == 'variables') {
    onPut?.call(Map<String, String?>.from(result[2]));
    if (result.length >= 4) onBookPut?.call(Map<String, String?>.from(result[3]));
    if (result.length == 5) onReverseToc?.call(result[4]);
    return result[1];
  }
  if(result.isEmpty) throw const FormatException('书源脚本执行失败或超出限制');
  return result.single;
}

List<String> ruleParts(String text,int mode)=>_process<List>(38,jsonEncode([text,mode])).cast<String>();
List<int> scriptParts(String text) => _process<List>(30,jsonEncode(text)).cast<int>();

List<int> audioSequence(int mode, int index, int count, int draw) =>
    _process<List>(28,jsonEncode([mode,index,count,draw])).cast<int>();

List<String> utterances(String text) => _process<List>(27,jsonEncode(text)).cast<String>();

@Native<Int32 Function(Int32, Bool)>(symbol: 'funread_reader_target', isLeaf: true)
external int readerTarget(int kind, bool manga);

@Native<Int32 Function(Int32, Int32)>(symbol: 'funread_manga_toggle', isLeaf: true)
external int mangaToggle(int flags, int option);

List<int> mangaPreload(int current, int previous, List<List<int>> ranges, int limit) =>
    _process<List>(47, jsonEncode([current, previous, ranges, limit])).cast<int>();

List mangaChapter(List<String> links, bool volume, bool hide, int position) =>
    _process<List>(26, jsonEncode([links, volume, hide, position]));

Map mangaPresentation(Map state) => _process<Map>(21, jsonEncode([
  state['flags'], state['visible'], state['menu'], state['loading'], state['speed'], state['threshold'],
]));

@Native<Float Function(Float, Int32, Int32, Float)>(symbol: 'funread_manga_pan', isLeaf: true)
external double mangaPan(double scale, int half, int initialHalf, double offset);

String mangaFooterText(List<bool> hidden, List<String> labels, List<int> numbers) =>
    String.fromCharCodes(_process<List>(19, jsonEncode([
      hidden, [for (final text in labels) text.codeUnits], numbers,
    ])).cast<int>());

List<double> mangaMatrix(List<int> rgba) => _process<List>(20, jsonEncode(rgba)).cast<double>();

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

@Native<Void Function(Int32, Int32, Bool, Bool, Int32, Int32, Pointer<Float>)>(
    symbol: 'funread_turn_frame', isLeaf: true)
external void _turnFrame(int width, int height, bool forward, bool simulation, int speed,
    int drag, Pointer<Float> data);

Map turnFrame(Map request, [List? movement]) {
  if (request.isEmpty || request['reveal'] == true) return request;
  final speed = request['speed'] as int;
  final drag = movement ?? request['drag'] as List?;
  final simulation = request['mode'] == 2;
  final point = Float32List(8);
  point[0] = request['press'][0];
  point[1] = request['press'][1];
  if (drag != null) {
    for (var i = 0; i < 4; i++) {
      point[i + 2] = drag[i + 1];
    }
  }
  _turnFrame(request['width'], request['height'], request['forward'], simulation, speed,
      drag?[0] ?? 0, point.address);
  return {
    'width': request['width'], 'forward': request['forward'],
    if (simulation) ...{
      'corner': [point[0], point[1]], 'x': point[3], 'y': point[4],
    } else ...{
      'offset': point[3] - point[2], 'cover': request['mode'] == 0,
    },
    if (speed > 0) 'release': [request['id'], point[7].toInt(), point[3].toInt(),
      point[4].toInt(), point[5].toInt(), point[6].toInt(), point[2]],
  };
}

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

@Native<Int32 Function(Bool, Bool, Bool, Bool, Bool, Bool, Bool, Bool, Bool, Bool)>(
  symbol: 'funread_line_style', isLeaf: true)
external int readerLineStyle(bool optimize, bool overflow, bool textOnly, bool message, bool spacing,
    bool reading, bool hits, bool ink, bool underline, bool image);

@Native<Bool Function(Float, Float, Int32)>(symbol: 'funread_page_drag', isLeaf: true)
external bool pageDrag(double x, double y, int threshold);

@Native<Int32 Function(Float, Int32)>(symbol: 'funread_fling_pixels', isLeaf: true)
external int flingPixels(double time, int distance);

@Native<Int32 Function(Bool, Int32, Int32, Int32)>(symbol: 'funread_selection_anchor', isLeaf: true)
external int selectionAnchor(bool expanded, int top, int bottom, int end);

@Native<Size Function(Pointer<Int32>, Pointer<Float>, Size, Float, Float, Size, Pointer<Int32>)>(
  symbol: 'funread_zh_lines', isLeaf: true)
external int _chineseLines(Pointer<Int32> words, Pointer<Float> advances, int count, double width,
    double chinese, int indent, Pointer<Int32> output);

List<({int end, double width})> chineseLines(
  Int32List words, Float32List advances, int count, double width, double chinese, int indent,
) {
  if (count <= 0 || count > words.length || count > advances.length || indent < 0 || indent > count) {
    throw const FormatException('分行数据无效');
  }
  final output = Int32List((count + 1) * 2);
  final rows = _chineseLines(words.address, advances.address, count, width, chinese, indent, output.address);
  if (rows == 0) throw const FormatException('分行宽度无效');
  final widths = Float32List.view(output.buffer);
  return [
    for (var i = 0; i < rows * 2; i += 2)
      (end: output[i], width: widths[i + 1]),
  ];
}

@Native<Bool Function(Pointer<Int32>, Size, Pointer<Int32>, Float, Float, Float, Bool, Int32)>(
  symbol: 'funread_page_hit', isLeaf: true)
external bool _pageHit(Pointer<Int32> data, int count, Pointer<Int32> result,
    double x, double y, double offset, bool drag, int half);

bool pageHit(Int32List data, Int32List result, double x, double y, double offset, bool drag, int half) {
  if (data.length < 3 || result.length != 4) return false;
  return _pageHit(data.address, data.length, result.address, x, y, offset, drag, half);
}

@Native<Bool Function(Pointer<Int32>, Size, Pointer<Int32>, Float, Float)>(
  symbol: 'funread_drag_cursor', isLeaf: true)
external bool _dragCursor(Pointer<Int32> rows, int count, Pointer<Int32> range, double x, double y);

bool dragCursor(Int32List rows, Int32List range, double x, double y) {
  if (rows.length < 3 || range.length != 7) return false;
  return _dragCursor(rows.address, rows.length, range.address, x, y);
}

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

List releaseAssets(List assets)=>_process<List>(6,jsonEncode([false,assets]));
bool newerRelease(String remote, String local) => _process<bool>(45, jsonEncode([remote, local]));
Future<Uint8List> diagnosticArchive(String events, String crashes) =>
    Isolate.run(() => base64Decode(_process<String>(46, jsonEncode([events, crashes]))));
Future<Uint8List> sharedJsonArchive(Uint8List data, {String? name}) => Isolate.run(() {
  if (data.length > 8 << 20) throw const FormatException('压缩分享文件超过 8 MB');
  try {
    return base64Decode(_process<String>(48, jsonEncode([name, base64Encode(data)])));
  } on FormatException {
    throw const FormatException('压缩分享仅支持单个不超过 8 MB 的 JSON 文件');
  }
});
List svgPixels(Uint8List data)=>_process<List>(37,jsonEncode(base64Encode(data)));

Uint8List qrPixels(String text, {bool source = false}) =>
    base64Decode(_process<String>(34, jsonEncode(source ? {'source': text} : text)));

String importRoute(Uri uri) => _process<String>(41, jsonEncode([uri.path, uri.host]));
Future<Map> readerPackage(Uint8List data) =>
    Isolate.run(() => _process<Map>(42, jsonEncode(base64Encode(data))));

Future<Uint8List> exportReaderPackage(Map config, Map<String, Uint8List> assets) => Isolate.run(() {
  if (assets.values.fold<int>(0, (n, data) => n + data.length) > 32 << 20) {
    throw const FormatException('排版包的图片和字体合计不能超过 32 MB');
  }
  return base64Decode(_process<String>(44, jsonEncode([
    config, assets.map((key, value) => MapEntry(key, base64Encode(value))),
  ])));
});

String importKind(List<String> keys) => _process<String>(33, jsonEncode(keys));

List<Map> _replacementImport(Object data) {
  try {
    return _process<List>(51, jsonEncode(data)).cast<Map>();
  } on FormatException {
    throw const FormatException('替换规则格式无效');
  }
}

Map replacementImportRow(Map row) => _replacementImport(row).single;
Future<List<Map>> replacementImportRows(Object data) => Isolate.run(() => _replacementImport(data));

Map normalizeBookSource(Map row) {
  if (!row.containsKey('bookSourceUrl') || !row.containsKey('ruleSearchUrl') && !row.containsKey('ruleFindUrl')) {
    return row;
  }
  try {
    return _process<Map>(50, jsonEncode(row));
  } on FormatException {
    throw const FormatException('旧书源格式无效');
  }
}

// Only call on a worker isolate. Rust waits for both listener threads to exit.
bool stopWebListeners(String token) => _process<bool>(32, jsonEncode([token, 'stop', null]));

Future<dynamic> webService(String token, String command, [Object? payload]) => Isolate.run(() {
  final response = _process<Object?>(32, jsonEncode([token, command, payload]));
  if (response is Map) throw FormatException(response['error']);
  return response;
});
