import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'read_style.dart';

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
  '羊皮纸1.jpg', '羊皮纸2.jpg', '羊皮纸3.jpg', '羊皮纸4.jpg', '新羊皮纸.jpg',
  '护眼漫绿.jpg', '边彩画布.jpg', '山水画.jpg', '山水墨影.jpg', '午后沙滩.jpg',
  '清新时光.jpg', '明媚倾城.jpg', '宁静夜色.jpg', '深宫魅影.jpg',
];

const defaultPapers = [
  {'name': '纸张', 'background': 0xfff4ecd7, 'color': 0xff31291d},
  {'name': '浅绿', 'background': 0xffdcecdc, 'color': 0xff1c3623},
  {'name': '白色', 'background': 0xffffffff, 'color': 0xff212121},
  {'name': '夜间', 'background': 0xff171a21, 'color': 0xffbec5d0},
];

const _reservedKeys = {3, 4, 26, 67, 111};

Set<int> pageKeyCodes(Object? value) {
  if (value is! String || value.length > 1024) return {};
  return {
    for (final code in value.split(',').map(int.tryParse).whereType<int>())
      if (kAndroidToLogicalKey.containsKey(code) && !_reservedKeys.contains(code)) code,
  };
}

const readerDirections = <String, List<DeviceOrientation>>{
  '0': [],
  '1': [DeviceOrientation.portraitUp],
  '2': [DeviceOrientation.landscapeLeft],
  '3': DeviceOrientation.values,
  '4': [DeviceOrientation.portraitDown],
};
const screenTimeouts = {'0': '跟随系统', '60': '1 分钟', '300': '5 分钟', '600': '10 分钟', '-1': '始终常亮'};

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
  '时间及电量', '时间及电量%', '电量%', '章节数'];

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
      'indent': (0, 4),
      'lines': (10, 25),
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
      'preDownloadNum': (0, 9999),
      'seconds': (1, 300),
      'ttsSpeechRate': (0, 45),
      'ttsTimer': (0, 180),
      'day': (0, 15),
      'night': (0, 15),
    }.entries)
      if (data[entry.key] case final int n when n >= entry.value.$1 && n <= entry.value.$2) entry.key: n,
    for (final key in paddingKeys)
      if (data[key] case final int n when n >= 0 && n <= (key == 'paddingTop' ? 200 : 100)) key: n,
    for (final key in tipSlots.keys)
      if (data[key] case final int n when n >= 0 && n < tipLabels.length) key: n,
    if (speechChoice(data['ttsEngine']) case final String engine) 'ttsEngine': engine,
    for (final key in ['prevKeyCodes', 'nextKeyCodes'])
      if (data[key] is String) key: pageKeyCodes(data[key]).join(','),
    if (readerDirections.containsKey(data['screenOrientation'])) 'screenOrientation': data['screenOrientation'],
    if (screenTimeouts.containsKey(data['keepLight'])) 'keepLight': data['keepLight'],
    if (const ['0', '1', '2', '3'].contains(data['doubleHorizontalPage']))
      'doubleHorizontalPage': data['doubleHorizontalPage'],
    if (['page', 'chapter'].contains(data['progressBarBehavior']))
      'progressBarBehavior': data['progressBarBehavior'],
    for (final key in [
      'brightnessAuto', 'showBrightnessView', 'brightnessVwPos', 'hideStatusBar', 'hideNavigationBar', 'selectText', 'tocUiUseReplace', 'tocCountWords',
      'volume', 'volumeKeyPageOnPlay', 'keyPageOnLongPress', 'mouseWheelPage', 'readUrlInBrowser', 'autoChangeSource',
      'showHeaderLine', 'showFooterLine', 'justify', 'bottomJustify', 'underline', 'share', 'ttsFollowSys', 'readAloudByPage',
    ])
      if (data[key] is bool) key: data[key],
    if (taps is List && taps.length == 9 && taps.contains(0) && taps.every((n) => n is int && n >= -1 && n != 14 && n < tapLabels.length - 1))
      'taps': List<int>.from(taps),
    if (styles is List &&
        styles.length <= 16 &&
        styles.isNotEmpty &&
        styles.every(
          (s) =>
              s is Map &&
              s['name'] is String &&
              s['name'].length <= 12 &&
              s['color'] is int &&
              s['background'] is int,
        ))
      'styles': [
        for (final s in styles)
          {
            'name': s['name'],
            'color': s['color'] | 0xff000000,
            'background': s['background'] | 0xff000000,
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

class ReadingText {
  ReadingText(this.text, this.conversion, this.indents, {this.hidden = 0, this.images = const []});
  final String text;
  final List conversion, indents;
  final List<List<int>> images;
  final int hidden;
  static Future<ReadingText> create(String text, Map style, {int hidden = 0}) async {
    text = text.substring(hidden);
    final int mode = style['converter'] ?? 0, indent = style['indent'] ?? 0;
    if (mode == 0 && indent == 0) return ReadingText(text, [], [], hidden: hidden);
    final data =
        await renderChapter(text, mode, indent) ??
        await renderChapter(
          text,
          mode,
          indent,
          await rootBundle.loadString('assets/chinese/${mode == 1 ? 't2s' : 's2t'}.txt', cache: false),
        );
    if (data == null) throw const FormatException('无法载入简繁词典');
    return ReadingText(data[0], data[1], data[2], hidden: hidden);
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
    return ReadingText(body.toString(), conversion, indents, hidden: hidden, images: changes);
  }

  int original(int pos) => hidden + _map(_map(_map(pos, images, 1), indents, 1), conversion, 1);
  int rendered(int pos) => pos < hidden ? 0 : _map(_map(_map(pos - hidden, conversion, 0), indents, 0), images, 0);
}

ImageProvider readingBackground(String root, Map style, bool dark) {
  final image = readingPaper(style, dark)['image'];
  if (image == 'custom') return FileImage(File('$root/paper-${_paperIndex(style, dark)}'));
  return AssetImage('assets/bg/$image');
}

Future<void> savePaper(String root, int index, XFile selected) =>
    saveArtwork(File('$root/paper-$index'), selected);

Future<void> saveArtwork(File target, XFile selected) async {
  if (await selected.length() > 20 << 20) throw const FormatException('背景图片不能超过 20 MB');
  final temp = File('${target.path}.tmp');
  try {
    await selected.saveTo(temp.path);
    final buffer = await ui.ImmutableBuffer.fromFilePath(temp.path);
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
    final image = await decodeImageFromList(await temp.readAsBytes());
    image.dispose();
    await temp.rename(target.path);
    await FileImage(target).evict();
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

String? _loadedFont, _fontRoot;
Future<String?> readingFont(String root, int choice, {XFile? selected}) async {
  if (choice != 3) return <String?>[null, 'serif', 'monospace'][choice];
  if (selected == null && _fontRoot == root && _loadedFont != null) return _loadedFont;
  final file = File('$root/reader-font');
  if (selected == null && !await file.exists()) {
    final previous = File('${(await getApplicationSupportDirectory()).path}/reader-font');
    if (!await previous.exists()) return null;
    selected = XFile(previous.path);
  }
  if (selected != null && await selected.length() > 32 << 20) throw const FormatException('字体文件不能超过 32 MB');
  final data = selected == null ? await file.readAsBytes() : await selected.readAsBytes();
  if (data.length < 12 ||
      ![0x00010000, 0x4f54544f, 0x74746366].contains(ByteData.sublistView(data).getUint32(0))) {
    throw const FormatException('无效的字体文件');
  }
  final name = 'FunRead${DateTime.now().microsecondsSinceEpoch}';
  await (FontLoader(name)..addFont(Future.value(ByteData.sublistView(data)))).load();
  if (selected != null) {
    final temp = await File('${file.path}.tmp').writeAsBytes(data, flush: true);
    await temp.rename(file.path);
  }
  _fontRoot = root;
  return _loadedFont = name;
}

class ReadingPanel extends StatefulWidget {
  const ReadingPanel({super.key, required this.style, required this.dark, required this.size, required this.appearance});
  final bool appearance;
  final Map style;
  final bool dark;
  final double size;
  @override
  State<ReadingPanel> createState() => _ReadingPanelState();
}

class _ReadingPanelState extends State<ReadingPanel> {
  late final Map _draft = {...widget.style, 'size': widget.size.toInt()};
  late final List<Map> _styles = List<Map>.of(_draft['styles'] ?? defaultPapers);
  String get _key => widget.dark && _draft['share'] != true ? 'night' : 'day';
  Future<void> _bindKey(String field, String title) async {
    final code = await showDialog<int>(
      context: context,
      builder: (dialog) => Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final entry = kAndroidToLogicalKey.entries.where((pair) => pair.value == event.logicalKey).firstOrNull;
          if (entry == null || _reservedKeys.contains(entry.key)) return KeyEventResult.ignored;
          Navigator.pop(dialog, entry.key);
          return KeyEventResult.handled;
        },
        child: AlertDialog(
          title: Text('按下用于$title的按键'),
          content: const Text('可使用键盘或翻页器，返回键取消。'),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消')))],
        ),
      ),
    );
    if (!mounted || code == null) return;
    setState(() {
      for (final key in ['prevKeyCodes', 'nextKeyCodes']) {
        final codes = pageKeyCodes(_draft[key])..remove(code);
        if (key == field) codes.add(code);
        _draft[key] = codes.join(',');
      }
    });
  }

  Future<void> _action(String key, Object? value) async {
    try {
      if (key == 'add' || key == 'edit') {
        if (key == 'add' && _styles.length >= 16) throw const FormatException('最多保留 16 个主题');
        final index = key == 'add' ? _styles.length : value as int;
        final base = index == _styles.length ? readingPaper(_draft, widget.dark) : _styles[index];
        final colors = [
          for (final k in ['background', 'color']) (base[k] as int).toRadixString(16).substring(2),
        ];
        String name = key == 'add' ? '自定义' : base['name'];
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('阅读主题'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  maxLength: 12,
                  onChanged: (v) => name = v,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                for (final (i, label) in ['背景色', '文字色'].indexed)
                  TextFormField(
                    initialValue: colors[i],
                    maxLength: 6,
                    onChanged: (v) => colors[i] = v,
                    decoration: InputDecoration(labelText: label, prefixText: '#'),
                  ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('action_save', '保存'))),
            ],
          ),
        );
        if (!mounted || ok != true) return;
        if (name.trim().isEmpty ||
            colors.any((c) => !RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(c)) ||
            colors.first.toLowerCase() == colors.last.toLowerCase()) {
          throw const FormatException('请填写名称和两种不同的六位颜色值');
        }
        final paper = {
          'name': name.trim(),
          if (base['image'] != null && (key != 'add' || base['image'] != 'custom')) 'image': base['image'],
          'background': int.parse(colors[0], radix: 16) | 0xff000000,
          'color': int.parse(colors[1], radix: 16) | 0xff000000,
        };
        if (index == _styles.length) {
          _styles.add(paper);
        } else {
          _styles[index] = paper;
        }
        _draft['styles'] = _styles;
        key = 'select';
        value = index;
      } else if (key == 'image') {
        final index = _paperIndex(_draft, widget.dark);
        if (value == 'custom') {
          final file = await openFile(acceptedTypeGroups: [
            const XTypeGroup(label: '背景图片', extensions: ['jpg', 'jpeg', 'webp', 'png']),
          ]);
          if (file == null || !mounted) return;
          _draft['paper-$index'] = file;
        }
        setState(() {
          _styles[index] = {..._styles[index], 'image': value};
          _draft['styles'] = _styles;
        });
        return;
      } else if (key == 'font' && value == 3) {
        final file = await openFile(
          acceptedTypeGroups: [
            XTypeGroup(label: context.label('text_font', '字体'), extensions: const ['ttf', 'otf', 'ttc']),
          ],
        );
        if (file == null) return;
        _draft['selectedFont'] = file;
      }
      if (!mounted) return;
      setState(() {
        if (key == 'share' && value == true) _draft['day'] = _paperIndex(_draft, widget.dark);
        if (key == 'padding') {
          _draft.remove('paddingLeft');
          _draft.remove('paddingRight');
        }
        if (key == 'tips') {
          _draft.removeWhere((k, _) => paddingKeys.contains(k) && !k.startsWith('padding'));
          _draft.removeWhere((k, _) => tipSlots.containsKey(k) ||
              const ['headerMode', 'footerMode', 'showHeaderLine', 'showFooterLine'].contains(k));
        }
        _draft[key == 'select' ? _key : key] = value;
      });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    final color = palette.onSurface.toARGB32();
    final accent = palette.primary.toARGB32();
    Widget slider(String key, String label, int initial, int min, int max, {int unit = 1}) {
      final int value = _draft[key] ?? initial;
      return Row(
        children: [
          Text(label),
          Expanded(
            child: Slider(
              value: value.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max - min,
              onChanged: (v) => setState(() => _draft[key] = v.round()),
            ),
          ),
          Text(unit == 1 ? '$value' : (value / unit).toStringAsFixed(1)),
        ],
      );
    }

    return FractionallySizedBox(
      heightFactor: .86,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.appearance ? context.label('interface_setting', '界面') : context.label('read_config', '阅读设置')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _draft),
              child: const Text('应用', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
        body: ListView(
          children: [
            if (widget.appearance) ...[
            ReadStyleControls(
              config: {
                'weight': _draft['weight'] ?? 0,
                'converter': _draft['converter'] ?? 0,
                'styles': _styles,
                'animation': _draft['animation'] ?? 0,
                'animations': ['无动画', '淡入', '滑动', '拟真', '滚动', '覆盖'],
                'share': _draft['share'] == true,
                'selected': _paperIndex(_draft, widget.dark),
                'text': color,
                'accent': accent,
                'divider': Theme.of(context).dividerColor.toARGB32(),
                'checkFill': palette.surface.toARGB32(),
                'checkEdge': color,
                'labels': {
                  'weight': '字重',
                  'weightText': '常/粗/细',
                  'font': context.label('text_font', '字体'),
                  'indent': context.label('text_indent', '缩进'),
                  'converter': context.label('jf_convert', '简繁转换'),
                  'padding': context.label('padding', '边距'),
                  'tips': context.label('header_footer', '页眉页脚'),
                  'animation': context.label('page_anim', '翻页动画'),
                  'styles': '阅读主题 · 长按编辑',
                  'share': '日夜共用',
                  'add': '新建主题',
                },
                'options': const {
                  'weight': ['常规', '加粗', '细体'],
                  'font': ['系统默认', '衬线', '等宽', '导入字体'],
                  'indent': ['不缩进', '一字', '两字', '三字', '四字'],
                  'converter': ['原文', '简体', '繁体'],
                  'padding': ['紧凑', '标准', '宽松'],
                  'tips': ['章节名和页码', '仅页码', '隐藏'],
                },
              },
              sliders: [
                slider('size', context.label('text_size', '字号'), 20, 12, 48),
                slider('lines', context.label('line_size', '行距'), 16, 10, 25, unit: 10),
                slider('paragraphSpacing', context.label('paragraph_size', '段距'), 0, 0, 20, unit: 10),
                slider('letters', context.label('text_letter_spacing', '字距'), 0, -5, 40, unit: 10),
                slider('seconds', '翻页秒数', 10, 1, 300),
              ],
              preview: (_) async => null,
              onAction: (key, value) => _action(key, key == 'padding' ? [8, 20, 36][value as int] : value),
            ),
            ExpansionTile(
              title: Text(context.label('padding', '边距')),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final part in paddingParts.entries)
                  for (final side in paddingSides.entries)
                    slider('${part.key}${side.key}', '${part.value} · ${side.value}',
                        readingInset(_draft, part.key, side.key), 0,
                        part.key == 'padding' && side.key == 'Top' ? 200 : 100),
              ],
            ),
            ExpansionTile(
              title: Text(context.label('header_footer', '页眉页脚')),
              children: [
                for (final (part, title, modes) in [
                  ('Header', '页眉', ['显示状态栏时隐藏', '显示', '隐藏']),
                  ('Footer', '页脚', ['显示', '隐藏']),
                ]) ...[
                  ListTile(title: Text(title), trailing: DropdownButton<int>(
                    value: _draft['${part.toLowerCase()}Mode'] ?? 0,
                    items: [for (final (i, label) in modes.indexed) DropdownMenuItem(value: i, child: Text(label))],
                    onChanged: (value) => _action('${part.toLowerCase()}Mode', value),
                  )),
                  for (final (side, label) in [('Left', '左'), ('Middle', '中'), ('Right', '右')])
                    ListTile(title: Text(label), trailing: DropdownButton<int>(
                      value: _draft['tip$part$side'] ?? tipSlots['tip$part$side'],
                      items: [for (final (i, name) in tipLabels.indexed) DropdownMenuItem(value: i, child: Text(name))],
                      onChanged: (value) => _action('tip$part$side', value),
                    )),
                  SwitchListTile(title: Text('$title分隔线'),
                    value: _draft['show${part}Line'] ?? (part == 'Footer'),
                    onChanged: (value) => _action('show${part}Line', value)),
                ],
              ],
            ),
            ExpansionTile(
              title: Text(context.label('title', '标题')),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                DropdownButton<int>(
                  value: _draft['titleMode'] ?? 0,
                  items: [
                    for (final (index, label) in [
                      context.label('title_left', '居左'), context.label('title_center', '居中'), context.label('title_hide', '隐藏'),
                    ].indexed)
                      DropdownMenuItem(value: index, child: Text(label)),
                  ],
                  onChanged: (value) {
                    if (value != null) _action('titleMode', value);
                  },
                ),
                slider('titleSize', context.label('title_font_size', '标题字号'), 4, 0, 10),
                slider('titleTopSpacing', context.label('title_margin_top', '标题上距'), 2, 0, 100),
                slider('titleBottomSpacing', context.label('title_margin_bottom', '标题下距'), 4, 0, 100),
              ],
            ),
            ListTile(
              title: const Text('阅读背景'),
              trailing: DropdownButton<String>(
                value: readingPaper(_draft, widget.dark)['image'] ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('纯色')),
                  const DropdownMenuItem(value: 'custom', child: Text('选择本地图片')),
                  for (final name in paperImages)
                    DropdownMenuItem(value: name, child: Row(
                      children: [
                        Image.asset('assets/bg/$name', width: 32, height: 32, cacheWidth: 80, fit: BoxFit.cover),
                        const SizedBox(width: 8),
                        Text(name.split('.').first),
                      ],
                    )),
                ],
                onChanged: (value) => _action('image', value),
              ),
            ),
            if ((readingPaper(_draft, widget.dark)['image'] ?? '') != '')
              slider('bgAlpha', '背景不透明度', 100, 0, 100),
            ] else ...[
            for (final (id, key, label) in [
              (11, 'click_regional_config', '点击区域设置'),
              (12, 'speak_engine', '朗读引擎'),
              (20, 'sync_book_progress_t', '同步阅读进度'),
            ])
              ListTile(title: Text(context.label(key, label)),
                onTap: () => Navigator.pop(context, {..._draft, 'readerAction': id})),
            ExpansionTile(
              title: const Text('屏幕与亮度'),
              children: [
                for (final (key, label, choices) in [
                  ('screenOrientation', '屏幕方向', const {'0': '跟随系统', '1': '竖屏', '2': '横屏', '3': '自动旋转', '4': '反向竖屏'}),
                  ('keepLight', '保持亮屏', screenTimeouts),
                ])
                  ListTile(
                    title: Text(label),
                    trailing: DropdownButton<String>(
                      value: _draft[key] ?? '0',
                      items: [
                        for (final entry in choices.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                      ],
                      onChanged: (value) => _action(key, value),
                    ),
                  ),
                for (final (key, label, fallback) in [
                  ('showBrightnessView', '显示亮度调节控件', true),
                  ('brightnessAuto', '亮度跟随系统', true),
                  ('hideStatusBar', '隐藏状态栏', false),
                  ('hideNavigationBar', '隐藏导航栏', false),
                ])
                  SwitchListTile(title: Text(label), value: _draft[key] ?? fallback, onChanged: (v) => _action(key, v)),
                if (_draft['brightnessAuto'] == false)
                  slider(widget.dark ? 'nightBrightness' : 'brightness', widget.dark ? '夜间亮度' : '日间亮度', 100, 0, 255),
              ],
            ),
            ListTile(
              title: const Text('双页显示'),
              trailing: DropdownButton<String>(
                value: _draft['doubleHorizontalPage'] ?? '0',
                items: [
                  for (final (index, title) in ['关闭', '始终', '横屏', '横屏或平板'].indexed)
                    DropdownMenuItem(value: '$index', child: Text(title)),
                ],
                onChanged: (value) => _action('doubleHorizontalPage', value),
              ),
            ),
            for (final (key, title, helper, initial) in [
              ('preDownloadNum', '网络书籍预读章数', '0 关闭，向前回读最多缓存 5 章', 10),
              ('pageTouchSlop', '翻页触摸阈值（像素）', '0 使用系统默认值', 0),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextFormField(
                  initialValue: '${_draft[key] ?? initial}',
                  decoration: InputDecoration(labelText: title, helperText: helper),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                  onChanged: (value) => _draft[key] = int.tryParse(value) ?? 0,
                ),
              ),
            SwitchListTile(
              title: const Text('进度条按章节跳转'),
              subtitle: const Text('关闭时按当前章节的页码跳转'),
              value: _draft['progressBarBehavior'] == 'chapter',
              onChanged: (v) => _action('progressBarBehavior', v ? 'chapter' : 'page'),
            ),
            for (final (key, title, fallback) in [
              ('tocUiUseReplace', '目录标题使用净化规则', false),
              ('autoChangeSource', context.label('auto_change_source', '自动换源'), true),
              ('selectText', '长按选择文字', true),
              ('justify', '两端对齐', true),
              ('bottomJustify', context.label('text_bottom_justify', '文字底部对齐'), true),
              ('underline', '正文下划线', false),
              ('volume', '音量键翻页', true),
              if (_draft['volume'] != false) ('volumeKeyPageOnPlay', '朗读时音量键翻页', true),
              ('keyPageOnLongPress', '长按按键连续翻页', false),
              ('mouseWheelPage', '鼠标滚轮翻页', true),
            ])
              SwitchListTile(
                title: Text(title),
                value: _draft[key] ?? fallback,
                onChanged: (v) => _action(key, v),
              ),
            for (final (field, title) in [('prevKeyCodes', '上一页'), ('nextKeyCodes', '下一页')])
              ListTile(
                title: Text('$title按键'),
                trailing: IconButton(
                  tooltip: '添加$title按键',
                  icon: const Icon(Icons.add),
                  onPressed: () => _bindKey(field, title),
                ),
                subtitle: Wrap(
                  spacing: 6,
                  children: [
                    for (final code in pageKeyCodes(_draft[field]))
                      InputChip(
                        label: Text('${kAndroidToLogicalKey[code]!.keyLabel} ($code)'),
                        onDeleted: () => _action(field, (pageKeyCodes(_draft[field])..remove(code)).join(',')),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
