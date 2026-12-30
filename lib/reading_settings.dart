import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'file_manager.dart';
import 'font_files.dart';
import 'fonts.dart';
import 'number_picker.dart';
import 'page_keys.dart';
import 'library_backup.dart' show androidBackupSettings, readingPreset;
import 'source_reader.dart' show sourceImage, sourceUri;
import 'reader_background.dart';
import 'read_style.dart';
import 'reader_choice.dart';
import 'reader_color.dart';
import 'reader_layout.dart';
import 'reader_theme.dart';

const tapLabels = [
  '无操作',
  '菜单',
  '下一页',
  '上一页',
  '下一章',
  '上一章',
  '添加书签',
  '自动翻页',
  '阅读设置',
  '放大',
  '缩小',
  '目录',
  '点击区域',
  '朗读引擎',
  '朗读',
  '', // Runtime resume action, never stored.
  '上一段',
  '下一段',
  '编辑正文',
  '切换净化',
  '搜索正文',
  '同步阅读进度',
];
List<String> localizedTaps(BuildContext context) {
  const keys = [
    'non_action', 'menu', 'next_page', 'prev_page', 'next_chapter', 'previous_chapter', 'bookmark_add',
    'auto_next_page', 'read_config', '', '', 'chapter_list', 'click_regional_config', 'speak_engine',
    'read_aloud', '', 'read_aloud_prev_paragraph', 'read_aloud_next_paragraph', 'edit_content',
    'menu_replace_rule', 'search', 'sync_book_progress_t',
  ];
  assert(keys.length == tapLabels.length);
  return [for (final (i, key) in keys.indexed) context.label(key, tapLabels[i])];
}

const paperImages = [
  '午后沙滩.jpg', '宁静夜色.jpg', '山水墨影.jpg', '山水画.jpg', '护眼漫绿.jpg',
  '新羊皮纸.jpg', '明媚倾城.jpg', '深宫魅影.jpg', '清新时光.jpg', '羊皮纸1.jpg',
  '羊皮纸2.jpg', '羊皮纸3.jpg', '羊皮纸4.jpg', '边彩画布.jpg',
];

const maxPaperSlots = 200;
const defaultPapers = [
  {'name': '纸张', 'background': 0xfff4ecd7, 'color': 0xff31291d},
  {'name': '浅绿', 'background': 0xffdcecdc, 'color': 0xff1c3623},
  {'name': '白色', 'background': 0xffffffff, 'color': 0xff212121},
  {'name': '夜间', 'background': 0xff171a21, 'color': 0xffbec5d0},
];

double? readerScreenBrightness(Map style, bool dark) {
  if (style['brightnessAuto'] != false || style['showBrightnessView'] == false) return null;
  final int value = style[dark ? 'nightBrightness' : 'brightness'] ?? 100;
  return value.clamp(1, 255) / 255;
}

const readerDirections = <String, List<DeviceOrientation>>{
  '0': [],
  '1': [DeviceOrientation.portraitUp],
  '2': [DeviceOrientation.landscapeLeft],
  '3': DeviceOrientation.values,
  '4': [DeviceOrientation.portraitDown],
};
const screenTimeouts = {'0': '默认', '60': '1分钟', '300': '5分钟', '600': '10分钟', '-1': '常亮'};
const _doublePageModes = {'0': '全局单页', '1': '全局双页', '2': '横屏双页', '3': '平板/横屏双页'};
const androidAnimations = [5, 2, 3, 4, 0];
List<String> animationNames(BuildContext context) => [
  context.label('page_anim_cover', '覆盖'), context.label('page_anim_slide', '滑动'),
  context.label('page_anim_simulation', '仿真'), context.label('page_anim_scroll', '滚动'),
  context.label('page_anim_none', '无动画'),
];

double letterSpacingEm(Map style, num size) =>
    (style['letterSpacing'] as num?)?.toDouble() ?? (style['letters'] ?? 0) / (10 * size);

// The panel edits the active animation. Swap back before saving the shared preferences.
Map readerAnimations(Map style, bool ink) => ink ? {
  ...style,
  'animation': style['inkAnimation'] ?? 0,
  'inkAnimation': style['animation'] ?? 0,
} : style;

String? speechChoice(Object? value) {
  if (value is! String || value.length > 2048) return null;
  if (RegExp(r'^-?[0-9]+$').hasMatch(value) && int.tryParse(value) != null) return value;
  try {
    final row = jsonDecode(value);
    if (row is! Map || row['value'] is! String || !RegExp(r'^[A-Za-z0-9_.]{0,255}$').hasMatch(row['value'])) return null;
    return jsonEncode({'title': row['title'] is String ? row['title'] : '', 'value': row['value']});
  } on FormatException {
    return null;
  }
}

const paddingParts = {'padding': '正文', 'headerPadding': '页眉', 'footerPadding': '页脚'};
const paddingSides = {'Left': '左', 'Top': '上', 'Right': '右', 'Bottom': '下'};
final paddingKeys = [
  for (final part in paddingParts.keys)
    for (final side in paddingSides.keys) '$part$side',
];

int readingInset(Map style, String part, String side) {
  final horizontal = side == 'Left' || side == 'Right';
  final value = style['$part$side'];
  if (value is int) return value;
  if (part == 'padding') {
    return horizontal ? style['padding'] ?? 20 : (style['vertical'] ?? 38) - 32;
  }
  return horizontal ? 16 : part == 'headerPadding' ? 0 : 6;
}

const tipSlots = {
  'tipHeaderLeft': 2, 'tipHeaderMiddle': 0, 'tipHeaderRight': 3,
  'tipFooterLeft': 1, 'tipFooterMiddle': 0, 'tipFooterRight': 6,
};
const tipLabels = ['无', '标题', '时间', '电量', '页数', '进度(%)', '页数及进度', '书名',
  '时间及电量', '时间及电量%', '电量%', '进度(xx/yyy)'];

final _layoutFields = {
  'bgAlpha', 'size', 'weight', 'font', 'fontName', 'fontSlot', 'indent', 'lines', 'paragraphSpacing', 'letters', 'letterSpacing',
  'padding', 'vertical', 'tips', 'headerMode', 'footerMode', 'titleMode', 'titleSize', 'titleTopSpacing',
  'titleBottomSpacing', 'animation', 'inkAnimation', 'showHeaderLine', 'showFooterLine', 'underline',
  'tipColor', 'tipDividerColor', ...paddingKeys, ...tipSlots.keys,
};

Map pageLayout(Map values) => {
  ...readingSettings({for (final key in _layoutFields) key: values[key]}),
  if (values['size'] case final int size when size >= 5 && size <= 50) 'size': size,
};

// Earlier Flutter builds stored Android's day and night colors in consecutive slots.
List<(int, int)> paperPairs(List styles) {
  final pairs = <(int, int)>[];
  for (var i = 0; i < styles.length; i++) {
    final day = i;
    if (i + 1 < styles.length && styles[i + 1]['name'] == "${styles[i]['name']}夜") i++;
    pairs.add((day, i));
  }
  return pairs;
}

Map readingSettings(Map data) {
  final taps = data['taps'];
  final styles = data['styles'];
  return {
    for (final entry in const {
      'bgAlpha': (0, 100),
      'brightness': (0, 255),
      'nightBrightness': (0, 255),
      'weight': (0, 2),
      'converter': (0, 2),
      'font': (0, 3),
      'systemFont': (0, 2),
      'indent': (0, 4),
      'lines': (0, 25),
      'paragraphSpacing': (0, 20),
      'letters': (-5, 40),
      'padding': (0, 48),
      'vertical': (32, 72),
      'tips': (0, 2),
      'headerMode': (0, 2),
      'footerMode': (0, 1),
      'titleMode': (0, 2),
      'titleSize': (0, 10),
      'titleTopSpacing': (0, 100),
      'titleBottomSpacing': (0, 100),
      'animation': (0, 5),
      'inkAnimation': (0, 5),
      'pageTouchSlop': (0, 9999),
      'contentSelectSpeakMod': (0, 1),
      'preDownloadNum': (0, 9999),
      'seconds': (1, 300),
      'ttsSpeechRate': (0, 45),
      'ttsTimer': (0, 180),
      'day': (0, maxPaperSlots - 1),
      'night': (0, maxPaperSlots - 1),
    }.entries)
      if (data[entry.key] case final int n when n >= entry.value.$1 && n <= entry.value.$2) entry.key: n,
    if (data['fontName'] case final String name when data['font'] == 3 && name.length <= 255 && isFontName(name))
      'fontName': name,
    if (data['fontSlot'] case final int slot when data['font'] == 3 && slot >= 0 && slot <= maxPaperSlots + 2)
      'fontSlot': slot,
    if (data['letterSpacing'] case final num spacing when spacing.abs() <= 1) 'letterSpacing': spacing,
    for (final key in ['tipColor', 'tipDividerColor'])
      if (data[key] case final int color when color >= -0x80000000 && color <= 0xffffffff) key: color.toSigned(32),
    for (final key in paddingKeys)
      if (data[key] case final int n when n >= 0 && n <= (key == 'paddingTop' ? 200 : 100)) key: n,
    for (final key in tipSlots.keys)
      if (data[key] case final int n when n >= 0 && n < tipLabels.length) key: n,
    if (speechChoice(data['ttsEngine']) case final String engine) 'ttsEngine': engine,
    for (final key in ['prevKeyCodes', 'nextKeyCodes'])
      if (data[key] is String) key: pageKeyCodes(data[key]).join(','),
    if (readerDirections.containsKey(data['screenOrientation'])) 'screenOrientation': data['screenOrientation'],
    if (screenTimeouts.containsKey(data['keepLight'])) 'keepLight': data['keepLight'],
    if (_doublePageModes.containsKey(data['doubleHorizontalPage']))
      'doubleHorizontalPage': data['doubleHorizontalPage'],
    if (['page', 'chapter'].contains(data['progressBarBehavior']))
      'progressBarBehavior': data['progressBarBehavior'],
    for (final key in [
      'brightnessAuto', 'showBrightnessView', 'brightnessVwPos', 'hideStatusBar', 'hideNavigationBar',
      'readBodyToLh', 'paddingDisplayCutouts', 'selectText', 'tocUiUseReplace', 'tocCountWords',
      'volume', 'volumeKeyPageOnPlay', 'keyPageOnLongPress', 'mouseWheelPage', 'readUrlInBrowser', 'autoChangeSource',
      'disableReturnKey', 'showReadTitleAddition', 'readBarStyleFollowPage',
      'noAnimScrollPage', 'previewImageByClick', 'optimizeRender', 'expandTextMenu', 'useZhLayout',
      'showHeaderLine', 'showFooterLine', 'justify', 'bottomJustify', 'underline', 'share', 'shareLayout',
      'ttsFollowSys', 'readAloudByPage', 'mediaButtonPerNext', 'streamReadAloudAudio', 'systemMediaControlCompatibilityChange',
    ])
      if (data[key] is bool) key: data[key],
    if (taps is List && taps.length == 9 && taps.contains(0) && taps.every((n) => n is int && n >= -1 && n != 14 && n < tapLabels.length - 1))
      'taps': List<int>.from(taps),
    if (data['sharedLayout'] case final Map layout) 'sharedLayout': pageLayout(layout),
    if (styles is List &&
        styles.length <= maxPaperSlots &&
        styles.isNotEmpty &&
        styles.every(
          (s) =>
              s is Map &&
              s['name'] is String &&
              s['name'].length <= 65 &&
              s['color'] is int &&
              s['background'] is int,
        ))
      'styles': [
        for (final s in styles)
          {
            'name': s['name'],
            'color': s['color'] | 0xff000000,
            'background': s['background'] | 0xff000000,
            if (s['darkStatusIcon'] is bool) 'darkStatusIcon': s['darkStatusIcon'],
            if (s['image'] == 'custom' && s['slot'] is int && s['slot'] >= 0 && s['slot'] < maxPaperSlots)
              'slot': s['slot'],
            if (s['layout'] case final Map layout) 'layout': pageLayout(layout),
            if (s['image'] == 'custom' || paperImages.contains(s['image'])) 'image': s['image'],
          },
      ],
  };
}

int _paperIndex(Map style, bool dark) {
  final int index =
      style[dark && style['share'] != true ? 'night' : 'day'] ?? (dark && style['share'] != true ? 3 : 0);
  return index < (style['styles'] ?? defaultPapers).length ? index : 0;
}

Map readingPaper(Map style, bool dark) => (style['styles'] ?? defaultPapers)[_paperIndex(style, dark)];

// Keep image files attached to their style when an earlier style is removed.
int paperSlot(List styles, int index) {
  if (styles[index]['image'] == 'custom') return styles[index]['slot'] ?? index;
  final used = <int>{
    for (final (i, style) in styles.indexed)
      if (style['image'] == 'custom') style['slot'] ?? i,
  };
  if (!used.contains(index)) return index;
  var slot = 0;
  while (used.contains(slot)) {
    slot++;
  }
  return slot;
}

// ContentProcessor trims only ASCII controls, spaces and the ideographic space
// at this stage. Dart's trim() would also strip non-breaking spaces.
String chapterParagraphs(String text, String indent, {List<List<int>>? trimmed, List<List<int>>? indents}) {
  bool space(int unit) => unit <= 0x20 || unit == 0x3000;
  final result = StringBuffer();
  var input = 0, compact = 0, removed = 0;
  while (input < text.length) {
    final newline = text.indexOf('\n', input);
    final limit = newline < 0 ? text.length : newline;
    var start = input, end = limit;
    while (start < end && space(text.codeUnitAt(start))) {
      start++;
    }
    while (end > start && space(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (start < end) {
      if (result.isNotEmpty) {
        result.write('\n');
        compact++;
      }
      // Track removed whitespace separately from inserted indentation. Images
      // and bookmarks use the input position, the editor tracks only inserts.
      if (start - compact != removed) {
        trimmed?.add([start, compact]);
        removed = start - compact;
      }
      if (indent.isNotEmpty) {
        result.write(indent);
        indents?.add([compact, result.length]);
      }
      result.write(text.substring(start, end));
      compact += end - start;
    }
    input = limit + 1;
  }
  if (text.length - compact != removed) trimmed?.add([text.length, compact]);
  return result.toString();
}

class ReadingText {
  ReadingText(this.text, this.conversion, this.indents, {
    this.hidden = 0, this.spaces = const [], this.trimmed = const [], this.images = const [],
  });
  final String text;
  final List conversion, indents;
  final List<List<int>> spaces, trimmed, images;
  final int hidden;
  static Future<ReadingText> create(String text, Map style, {int hidden = 0}) async {
    text = text.substring(hidden);
    final int mode = style['converter'] ?? 0, indent = style['indent'] ?? 0;
    if (mode == 0 && indent == 0) return ReadingText(text, [], [], hidden: hidden);
    final data = await renderChapter(text, mode, indent);
    return ReadingText(data[0], data[1], data[2], hidden: hidden);
  }

  // The body was converted before replacement. A hidden duplicate heading is
  // kept in its original coordinates until a search or the user reveals it.
  static Future<ReadingText> fromChapter(FilteredChapter chapter, Map style, {
    bool reveal = false, bool format = true,
  }) async {
    final hidden = reveal ? 0 : chapter.titleOffset ?? 0;
    var text = chapter.text.substring(hidden);
    var conversion = chapter.conversion;
    if (chapter.prefix > 0 && hidden == 0) {
      final title = await create(text.substring(0, chapter.prefix), {'converter': style['converter']});
      text = title.text + text.substring(chapter.prefix);
      conversion = [
        ...title.conversion,
        for (final change in conversion) [chapter.prefix + change[0], title.text.length + change[1]],
      ];
    }
    final spaces = <List<int>>[];
    if (chapter.onlineSpaces) text = normalizeOnlineSpaces(text, offsets: spaces);
    if (!format) return ReadingText(text, conversion, const [], hidden: hidden, spaces: spaces);
    final trimmed = <List<int>>[], indents = <List<int>>[];
    final indent = '　' * (style['indent'] as int? ?? 0).clamp(0, 4);
    final display = chapterParagraphs(text, indent, trimmed: trimmed, indents: indents);
    return ReadingText(display, conversion, indents, hidden: hidden, spaces: spaces, trimmed: trimmed);
  }

  // Each change records the two UTF-16 offsets immediately after it.
  static int _map(int pos, List changes, int from) {
    int start = 0, end = changes.length;
    while (start < end) {
      final mid = (start + end) ~/ 2;
      if (changes[mid][from] <= pos) {
        start = mid + 1;
      } else {
        end = mid;
      }
    }
    final delta = start == 0 ? 0 : (changes[start - 1][1 - from] - changes[start - 1][from]) as int;
    return start == changes.length ? pos + delta : (pos + delta).clamp(0, changes[start][1 - from] as int);
  }

  // Reserve one UTF-16 unit per WidgetSpan without changing the text stored in the library.
  ReadingText withImages(List<int> anchors) {
    if (anchors.isEmpty) return this;
    final changes = <List<int>>[];
    final body = StringBuffer();
    var start = 0;
    for (final anchor in anchors) {
      final at = rendered(anchor).clamp(start, text.length);
      body.write(text.substring(start, at));
      body.write('\ufffc');
      changes.add([at, body.length]);
      start = at;
    }
    body.write(text.substring(start));
    return ReadingText(body.toString(), conversion, indents, hidden: hidden, spaces: spaces, trimmed: trimmed, images: changes);
  }

  int original(int pos) {
    final compact = _map(_map(pos, images, 1), indents, 1);
    final raw = _map(_map(compact, trimmed, 1), spaces, 1);
    return hidden + _map(raw, conversion, 1);
  }

  int rendered(int pos) {
    if (pos < hidden) return 0;
    final raw = _map(_map(pos - hidden, conversion, 0), spaces, 0);
    final compact = _map(raw, trimmed, 0);
    return _map(_map(compact, indents, 0), images, 0);
  }
}

ImageProvider readingBackground(String root, Map style, bool dark) {
  final paper = readingPaper(style, dark);
  final image = paper['image'];
  if (image == 'custom') {
    final key = 'paper-${paper['slot'] ?? _paperIndex(style, dark)}';
    if (style[key] case final Uint8List data) return MemoryImage(data);
    return FileImage(File('$root/$key'));
  }
  return AssetImage('assets/bg/$image');
}

Future<void> savePaper(String root, int index, XFile selected) =>
    saveArtwork(File('$root/paper-$index'), selected);

Future<void> checkArtwork(Uint8List bytes) async {
  if (bytes.length > 20 << 20) throw const FormatException('背景图片不能超过 20 MB');
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width * descriptor.height > 16000000) throw const FormatException('背景图片不能超过 1600 万像素');
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  final image = await decodeImageFromList(bytes);
  image.dispose();
}

Future<void> saveArtwork(File target, XFile selected) async {
  if (await selected.length() > 20 << 20) throw const FormatException('背景图片不能超过 20 MB');
  final temp = File('${target.path}.tmp');
  try {
    await selected.saveTo(temp.path);
    await checkArtwork(await temp.readAsBytes());
    await temp.rename(target.path);
    await FileImage(target).evict();
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

int systemTypeface(Map style) => style['font'] == 3 ? style['systemFont'] ?? 0 : style['font'] ?? style['systemFont'] ?? 0;

Iterable<Map> customFontLayouts(Map style) sync* {
  for (final layout in [style, style['sharedLayout'], for (final paper in style['styles'] ?? const []) paper['layout']]) {
    if (layout is Map && layout['font'] == 3) yield layout;
  }
}

int freeFontSlot(Map style) {
  final used = customFontLayouts(style).map((layout) => layout['fontSlot']).toSet();
  // A day layout per paper, the active layout and the shared layout can all differ.
  return Iterable<int>.generate(maxPaperSlots + 3).firstWhere((slot) => !used.contains(slot));
}

String fontKey(Map layout) {
  final slot = layout['fontSlot'];
  if (slot == null) return 'reader-font';
  if (slot is! int || slot < 0 || slot > maxPaperSlots + 2) throw const FormatException('无效的字体编号');
  return 'reader-font-$slot';
}

const systemFamilies = <String?>[null, 'serif', 'monospace'];
final _loadedFonts = <String, String>{};

Future<void> saveReaderFont(String root, Map layout, XFile file, {String? family}) async {
  final key = fontKey(layout);
  if (await file.length() > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
  final bytes = await file.readAsBytes();
  checkFont(bytes);
  final target = '$root/$key';
  final temp = File('$target.tmp');
  try {
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
  if (family == null) {
    _loadedFonts.remove(target);
  } else {
    _loadedFonts[target] = family;
  }
}

Future<String?> readingFont(String root, Map style) async {
  if (style['font'] != 3) return systemFamilies[systemTypeface(style)];
  final key = fontKey(style);
  if (style[key] case (XFile _, String family)) return family;
  final file = File('$root/$key');
  if (_loadedFonts[file.path] case final String family) return family;
  if (key == 'reader-font' && !await file.exists()) {
    final previous = File('${(await getApplicationSupportDirectory()).path}/reader-font');
    if (!await previous.exists()) return systemFamilies[systemTypeface(style)];
    await saveReaderFont(root, style, XFile(previous.path));
  }
  if (await file.length() > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
  return _loadedFonts[file.path] = await loadReaderFont(await file.readAsBytes());
}

class ReadingPanel extends StatefulWidget {
  const ReadingPanel({super.key, required this.style, required this.dark, required this.size, required this.appearance,
    required this.colors, required this.root, required this.preview, this.animation, this.ink = false});
  final Map colors;
  final String root;
  final ValueChanged<Map> preview;
  final int? animation;
  final bool appearance;
  final Map style;
  final bool dark, ink;
  final double size;
  @override
  State<ReadingPanel> createState() => _ReadingPanelState();
}

class _ReadingPanelState extends State<ReadingPanel> {
  late final Map _draft = {...widget.style, 'size': widget.size.toInt()};
  late final List<Map> _styles = List<Map>.of(_draft['styles'] ?? defaultPapers);
  String? _section;
  int? _animation;
  String? _notice;
  Timer? _clearNotice;

  @override
  void dispose() {
    _clearNotice?.cancel();
    super.dispose();
  }

  void _message(Object value) {
    _clearNotice?.cancel();
    setState(() => _notice = value is FormatException ? value.message : '$value');
    _clearNotice = Timer(const Duration(seconds: 3), () => setState(() => _notice = null));
  }

  @override
  void initState() {
    super.initState();
    _animation = widget.animation;
  }

  void _change(VoidCallback update) {
    setState(update);
    widget.preview(_draft);
  }

  void _applyLayout(Map next) {
    final system = systemTypeface(_draft);
    _draft.removeWhere((key, _) => _layoutFields.contains(key));
    _draft.addAll(readerAnimations(next, widget.ink));
    _draft['systemFont'] = system;
    if (_draft['font'] != 3) _draft['font'] = system;
  }

  void _applyFont(XFile file, String family) {
    final slot = freeFontSlot(_draft);
    _draft['systemFont'] = systemTypeface(_draft);
    _draft['font'] = 3;
    _draft['fontSlot'] = slot;
    _draft[fontKey(_draft)] = (file, family);
    _draft.remove('fontName');
    if (isFontName(file.name)) _draft['fontName'] = file.name;
  }

  void _selectLayout({(int, int)? pair, bool? share}) {
    // Only the active layout swaps its animation for an e-ink display.
    final current = pageLayout(readerAnimations(_draft, widget.ink));
    final int day = _paperIndex(_draft, false);
    if (_draft['shareLayout'] == true) {
      _draft['sharedLayout'] = current;
    } else {
      _styles[day] = {..._styles[day], 'layout': current};
    }
    if (pair != null) {
      _draft['day'] = pair.$1;
      _draft['night'] = pair.$2;
      _draft.remove('share');
    }
    if (share != null) {
      _draft['shareLayout'] = share;
      if (share && _draft['sharedLayout'] == null) {
        final pairs = paperPairs(_styles);
        _draft['sharedLayout'] = pairs.length > 5 ? _styles[pairs[5].$1]['layout'] ?? current : current;
      }
    }
    _draft['styles'] = _styles;
    final Map? next = _draft['shareLayout'] == true ? _draft['sharedLayout'] : _styles[_day]['layout'];
    if (next != null) {
      _applyLayout(next);
      _draft['size'] ??= current['size'];
    }
  }

  void _close() {
    Navigator.pop(context, _draft);
  }

  Future<void> _pageKeys() async {
    final keys = await readerDialog<Map>(
      context: context,
      builder: (dialog) => Dialog(
        shape: const RoundedRectangleBorder(),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        constraints: BoxConstraints.tightFor(width: MediaQuery.sizeOf(dialog).width * .9 - 32),
        child: PageKeysPanel(config: {
          ...widget.colors, 'background': widget.colors['dialog'] ?? widget.colors['background'],
          'button': widget.dark ? 0x634d4d4d : 0x63acacac,
          'prev': _draft['prevKeyCodes'] ?? '', 'next': _draft['nextKeyCodes'] ?? '',
          'labels': {
            'title': context.label('custom_page_key', '自定义翻页按键'),
            'prev': context.label('prev_page_key', '上一页按键'),
            'next': context.label('next_page_key', '下一页按键'),
            'help': context.label('page_key_set_help', '将焦点放到输入框按下物理按键会自动录入键值，多个按键会自动用英文逗号隔开。'),
            'reset': context.label('reset', '重置'), 'ok': context.label('ok', '确认'),
          },
        }, onSave: (values) => Navigator.pop(dialog, values)),
      ),
    );
    if (mounted && keys != null) _change(() => _draft.addAll(keys));
  }

  Future<void> _pageThreshold() async {
    final value = await showNumberPicker(context, widget.colors, {
      'title': context.label('page_touch_slop_dialog_title', '滑动翻页阈值（0 = 系统默认值）'),
      'min': 0, 'max': 9999, 'value': _draft['pageTouchSlop'] ?? 0, 'ink': widget.ink,
      'background': widget.colors['dialog'] ?? widget.colors['background'],
      'labels': {'cancel': context.label('cancel', '取消'), 'ok': context.label('ok', '确认')},
    });
    if (mounted && value is int) await _action('pageTouchSlop', value);
  }

  int get _day => _paperIndex(_draft, false);
  int get _night => _paperIndex(_draft, true);

  Future<Uint8List> _paperImage(int index) async {
    final key = 'paper-${paperSlot(_styles, index)}';
    return _draft[key] ?? await File('${widget.root}/$key').readAsBytes();
  }

  Future<String?> _input(String title, {String? name}) {
    var value = name ?? '';
    return readerDialog<String>(
      context: context,
      builder: (dialog) => readerAlert({
        ...widget.colors, 'background': widget.colors['dialog'] ?? widget.colors['background'],
      }, title, TextFormField(
        initialValue: value,
        inputFormatters: name == null ? null : [LengthLimitingTextInputFormatter(64)],
        keyboardType: name == null ? TextInputType.url : TextInputType.text,
        decoration: InputDecoration(hintText: name == null ? null : 'name', isDense: true,
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(widget.colors['accent'])))),
        onChanged: (text) => value = text,
      ), [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: () => Navigator.pop(dialog, value.trim()), child: Text(context.label('dialog_confirm', '确定'))),
      ], contentPadding: name == null ? const EdgeInsets.symmetric(horizontal: 20, vertical: 3) : null),
    );
  }

  void _keepImageSlots() {
    for (final (i, paper) in _styles.indexed) {
      if (paper['image'] == 'custom' && paper['slot'] == null) _styles[i] = {...paper, 'slot': i};
    }
  }

  void _removeStyle() {
    final pairs = paperPairs(_styles);
    if (pairs.length <= 5) throw const FormatException('数量已是最少,不能删除.');
    final index = pairs.indexWhere((pair) => pair.$1 == _day);
    final pair = pairs[index];
    _keepImageSlots();
    _selectLayout(pair: pairs[index == 0 ? 1 : index - 1]);
    _styles.removeRange(pair.$1, pair.$2 + 1);
    if (index == 0) {
      final first = paperPairs(_styles).first;
      _draft['day'] = first.$1;
      _draft['night'] = first.$2;
    }
    _close();
  }

  void _customImage(int index, Uint8List bytes) {
    final slot = paperSlot(_styles, index);
    _draft['paper-$slot'] = bytes;
    _styles[index] = {..._styles[index], 'image': 'custom', 'slot': slot};
  }

  Future<void> _replacePreset(Map config, [Map assets = const {}]) async {
    final preset = readingPreset(config, assets);
    final List papers = preset['styles'];
    final images = <int, Uint8List>{};
    for (final (i, field) in ['bgStr', 'bgStrNight'].indexed) {
      if (assets[field] case final String data) {
        final bytes = base64Decode(data);
        await checkArtwork(bytes);
        images[i] = bytes;
      }
    }
    if (!mounted) return;
    final font = assets['textFont'];
    (XFile, String)? selected;
    if (font != null) {
      final apply = await readerDialog<bool>(context: context, builder: (dialog) =>
        readerAlert(widget.colors, context.label('draw', '提醒'), const Text('排版包包含自选字体，请确认文件可信。'), [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
        ]));
      if (!mounted || apply != true) return;
      final bytes = base64Decode(font);
      selected = (XFile.fromData(bytes, path: '排版字体.ttf'), await loadReaderFont(bytes));
      if (!mounted) return;
    }
    _change(() {
      final day = _day;
      if (day == _night) {
        if (_styles.length >= maxPaperSlots) throw const FormatException('阅读主题已满');
        _keepImageSlots();
        _styles.insert(day + 1, papers.last);
        _draft['night'] = day + 1;
      }
      _styles[day] = papers.first;
      _styles[_night] = papers.last;
      for (final image in images.entries) {
        _customImage(image.key == 0 ? day : _night, image.value);
      }
      _applyLayout(pageLayout(preset));
      if (selected case (final file, final family)) _applyFont(file, family);
      if (_draft['shareLayout'] == true) _draft['sharedLayout'] = pageLayout(readerAnimations(_draft, widget.ink));
    });
  }

  Future<void> _importPreset() async {
    final mode = await fileActions(context, widget.colors, context.label('import_str', '导入'), [
      ...filePickerOptions(context), context.label('import_on_line', '网络导入'),
    ], picker: true);
    if (mode == null || !mounted) return;
    final Uint8List bytes;
    if (mode != 2) {
      final file = await pickLocalFile(context, widget.colors, const ['zip'], system: mode == 0);
      if (file == null || !mounted) return;
      if (!file.name.toLowerCase().endsWith('.zip')) throw const FormatException('请选择 ZIP 排版包');
      if (await file.length() > 36 << 20) throw const FormatException('排版包过大');
      bytes = await file.readAsBytes();
    } else {
      final url = await _input('输入地址');
      if (url == null || !mounted) return;
      bytes = await sourceImage(sourceUri(url).toString(), const {});
    }
    final package = await readerPackage(bytes);
    if (mounted) await _replacePreset(package['config'], package['assets']);
  }

  Future<void> _exportPreset() async {
    final save = await pickExportFolder(context, widget.colors, title: context.label('export_str', '导出'));
    if (save == null || !mounted) return;
    final Map config = androidBackupSettings({
      'fontSize': _draft['size'], 'readingStyle': {...readerAnimations(_draft, widget.ink), 'shareLayout': false},
    }, [{}])['readConfig'].first;
    if (config['name'].trim().isEmpty) config['name'] = 'readConfig';
    final assets = <String, Uint8List>{};
    for (final (key, index) in [('bgStr', _day), ('bgStrNight', _night)]) {
      if (_styles[index]['image'] == 'custom') assets[key] = await _paperImage(index);
    }
    if (_draft['font'] == 3) {
      final key = fontKey(_draft);
      final XFile font = _draft[key]?.$1 ?? XFile('${widget.root}/$key');
      if (await font.length() > 32 << 20) throw const FormatException('字体文件过大');
      assets['textFont'] = await font.readAsBytes();
    }
    final bytes = await exportReaderPackage(config, assets);
    if (!mounted) return;
    final name = config['name'].replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    await save('$name.zip', bytes, 'application/zip');
    if (mounted) {
      _message('导出成功, 文件名为 $name.zip');
    }
  }

  Future<void> _backgroundAction(String key, Object? value) async {
    final index = _paperIndex(_draft, widget.dark);
    final paper = _styles[index];
    try {
      switch (key) {
        case 'edit':
          final name = await _input(context.label('style_name', '样式名称：'), name: _styles[_day]['name']);
          if (name == null || !mounted) return;
          _change(() {
            _styles[_day] = {..._styles[_day], 'name': name};
            if (_night != _day) _styles[_night] = {..._styles[_night], 'name': '$name夜'};
          });
        case 'restore':
          final List defaults = jsonDecode(await rootBundle.loadString('android/app/src/main/assets/defaultData/readConfig.json'));
          if (!mounted) return;
          final selected = await readerChoice(context, '选择预设布局', [for (final d in defaults) d['name']], colors: widget.colors);
          if (mounted && selected != null) await _replacePreset(defaults[selected]);
        case 'delete':
          _removeStyle();
        case 'import':
          await _importPreset();
        case 'export':
          await _exportPreset();
        case 'alpha':
          _change(() => _draft['bgAlpha'] = value);
        case 'dark':
          _change(() => _styles[index] = {...paper, 'darkStatusIcon': value});
        case 'underline':
          _change(() => _draft[key] = value);
        case 'image':
          final file = await pickArtwork(context, widget.colors);
          if (file == null || !mounted) return;
          if (await file.length() > 20 << 20) throw const FormatException('背景图片不能超过 20 MB');
          final bytes = await file.readAsBytes();
          await checkArtwork(bytes);
          if (mounted) _change(() => _customImage(index, bytes));
        case 'background':
          _change(() => _styles[index] = {...paper, 'image': paperImages[value as int]}..remove('slot'));
        case 'textColor':
        case 'bgColor':
          final background = key == 'bgColor';
          final field = background ? 'background' : 'color';
          final initial = background && paper['image'] != null ? 0xff015a86 : paper[field];
          final color = await pickReaderColor(context, widget.colors, initial, custom: true);
          if (color == null || !mounted) return;
          _change(() {
            final updated = {...paper, field: color};
            if (background) updated.removeWhere((key, _) => key == 'image' || key == 'slot');
            _styles[index] = updated;
          });
      }
    } catch (error) {
      if (mounted) {
        _message(switch (key) {
          'import' => '导入失败，请检查排版包及文件来源',
          'export' => '导出失败，请检查目录权限和同名文件',
          _ => error,
        });
      }
    }
  }

  Widget _background() {
    final paper = readingPaper(_draft, widget.dark);
    return ReaderBackgroundControls(
      config: {
        ...widget.colors,
        'name': _styles[_day]['name'],
        'dark': paper['darkStatusIcon'] ?? !widget.dark,
        'underline': _draft['underline'] == true,
        'alpha': _draft['bgAlpha'] ?? 100,
        'images': [for (final name in paperImages) name.split('.').first],
        'labels': {
          'name': context.label('style_name', '样式名称：'), 'edit': context.label('edit', '编辑'),
          'restore': context.label('restore', '恢复'), 'dark': context.label('dark_status_icon', '深色状态栏图标'),
          'underline': context.label('text_underline', '文字下划线'),
          'textColor': context.label('text_color', '文字颜色'), 'bgColor': context.label('bg_color', '背景颜色'),
          'import': context.label('import_str', '导入'), 'export': context.label('export_str', '导出'),
          'delete': context.label('delete', '删除'), 'alpha': context.label('bg_alpha', '背景透明度'),
          'images': context.label('bg_image', '背景图片'), 'image': context.label('select_image', '选择图片'),
        },
      },
      action: _backgroundAction,
      preview: (i) async => Uint8List.sublistView(await rootBundle.load('assets/bg/${paperImages[i]}')),
    );
  }

  Future<void> _action(String key, Object? value) async {
    try {
      if (key == 'padding' || key == 'tips') {
        await _layoutDialog(key == 'tips');
        return;
      }
      if (key == 'share') {
        _change(() => _selectLayout(share: value as bool));
        return;
      }
      if (key == 'select') {
        _change(() => _selectLayout(pair: paperPairs(_styles)[value as int]));
        return;
      }
      if (key == 'add' || key == 'edit') {
        final (int, int) pair;
        if (key == 'add') {
          if (_styles.length + 2 > maxPaperSlots) throw const FormatException('阅读主题已满');
          pair = (_styles.length, _styles.length + 1);
          final preset = readingPreset({
            'name': '', 'bgStr': '#EEEEEE', 'bgStrNight': '#000000',
            'textColor': '#3E3D3B', 'textColorNight': '#ADADAD',
          }, {});
          _styles.addAll((preset['styles'] as List).cast<Map>());
        } else {
          pair = paperPairs(_styles)[value as int];
        }
        _change(() {
          _selectLayout(pair: pair);
          _section = 'image';
        });
        return;
      }
      if (key == 'font') {
        final result = value == 3
            ? await openFile(acceptedTypeGroups: [
                XTypeGroup(label: context.label('text_font', '字体'), extensions: const ['ttf', 'otf', 'ttc']),
              ])
            : await readerDialog<Object>(
                context: context,
                builder: (_) => FractionallySizedBox(widthFactor: .9, heightFactor: .9, child: Dialog(
                  insetPadding: const EdgeInsets.all(16), shape: const RoundedRectangleBorder(),
                  constraints: const BoxConstraints(),
                  child: ReaderFonts(colors: widget.colors, root: widget.root, current: _draft['fontName']))),
              );
        if (!mounted || result == null) return;
        if (result is XFile) {
          if (await result.length() > maxFontBytes) throw const FormatException('字体文件不能超过 32 MB');
          final bytes = await result.readAsBytes();
          final family = await loadReaderFont(bytes);
          if (mounted) _change(() => _applyFont(XFile.fromData(bytes, path: result.name), family));
          return;
        } else {
          _draft.remove('fontName');
          _draft.remove('fontSlot');
          value = result as int;
          _draft['systemFont'] = value;
        }
      }
      if (!mounted) return;
      _change(() {
        if (key == 'animation') {
          _draft['resetAnimation'] = true;
          _animation = null;
          value = androidAnimations[value as int];
        }
        if (key == 'letterSpacing') _draft.remove('letters');
        _draft[key] = value;
      });
    } catch (error) {
      if (mounted) _message(error);
    }
  }

  Map get _controls => {
    ...widget.colors,
    'labels': {'minus': context.label('reduce', '减'), 'plus': context.label('plus', '加')},
  };

  Widget _slider(String key, String title, int fallback, int max) => readingSlider(
    _controls, title, (_draft[key] ?? fallback).clamp(0, max), max, (value) => _action(key, value),
  );

  Widget _appearance() {
    final pairs = paperPairs(_styles);
    final selected = _paperIndex(_draft, widget.dark);
    int visible((int, int) pair) => widget.dark ? pair.$2 : pair.$1;
    final int size = _draft['size'];
    final tracking = (letterSpacingEm(_draft, size) * 100).round();
    final config = {
      ...widget.colors,
      'weight': _draft['weight'] ?? 0,
      'converter': _draft['converter'] ?? 0,
      'styles': [
        for (final pair in pairs)
          {..._styles[visible(pair)], 'name': _styles[pair.$1]['name'].trim().isEmpty ? '文字' : _styles[pair.$1]['name']},
      ],
      'animation': _animation ?? androidAnimations.indexOf(_draft['animation'] ?? 0),
      'animations': animationNames(context),
      'share': _draft['shareLayout'] == true,
      'selected': pairs.indexWhere((pair) => pair.$1 == selected || pair.$2 == selected),
      'divider': widget.dark ? 0x634d4d4d : 0x63acacac,
      'checkFill': widget.dark ? 0xff232a3d : 0xffffffff,
      'checkEdge': widget.dark ? 0x30ffffff : 0x30000000,
      'labels': {
        'weight': context.label('text_font_weight_converter', '文章字重切换'),
        'weightText': context.label('font_weight_text', '中/粗/细'),
        'font': context.label('text_font', '字体'),
        'indent': context.label('text_indent', '缩进'),
        'converter': context.label('chinese_converter', '中文简繁体转换'),
        'padding': context.label('padding', '边距'),
        'tips': context.label('information', '信息'),
        'animation': context.label('page_anim', '翻页动画'),
        'styles': context.label('text_bg_style', '文字颜色和背景（长按自定义）'),
        'share': context.label('share_layout', '共用布局'),
        'add': '新建主题',
      },
      'options': {
        'weight': ['正常', '粗体', '细体'],
        'indent': [for (final (i, name) in ['无缩进', '一字符缩进', '二字符缩进', '三字符缩进', '四字符缩进'].indexed)
          context.label('indent_$i', name)],
        'converter': ['关闭', '繁体转简体', '简体转繁体'],
      },
    };
    return SingleChildScrollView(child: ReadStyleControls(
      config: config,
      sliders: [
        for (final (i, item) in [
          ('size', context.label('text_size', '字号'), size - 5, 45),
          ('letterSpacing', context.label('text_letter_spacing', '字距'), tracking + 50, 100),
          ('lines', context.label('line_size', '行距'), _draft['lines'] as int? ?? 16, 20),
          ('paragraphSpacing', context.label('paragraph_size', '段距'), _draft['paragraphSpacing'] as int? ?? 0, 20),
        ].indexed)
          readingSlider(_controls, item.$2, item.$3.clamp(0, item.$4), item.$4,
              (n) => _action(item.$1, switch (i) {0 => n + 5, 1 => (n - 50) / 100, _ => n}), styleIndex: i),
      ],
      preview: (i) async {
        final index = visible(pairs[i]);
        final image = _styles[index]['image'];
        if (image == null) return null;
        if (image == 'custom') return _paperImage(index);
        return Uint8List.sublistView(await rootBundle.load('assets/bg/$image'));
      },
      onAction: _action,
    ));
  }

  Future<void> _layoutDialog(bool tips) async {
    if (!tips) setState(() => _section = 'padding');
    final labels = {
      'title': context.label('body_title', '正文标题'), 'start': context.label('title_left', '靠左'),
      'center': context.label('title_center', '居中'), 'hide': context.label('title_hide', '隐藏'),
      'header': context.label('header', '页眉'), 'footer': context.label('footer', '页脚'),
      'body': context.label('main_body', '正文'), 'line': context.label('showLine', '显示分隔线'),
      'visibility': context.label('show_hide', '显示/隐藏'),
      'left': context.label('left', '左'), 'middle': context.label('middle', '中'), 'right': context.label('right', '右'),
      'both': context.label('header_footer', '页眉&页脚'), 'color': context.label('text_color', '文字颜色'),
      'dividerColor': context.label('tip_divider_color', '分隔线颜色'),
    };
    final options = {
      'header': [context.label('hide_when_status_bar_show', '显示状态栏时隐藏'), '显示', '隐藏'],
      'footer': ['显示', '隐藏'],
      'slots': [for (final i in tipOrder) tipLabels[i]],
      'color': ['跟随内容', '自定义'],
      'dividerColor': ['默认', '跟随内容', '自定义'],
    };
    await readerDialog<void>(
      context: context, barrierColor: tips ? const Color(0x99000000) : Colors.transparent,
      builder: (dialog) => StatefulBuilder(builder: (context, update) {
        final config = {
          ...widget.colors, 'labels': labels, 'options': options, 'mode': _draft['titleMode'] ?? 0,
          'header': _draft['showHeaderLine'] ?? false, 'footer': _draft['showFooterLine'] ?? true,
          'menu': widget.dark ? 0xff232a3d : 0xffffffff,
          'stroke': widget.dark ? 0x30ffffff : 0x30000000,
          'choices': {
            'header': _draft['headerMode'] ?? 0, 'footer': _draft['footerMode'] ?? 0,
            'slots': [for (final e in tipSlots.entries) _draft[e.key] ?? e.value],
            'color': _draft['tipColor'] ?? 0, 'dividerColor': _draft['tipDividerColor'] ?? -1,
          },
        };
        void save(String key, Object value) {
          update(() => _draft[key] = value);
          widget.preview(_draft);
        }
        Future<void> choose(String field, int? slot) async {
          final selected = await readerChoice(dialog, '', options[field]!, colors: widget.colors);
          if (!dialog.mounted || selected == null) return;
          if (slot != null) {
            final value = tipOrder[selected];
            if (value != 0) {
              for (final entry in tipSlots.entries) {
                if ((_draft[entry.key] ?? entry.value) == value) _draft[entry.key] = 0;
              }
            }
            save(tipSlots.keys.elementAt(slot), value);
          } else if (field == 'color' || field == 'dividerColor') {
            final key = field == 'color' ? 'tipColor' : 'tipDividerColor';
            final mode = field == 'color' ? selected : selected - 1;
            if (mode <= 0) {
              save(key, mode);
              return;
            }
            final int color = _draft[key] ?? 0;
            final result = await pickReaderColor(dialog, widget.colors,
                color == 0 || color == -1 ? readingPaper(_draft, widget.dark)['color'] : color, custom: true);
            if (dialog.mounted && result != null) save(key, result.toSigned(32));
          } else {
            save('${field}Mode', selected);
          }
        }
        Widget titleEdge(int i) {
          final key = ['titleSize', 'titleTopSpacing', 'titleBottomSpacing'][i];
          final title = ['title_font_size', 'title_margin_top', 'title_margin_bottom'][i];
          return readingSlider(_controls, context.label(title, ['字号', '上边距', '下边距'][i]),
              _draft[key] ?? [4, 2, 4][i], i == 0 ? 10 : 100, (n) => save(key, n));
        }
        return Dialog(
          backgroundColor: Color(widget.colors['dialog'] ?? widget.colors['background']),
          shape: const RoundedRectangleBorder(),
          insetPadding: EdgeInsets.symmetric(horizontal: tips ? 16 : 16 + MediaQuery.sizeOf(context).width * .05, vertical: 16),
          child: SingleChildScrollView(padding: EdgeInsets.all(tips ? 16 : 10), child: tips
              ? readingTipControls(config, titleEdge, (n) => save('titleMode', n), choose)
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final (key, part, line) in [
                    ('header', 'headerPadding', 'showHeaderLine'),
                    ('body', 'padding', ''),
                    ('footer', 'footerPadding', 'showFooterLine'),
                  ]) ...[
                    readingPaddingHeading(config, key, (value) => save(line, value)),
                    for (final side in ['Top', 'Bottom', 'Left', 'Right'])
                      readingSlider(_controls, context.label('padding_${side.toLowerCase()}', '${paddingSides[side]}边距'),
                          readingInset(_draft, part, side), part == 'padding' && side == 'Top' ? 200 : 100,
                          (n) => save('$part$side', n)),
                  ],
                ])),
        );
      }),
    );
    if (!tips && mounted) _close();
  }

  Map<String, String> _labels(String array, Map<String, String> entries) => {
    for (final (i, entry) in entries.entries.indexed) entry.key: context.label('${array}_$i', entry.value),
  };

  Widget _choice(String key, String title, Map<String, String> choices) {
    final String value = _draft[key] ?? choices.keys.first;
    return LayoutBuilder(builder: (_, bounds) => preferenceRow(widget.colors, title, '', () async {
      final keys = choices.keys.toList();
      final i = await readerChoice(context, title, choices.values.toList(),
          colors: widget.colors, selected: keys.indexOf(value));
      if (mounted && i != null) await _action(key, keys[i]);
    }, trailing: Container(
      constraints: BoxConstraints(maxWidth: bounds.maxWidth / 2),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: preferenceValue(widget.colors, choices[value] ?? ''),
    )));
  }

  Widget _switch(String key, String title, bool initial) => preferenceSwitch(
    widget.colors, title, '', _draft[key] ?? initial, (v) => _action(key, v),
  );

  Widget _preferences() => SizedBox(height: 360, child: ListView(
    padding: EdgeInsets.zero,
    children: [
      _choice('screenOrientation', context.label('screen_direction', '屏幕方向'), {
        '0': context.label('screen_unspecified', '跟随系统'),
        '1': context.label('screen_portrait', '竖向'),
        '2': context.label('screen_landscape', '横向'),
        '3': context.label('screen_sensor', '跟随传感器'),
        '4': context.label('screen_portrait_reversed', '反向竖屏'),
      }),
      _choice('keepLight', context.label('keep_light', '屏幕超时'), _labels('screen_time_out', screenTimeouts)),
      _switch('hideStatusBar', context.label('pt_hide_status_bar', '隐藏状态栏'), false),
      _switch('hideNavigationBar', context.label('pt_hide_navigation_bar', '隐藏导航栏'), false),
      _switch('readBodyToLh', context.label('read_body_to_lh', '扩展到刘海'), true),
      _switch('paddingDisplayCutouts', context.label('padding_display_cutouts', '填充刘海区域'), false),
      _choice('doubleHorizontalPage', context.label('double_page_horizontal', '平板/横屏双页'),
          _labels('double_page_title', _doublePageModes)),
      _choice('progressBarBehavior', context.label('progress_bar_behavior', '进度条行为'), {
        'page': context.label('adjust_chapter_page', '调整章节页码'),
        'chapter': context.label('adjust_chapter_index', '调整章节序号'),
      }),
      _switch('useZhLayout', context.label('use_zh_layout', '使用自定义中文分行'), false),
      _switch('justify', context.label('text_full_justify', '两端对齐'), true),
      _switch('bottomJustify', context.label('text_bottom_justify', '文字底部对齐'), true),
      _switch('mouseWheelPage', context.label('mouse_wheel_page', '鼠标滚轮翻页'), true),
      _switch('volume', context.label('volume_key_page', '音量键翻页'), true),
      _switch('volumeKeyPageOnPlay', context.label('volume_key_page_on_play', '朗读时音量键翻页'), false),
      _switch('keyPageOnLongPress', context.label('key_page_on_long_press', '长按按键连续翻页'), false),
      preferenceRow(widget.colors, context.label('page_touch_slop_title', '滑动翻页阈值'),
        context.label('page_touch_slop_summary', '滑动多长距离才会触发滑动翻页（系统默认值 %s px）')
            .replaceFirst('%s', ((MediaQuery.gestureSettingsOf(context).touchSlop ?? kTouchSlop) *
                MediaQuery.devicePixelRatioOf(context)).round().toString()), _pageThreshold),
      _switch('autoChangeSource', context.label('auto_change_source', '自动换源'), true),
      _switch('selectText', context.label('selectText', '长按选择文字'), true),
      _switch('showBrightnessView', context.label('show_brightness_view', '显示亮度调节控件'), true),
      _switch('noAnimScrollPage', context.label('no_anim_scroll_page', '禁用滚动点击动画'), false),
      _switch('previewImageByClick', context.label('preview_image_by_click', '点击预览图片'), false),
      _switch('optimizeRender', context.label('enable_optimize_render', '启用绘制优化'), false),
      preferenceRow(widget.colors, context.label('click_regional_config', '点击区域设置'), '',
          () => Navigator.pop(context, {..._draft, 'readerAction': 11})),
      _switch('disableReturnKey', context.label('disable_return_key', '禁用返回键'), false),
      preferenceRow(widget.colors, context.label('custom_page_key', '自定义翻页按键'), '', _pageKeys),
      _switch('expandTextMenu', context.label('expand_text_menu', '展开文本选择菜单'), false),
      _switch('showReadTitleAddition', context.label('show_read_title_addition', '展示顶部工具栏附加区域'), true),
      _switch('readBarStyleFollowPage', context.label('read_bar_style_follow_page', '工具栏样式跟随页面'), false),
      for (final (id, key, label) in [
        (12, 'speak_engine', '朗读引擎'),
        (20, 'sync_book_progress_t', '同步阅读进度'),
      ])
        preferenceRow(widget.colors, context.label(key, label), '',
            () => Navigator.pop(context, {..._draft, 'readerAction': id})),
      _switch('tocUiUseReplace', '目录标题使用净化规则', false),
      _switch('underline', '正文下划线', false),
      if (_draft['showBrightnessView'] != false) ...[
        _switch('brightnessAuto', '亮度跟随系统', true),
        if (_draft['brightnessAuto'] == false)
          _slider(widget.dark ? 'nightBrightness' : 'brightness', widget.dark ? '夜间亮度' : '日间亮度', 100, 255),
      ],
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
        child: readingSlider(_controls, '翻页秒数', (_draft['seconds'] ?? 10) - 1, 299,
            (n) => _action('seconds', n + 1), offset: 1)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextFormField(
          initialValue: "${_draft['preDownloadNum'] ?? 10}",
          decoration: const InputDecoration(labelText: '网络书籍预读章数', helperText: '0 关闭，向前回读最多缓存 5 章'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          onChanged: (value) => _draft['preDownloadNum'] = int.tryParse(value) ?? 0,
        ),
      ),
    ],
  ));

  @override
  Widget build(BuildContext context) {
    return PopScope<Map>(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _close();
      },
      child: SafeArea(top: false,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(widget.colors['background']), boxShadow: [
            if (_section != 'padding' && !widget.ink)
              const BoxShadow(color: Color(0x30000000), offset: Offset(0, 6), blurRadius: 24),
          ]),
          child: Stack(children: [
            switch (_section) {
              'image' => _background(),
              'padding' => const SizedBox.shrink(),
              _ => widget.appearance ? _appearance() : _preferences(),
            },
            if (_notice != null) Positioned(left: 12, right: 12, bottom: 32, child: IgnorePointer(child:
              Center(child: Semantics(liveRegion: true, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(24)),
                child: Text(_notice!, style: const TextStyle(color: Colors.white, fontSize: 14)),
              ))))),
          ]),
        ),
      ),
    );
  }
}
