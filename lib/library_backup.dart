import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';
import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'app_labels.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'file_manager.dart';
import 'local_backups.dart';
import 'servers.dart';
import 'library_offline.dart';
import 'manga_settings.dart';
import 'restore_ignore.dart';
import 'reading_settings.dart';
import 'reader_theme.dart';
import 'api.dart';

const appLanguages = {
  'en': Locale('en'), 'zh': Locale('zh'), 'tw': Locale('zh', 'TW'), 'hk': Locale('zh', 'HK'),
  'ja': Locale('ja'), 'vi': Locale('vi'), 'pt': Locale('pt'), 'es': Locale('es'),
};

String displayMode(Map settings) => settings['themeMode'] ??
    (settings['night'] == true ? '2' : settings['night'] == false ? '1' : '0');

const homePages = ['bookshelf', 'explore', 'rss', 'my'];

Map<String, dynamic> androidPreferences(String xml, {Map configs = const {}}) {
  final root = XmlDocument.parse(xml).rootElement;
  if (root.name.local != 'map') throw const FormatException('旧版偏好格式无效');
  final values = <String, Object?>{};
  for (final node in root.childElements) {
    final name = node.getAttribute('name');
    if (name == null) continue;
    final value = node.getAttribute('value') ?? '';
    switch (node.name.local) {
      case 'boolean':
        values[name] = bool.tryParse(value);
      case 'int':
        values[name] = int.tryParse(value);
      case 'string' when const ['doubleHorizontalPage', 'screenOrientation', 'keep_light', 'language', 'themeMode', 'defaultHomePage', 'progressBarBehavior', 'prevKeyCodes', 'nextKeyCodes', 'appTtsEngine', 'bookExportFileName', 'episodeExportFileName', 'exportCharset', 'searchGroup', 'searchScope'].contains(name):
        values[name] = node.innerText;
    }
  }
  return androidSettings({...values, ...configs});
}

const _androidHome = {
  'fontScale': 'fontScale',
  'transparentStatusBar': 'transparentStatusBar',
  'immNavigationBar': 'immNavigationBar',
  'barElevation': 'barElevation',
  'autoRefresh': 'auto_refresh',
  'precisionSearch': 'precisionSearch',
  'showAddToShelfAlert': 'showAddToShelfAlert',
  'loadCoverOnlyWifi': 'loadCoverOnlyWifi',
  'useDefaultCover': 'useDefaultCover',
  'coverShowName': 'coverShowName',
  'coverShowAuthor': 'coverShowAuthor',
  'coverShowNameN': 'coverShowNameN',
  'coverShowAuthorN': 'coverShowAuthorN',
  'exportUseReplace': 'exportUseReplace',
  'exportNoChapterName': 'exportNoChapterName',
  'bookExportFileName': 'bookExportFileName',
  'episodeExportFileName': 'episodeExportFileName',
  'exportCharset': 'exportCharset',
  'importKeepName': 'importKeepName',
  'importKeepGroup': 'importKeepGroup',
  'importKeepEnable': 'importKeepEnable',
  'recordLog': 'recordLog',
  'webPort': 'webPort',
  'threadCount': 'threadCount',
  'bitmapCacheSize': 'bitmapCacheSize',
  'sourceEditMaxLine': 'sourceEditMaxLine',
  'defaultToRead': 'defaultToRead',
  'showDiscovery': 'showDiscovery',
  'showRss': 'showRss',
  'defaultHomePage': 'defaultHomePage',
  'record': 'enableReadRecord',
  'unread': 'showUnread',
  'waitCount': 'showWaitUpCount',
  'time': 'showLastUpdateTime',
  'fast': 'showBookshelfFastScroller',
  'layout': 'bookshelfLayout',
  'sort': 'bookshelfSort',
  'customWelcome': 'customWelcome',
  'dayTitle': 'welcomeShowText',
  'dayLogo': 'welcomeShowIcon',
  'nightTitle': 'welcomeShowTextDark',
  'nightLogo': 'welcomeShowIconDark',
};
const _androidChangeSource = {
  'checkAuthor': 'changeSourceCheckAuthor',
  'loadWords': 'changeSourceLoadWordCount',
  'loadInfo': 'changeSourceLoadInfo',
  'loadToc': 'changeSourceLoadToc',
};

// Scores refer to individual books. A single-site searchScope can contain credentials.
Map _portableSourceOptions(Map source) {
  bool valid(String name) => !name.contains('::') && !name.contains(RegExp(r'[\x00-\x1f,]'));
  return {
    for (final key in _androidChangeSource.keys)
      if (source[key] is bool) key: source[key],
    if (source['group'] case final String group when valid(group)) 'group': group,
    if (source['searchScope'] case final List scope when scope.every((s) => s is String && valid(s)))
      'searchScope': scope.where((s) => s.isNotEmpty).toList(),
  };
}

const _androidReading = {
  'autoChangeSource': 'autoChangeSource',
  'readUrlInBrowser': 'readUrlInBrowser',
  'tocCountWords': 'tocCountWords',
  'tocUiUseReplace': 'tocUiUseReplace',
  'ttsEngine': 'appTtsEngine',
  'pageTouchSlop': 'pageTouchSlop',
  'preDownloadNum': 'preDownloadNum',
  'seconds': 'autoReadSpeed',
  'selectText': 'selectText',
  'screenOrientation': 'screenOrientation',
  'keepLight': 'keep_light',
  'brightnessAuto': 'brightnessAuto',
  'showBrightnessView': 'showBrightnessView',
  'brightnessVwPos': 'brightnessVwPos',
  'brightness': 'brightness',
  'nightBrightness': 'nightBrightness',
  'hideStatusBar': 'hideStatusBar',
  'hideNavigationBar': 'hideNavigationBar',
  'readBodyToLh': 'readBodyToLh',
  'paddingDisplayCutouts': 'paddingDisplayCutouts',
  'doubleHorizontalPage': 'doubleHorizontalPage',
  'justify': 'textFullJustify',
  'bottomJustify': 'textBottomJustify',
  'prevKeyCodes': 'prevKeyCodes',
  'nextKeyCodes': 'nextKeyCodes',
  'volume': 'volumeKeyPage',
  'volumeKeyPageOnPlay': 'volumeKeyPageOnPlay',
  'keyPageOnLongPress': 'keyPageOnLongPress',
  'disableReturnKey': 'disableReturnKey',
  'showReadTitleAddition': 'showReadTitleAddition',
  'readBarStyleFollowPage': 'readBarStyleFollowPage',
  'noAnimScrollPage': 'noAnimScrollPage',
  'previewImageByClick': 'previewImageByClick',
  'optimizeRender': 'optimizeRender',
  'expandTextMenu': 'expandTextMenu',
  'useZhLayout': 'useZhLayout',
  'contentSelectSpeakMod': 'contentSelectSpeakMod',
  'mouseWheelPage': 'mouseWheelPage',
  'progressBarBehavior': 'progressBarBehavior',
  'converter': 'chineseConverterType',
  'ttsFollowSys': 'ttsFollowSys',
  'ttsSpeechRate': 'ttsSpeechRate',
  'ttsTimer': 'ttsTimer',
  'readAloudByPage': 'readAloudByPage',
};

int? themeColor(dynamic value) {
  if (value is! String || !RegExp(r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(value)) return null;
  return int.parse(value.substring(1), radix: 16) | 0xff000000;
}

const themeFields = {
  'primary': 'primaryColor', 'accent': 'accentColor', 'background': 'backgroundColor', 'bottom': 'bottomBackground',
};
const _palette = {
  'primary': 'colorPrimary', 'accent': 'colorAccent', 'background': 'colorBackground', 'bottom': 'colorBottomBackground',
};

List<Map> mergeThemes(Map<String, Map> existing, List<Map> selected) {
  final valid = _themes(selected);
  final names = {for (final row in valid) row['themeName']};
  if (names.length != selected.length || names.any((name) => name.trim().isEmpty)) {
    throw const FormatException('主题名称重复、为空或配色无效');
  }
  final merged = {...existing, for (final row in valid) row['themeName']: row};
  if (merged.length > 100) throw const FormatException('最多保留 100 个自选主题');
  return merged.values.toList();
}

List<Map> _themes(List rows) => [
  for (final row in rows.take(100).whereType<Map>())
    if (row['themeName'] is String &&
        row['themeName'].length <= 64 &&
        ['primary', 'accent', 'background'].every((key) => themeColor(row[themeFields[key]]) != null))
      {
        'themeName': row['themeName'],
        'isNightTheme': row['isNightTheme'] == true,
        for (final key in ['primary', 'accent', 'background']) themeFields[key]!: row[themeFields[key]],
        'bottomBackground': themeColor(row['bottomBackground']) == null ? row['backgroundColor'] : row['bottomBackground'],
      },
];

Map readingPreset(Map config, Map assets) {
  final layout = _androidLayout({'readConfig': [{
    ...config,
    for (final suffix in ['', 'Night'])
      if (assets.containsKey('bgStr$suffix')) 'bgStr$suffix': suffix.isEmpty ? '#ffffff' : '#000000',
  }]});
  final List incoming = layout['styles'] ?? const [];
  if (incoming.length != 2) throw const FormatException('排版缺少日间或夜间配色');
  return {...readingSettings(layout), 'size': pageLayout(layout)['size'] ?? 20};
}

Map importedLayout(Map current, Map config, Map assets) {
  final layout = readingPreset(config, assets);
  final List papers = List.of(current['styles'] ?? defaultPapers);
  if (current['day'] case final int day when current['shareLayout'] != true && day >= 0 && day < papers.length) {
    papers[day] = {...papers[day] as Map, 'layout': pageLayout(current)};
  }
  final List incoming = layout['styles'];
  final indices = <int>[];
  for (final (i, suffix) in ['', 'Night'].indexed) {
    final paper = {...incoming[i] as Map};
    final existing = incoming.first['name'] == config['name']
        ? papers.indexWhere((row) => row['name'] == paper['name']) : -1;
    if (existing >= 0) {
      indices.add(existing);
    } else {
      if (papers.length >= maxPaperSlots) throw const FormatException('阅读主题已满，请先腾出位置');
      indices.add(papers.length);
      papers.add(paper);
    }
    if (assets.containsKey('bgStr$suffix')) {
      paper['slot'] = paperSlot(papers, indices.last);
      paper['image'] = 'custom';
    }
    papers[indices.last] = paper;
  }
  final system = systemTypeface(current);
  return readingSettings({
    ...current, ...readingSettings(layout), 'styles': papers,
    'share': false, 'shareLayout': false, 'day': indices.first, 'night': indices.last,
    if (current['shareLayout'] == true) 'sharedLayout': pageLayout(current),
    'systemFont': system, 'font': assets.containsKey('textFont') ? 3 : system,
    'fontName': null, 'fontSlot': assets.containsKey('textFont') ? freeFontSlot(current) : null,
  });
}

Map _androidLayout(Map values) {
  final configs = values['readConfig'];
  if (configs is! List || configs.isEmpty) return {};
  final index = values['readStyleSelect'];
  final selected = configs[index is int && index >= 0 && index < configs.length ? index : 0];
  if (selected is! Map) return {};
  final shared = values['shareReadConfig'];
  final layout = values['shareLayout'] == true && shared is Map ? shared : selected;
  final styles = <Map>[];
  for (final row in [selected, ...configs.where((row) => row != selected)].whereType<Map>()) {
    for (final suffix in ['', 'Night']) {
      final image = row['bgType$suffix'] == 1 && paperImages.contains(row['bgStr$suffix']);
      final background = image ? (suffix.isEmpty ? 0xffeeeeee : 0xff000000) : themeColor(row['bgStr$suffix']);
      final color = themeColor(row['textColor$suffix']);
      if (background == null || color == null || styles.length >= maxPaperSlots) continue;
      final name = row['name'];
      styles.add({
        'name': '${name is String && name.length <= 64 ? name : '纸张'}${suffix.isEmpty ? '' : '夜'}',
        'color': color,
        'background': background,
        'darkStatusIcon': row['darkStatusIcon$suffix'] is bool ? row['darkStatusIcon$suffix'] : suffix.isEmpty,
        if (suffix.isEmpty) 'layout': _androidGeometry(row),
        if (image) 'image': row['bgStr$suffix'],
      });
    }
  }
  return {
    ..._androidGeometry(layout),
    'shareLayout': values['shareLayout'] == true,
    if (shared is Map) 'sharedLayout': _androidGeometry(shared),
    if (styles.isNotEmpty) ...{'styles': styles, 'day': 0, 'night': paperPairs(styles).first.$2},
  };
}

Map _androidGeometry(Map layout) {
  final size = layout['textSize'] ?? 20;
  final animation = layout['pageAnim'] ?? 0;
  final ink = layout['pageAnimEInk'] ?? 4;
  return {
    'size': size, 'paragraphSpacing': 2,
    'titleSize': 0, 'titleTopSpacing': 0, 'titleBottomSpacing': 0,
    'paddingLeft': 16, 'paddingRight': 16,
    for (final key in ['paragraphSpacing', 'titleMode', 'titleSize', 'titleTopSpacing', 'titleBottomSpacing',
        'headerMode', 'footerMode', 'showHeaderLine', 'showFooterLine', 'tipColor', 'tipDividerColor',
        ...tipSlots.keys, ...paddingKeys])
      if (layout.containsKey(key)) key: layout[key],
    'bgAlpha': layout['bgAlpha'],
    'weight': layout['textBold'],
    'underline': layout['underline'],
    'lines': layout['lineSpacingExtra'] ?? 12,
    if (layout['paragraphIndent'] case final String indent when indent.trim().isEmpty)
      'indent': indent.length
    else 'indent': 2,
    if (layout['letterSpacing'] case final num spacing when spacing.abs() <= 1) ...{
      'letterSpacing': spacing,
      if (size is int && size >= 5 && size <= 50) 'letters': (spacing * size * 10).round(),
    } else 'letterSpacing': .1,
    if (ink is int && ink >= 0 && ink < androidAnimations.length) 'inkAnimation': androidAnimations[ink],
    if (animation is int && animation >= 0 && animation < androidAnimations.length) 'animation': androidAnimations[animation],
  };
}

Map androidBackupSettings(Map settings, List defaults) {
  final values = portableSettings(settings);
  final Map style = values['readingStyle'] ?? const {};
  final day = readingPaper(style, false), night = readingPaper(style, true);
  String hex(int color) => '#${color.toRadixString(16).padLeft(8, '0')}';
  Map config(Map day, Map night, Map layout) {
    final size = (layout['size'] ?? 20).round();
    return {
      ...defaults.first as Map,
      'name': day['name'],
      'bgAlpha': layout['bgAlpha'] ?? 100,
      'bgType': paperImages.contains(day['image']) ? 1 : 0,
      'bgTypeNight': paperImages.contains(night['image']) ? 1 : 0,
      'bgStr': paperImages.contains(day['image']) ? day['image'] : hex(day['background']),
      'bgStrNight': paperImages.contains(night['image']) ? night['image'] : hex(night['background']),
      'textColor': hex(day['color']),
      'textColorNight': hex(night['color']),
      'darkStatusIcon': day['darkStatusIcon'] ?? true,
      'darkStatusIconNight': night['darkStatusIcon'] ?? false,
      'textSize': size,
      for (final key in ['paragraphSpacing', 'titleMode', 'titleSize', 'titleTopSpacing', 'titleBottomSpacing',
          'headerMode', 'footerMode', 'showHeaderLine', 'showFooterLine', 'tipColor', 'tipDividerColor', ...tipSlots.keys])
        if (layout.containsKey(key)) key: layout[key],
      'textBold': layout['weight'] ?? 0,
      'underline': layout['underline'] == true,
      'letterSpacing': letterSpacingEm(layout, size),
      'lineSpacingExtra': layout['lines'] ?? 16,
      'paragraphIndent': '　' * (layout['indent'] ?? 0),
      for (final part in paddingParts.keys)
        for (final side in paddingSides.keys) '$part$side': readingInset(layout, part, side),
      'pageAnimEInk': layout['inkAnimation'] == 1 ? 4 : androidAnimations.indexOf(layout['inkAnimation'] ?? 0),
      'pageAnim': layout['animation'] == 1 ? 4 : androidAnimations.indexOf(layout['animation'] ?? 0),
    };
  }
  final active = {...style, 'size': (values['fontSize'] ?? 20).round()};
  final shared = style['shareLayout'] == true;
  final selected = config(day, night, shared ? day['layout'] ?? active : active);
  final List papers = style['styles'] ?? const [];
  final configs = [
    selected,
    for (final (i, j) in paperPairs(papers))
      if (papers[i] != day && papers[j] != night)
        config(papers[i], papers[j], papers[i]['layout'] ?? active),
  ];
  return {
    'xml': androidConfig(values, layout: true),
    'readConfig': [...configs, ...defaults.skip(configs.length)],
    'shareReadConfig': config(day, night, shared ? active : style['sharedLayout'] ?? active),
    if (values['themeConfig'] case final List themes when themes.isNotEmpty) 'themeConfig': themes,
  };
}

Map<String, dynamic> androidSettings(Map values) {
  if (values.isEmpty) return {};
  final layout = _androidLayout(values);
  return portableSettings({
    'fontSize': layout['size'],
    'language': values['language'],
    'themeMode': values['themeMode'],
    if (values['themeMode'] == '2' || values['themeMode'] == '1') 'night': values['themeMode'] == '2',
    'themeConfig': values['themeConfig'],
    for (final night in [false, true])
      if (_palette.values.any((key) => values.containsKey(night ? '${key}Night' : key)))
        night ? 'nightPalette' : 'dayPalette': {
          for (final entry in _palette.entries)
            entry.key: values[night ? '${entry.value}Night' : entry.value],
        },
    'time': false,
    'fast': false,
    for (final entry in _androidHome.entries)
      if (values.containsKey(entry.value)) entry.key: values[entry.value],
    'folders': values['bookGroupStyle'] == 1,
    'changeSource': {
      for (final entry in _androidChangeSource.entries) entry.key: values[entry.value],
      'group': values['searchGroup'],
      if (values['searchScope'] case final String scope when !scope.contains('::'))
        'searchScope': scope.split(','),
    },
    'readingStyle': {
      ...layout,
      'volume': true,
      if (values['system_typefaces'] case final int family when family >= 0 && family <= 2) 'font': family,
      for (final entry in _androidReading.entries)
        if (values.containsKey(entry.value)) entry.key: values[entry.value],
      'taps': defaultTaps(values),
    },
  });
}

String androidConfig(Map settings, {bool layout = false}) {
  final values = portableSettings(settings);
  final Map style = values['readingStyle'] ?? const {};
  final Map source = values['changeSource'] ?? const {};
  final fields = <String, dynamic>{
    if (layout) ...{'readStyleSelect': 0, 'shareLayout': style['shareLayout'] == true},
    if (values.containsKey('night') || values.containsKey('themeMode')) 'themeMode': displayMode(values),
    if (values.containsKey('language'))
      'language': const ['zh', 'en', 'tw'].contains(values['language']) ? values['language'] : 'auto',
    for (final night in [false, true])
      if (values[night ? 'nightPalette' : 'dayPalette'] case final Map palette)
        for (final entry in _palette.entries)
          if (palette[entry.key] case final int color)
            night ? '${entry.value}Night' : entry.value: color.toSigned(32),
    for (final entry in _androidHome.entries) entry.value: values[entry.key],
    for (final entry in _androidReading.entries) entry.value: style[entry.key],
    for (final entry in _androidChangeSource.entries) entry.value: source[entry.key],
    'searchGroup': source['group'],
    'searchScope': source['searchScope']?.join(','),
    if (style.containsKey('font') || style.containsKey('systemFont')) 'system_typefaces': systemTypeface(style),
    if (values.containsKey('folders')) 'bookGroupStyle': values['folders'] == true ? 1 : 0,
    if (style['taps'] case final List taps) ...androidTaps(taps),
  };
  final xml = XmlBuilder();
  xml.element('map', nest: () {
    for (final entry in fields.entries) {
      final value = entry.value;
      if (value == null) continue;
      if (value is String) {
        xml.element('string', attributes: {'name': entry.key}, nest: value);
      } else {
        xml.element(value is bool ? 'boolean' : 'int', attributes: {'name': entry.key, 'value': '$value'});
      }
    }
  });
  return xml.buildDocument().toXmlString();
}

Map<String, dynamic> portableSettings(Map values) => {
  if (_portableSourceOptions(values['changeSource'] is Map ? values['changeSource'] : const {})
      case final source when source.isNotEmpty) 'changeSource': source,
  if (exportEncoding(values['exportCharset']) case final String encoding) 'exportCharset': encoding,
  for (final key in ['bookExportFileName', 'episodeExportFileName'])
    if (values[key] case final String rule when rule.length <= 4096 &&
      !rule.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) key: rule,
  if (values['barElevation'] case final int elevation when elevation >= 0 && elevation <= 32) 'barElevation': elevation,
  if (values['fontScale'] case final int scale when scale == 0 || (scale >= 8 && scale <= 16)) 'fontScale': scale,
  if (values['webPort'] case final int port when port >= 1024 && port <= 65530) 'webPort': port,
  if (values['sourceEditMaxLine'] case final int lines when lines >= 10 && lines <= 2147483647) 'sourceEditMaxLine': lines,
  if (values['bitmapCacheSize'] case final int mb when mb >= 1 && mb <= 1024) 'bitmapCacheSize': mb,
  if (values['threadCount'] case final int count when count >= 1 && count <= 999) 'threadCount': count,
  if (values['language'] == 'auto' || appLanguages.containsKey(values['language'])) 'language': values['language'],
  if (const ['0', '1', '2', '3'].contains(values['themeMode'])) 'themeMode': values['themeMode'],
  if (values['themeConfig'] case final List themes) 'themeConfig': _themes(themes),
  for (final period in ['dayPalette', 'nightPalette'])
    if (values[period] case final Map palette)
      period: {
        for (final key in _palette.keys)
          if (palette[key] case final int color when color >= -2147483648 && color <= 0xffffffff)
            key: color.toUnsigned(32) | 0xff000000,
      },
  for (final key in [
    'folders',
    'fast',
    'night',
    'unread',
    'waitCount',
    'time',
    'record',
    'precisionSearch',
    'showAddToShelfAlert',
    'loadCoverOnlyWifi',
    'useDefaultCover',
    'coverShowName',
    'coverShowAuthor',
    'coverShowNameN',
    'coverShowAuthorN',
    'exportUseReplace',
    'exportNoChapterName',
    'importKeepName',
    'importKeepGroup',
    'importKeepEnable',
    'recordLog',
    'dayCover',
    'nightCover',
    'transparentStatusBar',
    'immNavigationBar',
    'autoRefresh',
    'defaultToRead',
    'showDiscovery',
    'showRss',
    'customWelcome',
    'dayTitle',
    'nightTitle',
    'dayLogo',
    'nightLogo',
  ])
    if (values[key] is bool) key: values[key],
  if (homePages.contains(values['defaultHomePage'])) 'defaultHomePage': values['defaultHomePage'],
  for (final entry in const {'sort': 5, 'layout': 4, 'recordSort': 2, 'mangaFlags': 511}.entries)
    if (values[entry.key] case final int value when value >= 0 && value <= entry.value) entry.key: value,
  if (values['mangaFooter'] case final String data) 'mangaFooter': mangaFooterJson(mangaFlags(data)),
  if (values['mangaColor'] case final String data) 'mangaColor': mangaColorJson(mangaColors(data)),
  if (values['mangaSpeed'] case final int speed when speed >= 1 && speed <= 120) 'mangaSpeed': speed,
  if (values['mangaThreshold'] case final int level when level >= 0 && level <= 255) 'mangaThreshold': level,
  if (values['readingStyle'] case final Map style) 'readingStyle': readingSettings(style),
  if (values['fontSize'] case final num value when value >= 5 && value <= 50) 'fontSize': value.toDouble(),
};

const _storage = FlutterSecureStorage();
const _key = 'funread.webdav';
const _localPasswordKey = 'funread.localPassword';

Future<void> editBackupPassword(BuildContext context, Map colors, {bool firstOpen = false}) async {
  var password = '';
  final save = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialog) => readerAlert(
      colors, context.label('set_local_password', '设置本地密码'),
      Column(children: [
        const Text('用于读取原版备份中加密的远程书库账号。密码仅保存在本机安全存储。不会加密导出的 ZIP。'),
        TextField(obscureText: true, autocorrect: false, enableSuggestions: false,
            decoration: const InputDecoration(hintText: '本地密码', isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 4)),
            onChanged: (value) => password = value),
      ]),
      [
        if (!firstOpen) TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('清除密码')),
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
        TextButton(onPressed: () {
          if (password.isNotEmpty) {
            Navigator.pop(dialog, true);
          } else if (firstOpen) {
            Navigator.pop(dialog);
          }
        }, child: const Text('确定')),
      ], opening: true,
    ),
  );
  if (save == null) return;
  try {
    if (save) {
      await _storage.write(key: _localPasswordKey, value: password);
    } else {
      await _storage.delete(key: _localPasswordKey);
    }
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(save ? '本地密码已保存' : '本地密码已清除')));
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('安全存储不可用')));
  }
}

List<Map> progressBooks(List<Map> books, String? url) {
  final selected = url == null ? books : books.where((book) => book['bookUrl'] == url).toList();
  final names = selected.map(progressFile).toSet();
  if (names.length != selected.length ||
      (url != null && books.where((book) => names.contains(progressFile(book))).length != selected.length)) {
    throw const FormatException('多本书的进度文件名相同，请先修改书名或作者');
  }
  return selected;
}

Future<void> syncSavedBook(Library db, String url, {
  required bool opening,
  bool manual = false,
  bool resumed = false,
  Future<bool> Function(String, int)? confirm,
}) async {
  final raw = await _storage.read(key: _key);
  if (raw == null) {
    if (manual) throw const FormatException('请先在备份与恢复中保存 WebDAV 账号');
    return;
  }
  final account = jsonDecode(raw);
  if (!manual && (account is! List || account.length < 4 || account[3] != true)) return;
  if (resumed && (account.length < 7 || account[6] != true)) return;
  final dav = Dav.saved(account);
  try {
    final task = dav.sync(db, (_, _) {}, url: url, downloadOnly: opening,
        confirm: manual ? null : opening && confirm != null ? confirm : (_, _) async => false);
    if (opening) {
      await task;
    } else {
      await task.timeout(const Duration(seconds: 6));
    }
  } finally {
    dav.close();
  }
}

Future<(String, int)?> checkSavedBackups(int last) async {
  final raw = await _storage.read(key: _key);
  if (raw == null) return null;
  final account = jsonDecode(raw);
  if (account is! List || account.length < 8 || account[7] != true) return null;
  final dav = Dav.saved(account);
  try {
    final (xml, _) = await dav._send('PROPFIND', '').timeout(const Duration(seconds: 10));
    return dav.newerBackup(xml!, last);
  } finally {
    dav.close();
  }
}

Future<Dav> savedExportDav() async {
  final raw = await _storage.read(key: _key);
  if (raw == null) throw const FormatException('请先在备份与恢复中保存 WebDAV 账号');
  final account = jsonDecode(raw);
  return Dav.saved(account);
}

class Dav {
  static final _strongTag = RegExp(r'^"[\x21\x23-\x7e\x80-\xff]*"$');
  // Older accounts already pointed at the final directory.
  factory Dav.saved(List account) => Dav(account[0], account[1], account[2],
      folder: account.length > 4 ? account[4] : '');

  Dav(String url, String username, String password, {String folder = ''})
    : _authorization = 'Basic ${base64Encode(utf8.encode('$username:$password'))}' {
    final base = Uri.parse(url.endsWith('/') ? url : '$url/');
    root = folder.isEmpty ? base : base.resolve(path([folder], directory: true));
    if (base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment) {
      throw const FormatException('请输入不含账号和查询参数的 HTTPS 目录地址');
    }
    if (username.isEmpty || username.contains(':') || password.isEmpty) throw const FormatException('请填写账号和密码');
  }
  late final Uri root;
  final String _authorization;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  void close() => _client.close(force: true);

  Future<(String?, String?)> _send(
    String method,
    String path, {
    String? text,
    File? upload,
    XFile? selected,
    File? download,
    String? revision,
    bool create = false,
  }) async {
    final url = root.resolve(path);
    if (url.origin != root.origin || !url.path.startsWith(root.path)) throw const FormatException('远程目录无效');
    final request = await _client.openUrl(method, url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, _authorization);
    if (revision != null) request.headers.set(HttpHeaders.ifMatchHeader, revision);
    if (create) request.headers.set(HttpHeaders.ifNoneMatchHeader, '*');
    if (method == 'PROPFIND') {
      request.headers.set('Depth', '1');
      request.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
      request.write(
        '<propfind xmlns="DAV:"><prop><displayname/><resourcetype/><getcontentlength/><getlastmodified/><getetag/></prop></propfind>',
      );
    } else if (selected != null) {
      request.contentLength = await selected.length();
      request.headers.contentType = ContentType.binary;
      await request.addStream(selected.openRead());
    } else if (upload != null) {
      request.contentLength = await upload.length();
      request.headers.contentType = ContentType('application', 'zip');
      await request.addStream(upload.openRead());
    } else if (text != null) {
      request.headers.contentType = ContentType.json;
      final bytes = utf8.encode(text);
      request.contentLength = bytes.length;
      request.add(bytes);
    } else {
      request.contentLength = 0;
    }
    final response = await request.close().timeout(const Duration(seconds: 45));
    final status = response.statusCode;
    if (method == 'GET' && status == 404 && download == null) {
      await response.drain<void>();
      return (null, null);
    }
    if (status == 412 && create && selected != null) {
      await response.drain<void>();
      throw const FormatException('远程文件已存在，未覆盖');
    }
    if (status == 412) throw const FormatException('远程数据已更新，请重新同步');
    if ((status < 200 || status >= 300) && !(method == 'MKCOL' && status == 405)) {
      throw HttpException('$method HTTP $status');
    }
    final tag = response.headers.value(HttpHeaders.etagHeader);
    final bytes = <int>[];
    var total = 0;
    final sink = download?.openWrite();
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 45))) {
        total += chunk.length;
        if (total > (download == null ? 8 << 20 : 8 << 30)) throw const FormatException('远程文件过大');
        if (sink != null) {
          sink.add(chunk);
          if (total % (4 << 20) < chunk.length) await sink.flush();
        } else if (method == 'GET' || method == 'PROPFIND') {
          bytes.addAll(chunk);
        }
      }
    } finally {
      await sink?.close();
    }
    return (utf8.decode(bytes), tag);
  }

  String path(List<String> names, {bool directory = false}) {
    for (final name in names) {
      if (name.isEmpty ||
          name == '.' ||
          name == '..' ||
          name.length > 512 ||
          RegExp(r'[/\\\x00-\x1f]|%[0-9a-fA-F]{2}').hasMatch(name)) {
        throw const FormatException('无效的远程文件名');
      }
    }
    return names.map(Uri.encodeComponent).join('/') + (directory && names.isNotEmpty ? '/' : '');
  }

  List<Map> children(String xml, List<String> names) {
    final prefix = Uri.decodeComponent(root.resolve(path(names, directory: true)).path);
    final rows = <Map>[];
    for (final entry in davEntries(xml)) {
      String link = entry['href'];
      if (link.startsWith('${root.origin}/')) link = link.substring(root.origin.length);
      if (!link.startsWith(prefix)) continue;
      final name = link.substring(prefix.length).replaceFirst(RegExp(r'/$'), '');
      if (name.isEmpty) continue;
      try {
        path([name]);
      } on FormatException {
        continue;
      }
      final bool folder = entry['directory'];
      final String tag = entry['etag'] ?? '';
      rows.add({
        ...entry,
        'name': name,
        'icon': folder ? 'folder' : 'file',
        'enabled': folder || bookExtensions.contains(name.split('.').last.toLowerCase()),
        'deletable': !folder && _strongTag.hasMatch(tag),
      });
    }
    rows.sort(
      (a, b) => a['directory'] == b['directory']
          ? (a['name'] as String).compareTo(b['name'])
          : a['directory']
          ? -1
          : 1,
    );
    return rows;
  }

  Future<List<String>> backups() async {
    final (xml, _) = await _send('PROPFIND', '');
    return backupNames(xml!);
  }

  Iterable<Map> _archives(String xml) {
    final pattern = RegExp(r'^(?:FunRead-[0-9]+(?:-.+)?|backup(?:\d{4}-\d{2}-\d{2}(?:-.+)?)?)\.zip$');
    return [
      for (final row in children(xml, const []))
        if (row['directory'] == false && pattern.hasMatch(row['name'])) row,
    ];
  }

  List<String> backupNames(String xml) {
    final files = [for (final row in _archives(xml)) row['name'] as String];
    files.sort((a, b) => b.compareTo(a));
    return files;
  }

  (String, int)? newerBackup(String xml, int last) {
    (String, int)? newest;
    for (final row in _archives(xml)) {
      final int modified;
      try {
        modified = HttpDate.parse(row['modified']).millisecondsSinceEpoch;
      } on HttpException {
        continue;
      }
      if (modified - last > Duration.millisecondsPerMinute && (newest == null || modified > newest.$2)) {
        newest = (row['name'] as String, modified);
      }
    }
    return newest;
  }

  Future<bool> uploadLocalBook(Library db, Map book, Future<bool> Function(String, Uri) confirm) async {
    final String url = book['bookUrl'];
    final String name = book['originName'] ?? '';
    path([name]);
    if (book['origin'] != 'loc_book' || !name.contains('.') ||
        !url.endsWith('/book.${name.split('.').last.toLowerCase()}') ||
        await privateBookFile(Directory(db.directoryPath), url) == null) {
      throw const FormatException('请重新关联本地书籍原文件');
    }
    if (!await confirm(name, root.resolve('books/'))) return false;
    final current = await db.book(url);
    final file = await privateBookFile(Directory(db.directoryPath), url);
    if (file == null || current == null ||
        ['origin', 'originName', 'name', 'author'].any((key) => book[key] != current[key])) {
      throw const FormatException('本地书籍已变更，请重新打开');
    }
    await uploadBook(XFile(file.path), name: name);
    return true;
  }

  Future<void> uploadBook(XFile file, {String? name}) async {
    final filename = name ?? file.name;
    final target = path(['books', filename]);
    final ext = filename.split('.').last.toLowerCase();
    if (!filename.contains('.') || !bookExtensions.contains(ext) || !file.name.toLowerCase().endsWith('.$ext')) {
      throw const FormatException('文件名或电子书类型无效');
    }
    if (await file.length() > 8 << 30) throw const FormatException('电子书过大');
    await _send('MKCOL', 'books/');
    await _send('PUT', target, selected: file, create: true);
  }

  Future<void> upload(File file, {String device = ''}) async {
    final suffix = device.isEmpty ? '' : '-$device';
    await _send('PUT', path(['FunRead-${DateTime.now().millisecondsSinceEpoch}$suffix.zip']), upload: file, create: true);
  }

  Future<void> download(String name, File file) async {
    await _send('GET', Uri.encodeComponent(name), download: file);
  }

  Future<void> sync(
    Library db,
    void Function(int, int) progress, {
    String? url,
    bool downloadOnly = false,
    Future<bool> Function(String, int)? confirm,
  }) async {
    final books = progressBooks(await db.books(), url);
    if (books.isEmpty) return;
    if (!downloadOnly) await _send('MKCOL', 'bookProgress/');
    for (final (index, book) in books.indexed) {
      final path = 'bookProgress/${progressFile(book)}';
      final request = _send('GET', path);
      final (remote, tag) = await (downloadOnly ? request.timeout(const Duration(seconds: 6)) : request);
      if (downloadOnly && remote == null) return;
      final plan = await db.syncProgress(book, remote, preview: confirm != null);
      if (confirm != null && plan.first == 'download') {
        if (await confirm(plan[1], plan[2])) await db.syncProgress(book, remote);
      }
      if (!downloadOnly && plan.first == 'upload') {
        if (remote != null && (tag == null || !_strongTag.hasMatch(tag))) {
          throw const FormatException('服务端未返回有效的 ETag，已保留远端进度');
        }
        final String body = plan[1];
        await _send('PUT', path, text: body, revision: tag, create: remote == null);
        await db.syncProgress(book, body);
      }
      progress(index + 1, books.length);
    }
  }
}

Map<String, List<String>> restoredServers(List rows, Iterable<String> existing) {
  final result = <String, List<String>>{};
  for (var row in rows) {
    if (row case {'type': 'WEBDAV', 'name': String name, 'config': String config}) {
      if (config.length > 1024 * 1024) continue;
      try {
        final fields = jsonDecode(config);
        if (fields is! Map) continue;
        row = [name, fields['url'], fields['username'], fields['password']];
      } on FormatException {
        continue;
      }
    }
    if (row case [String name, String address, String user, String password]) {
      final title = name.trim();
      if (title.isEmpty || title.length > 64 || existing.contains(title) || result.containsKey(title)) continue;
      if ([title, address, user].any((text) => text.contains(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]')))) continue;
      try {
        final dav = Dav(address, user, password);
        result[title] = [dav.root.toString(), user, password];
        dav.close();
      } on FormatException {
        continue;
      }
    }
  }
  return result;
}

class BackupScreen extends StatefulWidget {
  final bool remote;
  const BackupScreen({
    this.remote = false,
    required this.colors,
    super.key,
    required this.library,
    required this.directory,
    required this.settings,
    required this.onSettings,
  });
  final Map<String, int> colors;
  final Library library;
  final Directory directory;
  final Map settings;
  final Future<void> Function(Map<String, dynamic>) onSettings;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  static const _groups = {
    '书架与目录': ['books', 'chapters', 'book_groups'],
    '本地书籍文件和目录': ['local'],
    '书源与订阅源': ['book_sources', 'rssSources'],
    '规则、辅助按键和朗读引擎': ['replace_rules', 'txtTocRules', 'dictRules', 'keyboardAssists', 'httpTTS', 'ruleSubs'],
    '书签与收藏': ['bookmarks', 'rssStars'],
    '阅读记录': ['readRecord'],
    '阅读与显示设置': ['settings'],
    '搜索历史': ['search_keywords'],
  };
  late final Set<int> _ignored = {
    if (widget.settings['restoreIgnore'] case final List indices)
      for (final index in indices.whereType<int>())
        if (index >= 0 && index < _groups.length) index,
  };
  Future<void> _exclusions() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (_) => RestoreIgnorePanel(
      items: _groups.keys.toList(),
      initial: List.generate(_groups.length, _ignored.contains),
      save: (index, value) async {
        if (value) {
          _ignored.add(index);
        } else {
          _ignored.remove(index);
        }
        await widget.onSettings({'restoreIgnore': _ignored.toList()});
        if (mounted) setState(() {});
      },
    ),
  );
  static const _serversKey = 'funread.webdav.servers';
  Map<String, dynamic> _servers = {};
  bool _automatic = true;
  late bool _latest = widget.settings['onlyLatestBackup'] != false;
  bool _enhanced = false;
  bool _checkBackups = true;
  String _address = '', _user = '', _password = '', _folder = 'funread', _device = '';
  bool get _configured => _address.isNotEmpty && _user.isNotEmpty && _password.isNotEmpty;
  Dav? _dav;
  bool _busy = true;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (Platform.isAndroid) {
        try {
          final model = await Process.run('/system/bin/getprop', ['ro.product.model']);
          if (model.exitCode == 0) _device = model.stdout.toString().trim();
        } on ProcessException {
          // Device names are optional on restricted systems.
        }
      }
      final saved = await _storage.read(key: _serversKey);
      if (saved != null) _servers = jsonDecode(saved);
      final raw = await _storage.read(key: _key);
      if (!mounted || raw == null) return;
      final settings = jsonDecode(raw);
      _address = settings[0];
      _user = settings[1];
      _password = settings[2];
      _automatic = settings.length >= 4 && settings[3] == true;
      _folder = settings.length > 4 ? settings[4] : '';
      if (settings.length > 5) _device = settings[5];
      _enhanced = settings.length > 6 && settings[6] == true;
      _checkBackups = settings.length > 7 && settings[7] == true;
    } catch (e) {
      _status = '读取账号失败，请检查安全存储';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _dav?.close();
    super.dispose();
  }

  Future<bool> _confirm(bool restore, {bool legacy = false, String destination = ''}) async =>
      (await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(restore ? '合并备份？' : '创建备份？'),
          content: Text(
            restore
                ? '保留现有书籍，跳过已勾选的忽略项。原版 ZIP 不含本地书籍文件，远程书库账号请单独导入。备份可包含书源脚本、字体和图片，恢复设置会替换对应资源，请仅恢复可信文件。'
                : legacy
                ? '导出供原版恢复的网络书架、书源与请求头、规则、订阅、书签、搜索历史、阅读记录和部分设置。不含本地书文件、正文修改和账号。原版恢复时可能覆盖同名记录。文件未加密，请妥善保管。'
                : '$destination包含本地电子书、正文修改、书源规则与请求头、订阅、收藏、书签、搜索历史、阅读记录、显示设置、使用中的字体和背景图片。备份文件未加密，请妥善保管。',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确定')),
          ],
        ),
      )) ==
      true;

  Future<String> _accounts(String path) async {
    var password = await _storage.read(key: _localPasswordKey) ?? '';
    if (!mounted) return '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('导入原版远程书库'),
        scrollable: true,
        content: Column(
          children: [
            const Text('仅使用自己的可信备份。旧格式无法验证完整性。导入前请逐一核对网址，不会自动登录或替换同步账号。'),
            TextFormField(
              initialValue: password,
              decoration: const InputDecoration(labelText: '原版本地备份密码'),
              obscureText: true, autocorrect: false, enableSuggestions: false,
              onChanged: (text) => password = text,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('读取账号')),
        ],
      ),
    );
    if (accepted != true || !mounted) return '';
    final rows = await widget.library.backupAccounts(path, password);
    password = '';
    return _chooseAccounts(rows);
  }

  Future<String> _chooseAccounts(List rows) async {
    final choices = restoredServers(rows, _servers.keys);
    if (!mounted) return '';
    if (choices.isEmpty) return '没有可新增的 HTTPS 书库，同名配置已跳过';
    final selected = <String>{};
    final save = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('仅勾选你信任的服务器'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final entry in choices.entries)
                  CheckboxListTile(
                    title: Text(entry.key),
                    subtitle: Text('${entry.value[0]}\n${entry.value[1]}'),
                    value: selected.contains(entry.key),
                    onChanged: (checked) => update(() {
                      if (checked == true) {
                        selected.add(entry.key);
                      } else {
                        selected.remove(entry.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
            TextButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(dialog, true),
              child: const Text('保存到其他远程书库'),
            ),
          ],
        ),
      ),
    );
    if (save != true || !mounted) return '';
    final updated = {..._servers, for (final name in selected) name: choices[name]!};
    await _storage.write(key: _serversKey, value: jsonEncode(updated));
    _servers = updated;
    return '已保存 ${selected.length} 个远程书库，未更改同步账号';
  }

  Future<String> _restore(Dav? dav, {bool accounts = false, XFile? local}) async {
    String? remote;
    if (dav == null) {
      local ??= await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'FunRead', extensions: ['zip']),
        ],
      );
      if (local == null) return '';
    } else {
      final files = await dav.backups();
      if (!mounted) return '';
      if (files.isEmpty) return '没有远程备份';
      remote = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (context, i) =>
                ListTile(title: Text(files[i]), onTap: () => Navigator.pop(context, files[i])),
          ),
        ),
      );
      if (remote == null) return '';
    }
    if (!mounted || (!accounts && !await _confirm(true))) return '';
    final root = await Directory('${widget.directory.path}/backups').create(recursive: true);
    final stage = await root.createTemp('restore-');
    try {
      final file = File('${stage.path}/copy.zip');
      if (dav == null) {
        await local!.saveTo(file.path);
      } else {
        await dav.download(remote!, file);
      }
      if (!mounted) return '';
      if (accounts) return await _accounts(file.path);
      stopDownloads(widget.library);
      final result = await widget.library.restore(
        file.path,
        exclude: [for (final index in _ignored) ..._groups.values.elementAt(index)],
      );
      final settings = result['settings'] as Map;
      final pending = result['androidLocalPending'];
      final options = pending == null ? portableSettings(settings) : androidSettings(settings);
      var skipped = 0;
      if (pending == null) {
        for (final key in ['dayCover', 'nightCover']) {
          if (options[key] != true) continue;
          try {
            await saveArtwork(File('${widget.directory.path}/$key'), XFile('${stage.path}/$key'));
          } catch (_) {
            options.remove(key);
            skipped++;
          }
        }
      }
      if (pending == null && options['readingStyle'] is Map) {
        final style = options['readingStyle'] as Map;
        final restored = <String, bool>{};
        for (final layout in customFontLayouts(style)) {
          final key = fontKey(layout);
          if (!restored.containsKey(key)) {
            try {
              await saveReaderFont(widget.directory.path, layout, XFile('${stage.path}/$key'));
              restored[key] = true;
            } catch (_) {
              restored[key] = false;
              skipped++;
            }
          }
          if (restored[key] != true) {
            layout.remove('font');
            layout.remove('fontName');
            layout.remove('fontSlot');
          }
        }
        final List styles = style['styles'] ?? const [];
        for (final (index, paper) in styles.indexed) {
          if (paper['image'] != 'custom') continue;
          try {
            final int slot = paper['slot'] ?? index;
            await savePaper(widget.directory.path, slot, XFile('${stage.path}/paper-$slot'));
          } catch (_) {
            paper.remove('image');
            skipped++;
          }
        }
      }
      if (mounted) await widget.onSettings({...options, 'lastBackup': DateTime.now().millisecondsSinceEpoch});
      if (pending != null) {
        return '原版备份已合并，新增 ${result['books']} 本书。网络书籍首次打开时加载目录。'
            '备份中有 $pending 本本地书籍，打开时请选择对应的原文件。未导入账号、字体文件和外部背景图片。';
      }
      return '恢复完成，新增 ${result['books']} 本书${skipped == 0 ? '' : '，跳过 $skipped 个无法载入的字体、封面或背景'}';
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _browse(Dav dav) async {
    var names = <String>[];
    var items = <Map>[];
    var revision = 0;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Future<bool> confirm(String message, String label) async =>
        await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            content: Text(message),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(label)),
            ],
          ),
        ) ==
        true;
    Future<Map?> action(String action, Map data) async {
      if (action != 'load' && data['revision'] != revision) throw const FormatException('目录已变化，请重试');
      final next = [...names];
      final int? index = data['index'];
      final row = index == null || action == 'path' ? null : items[index];
      switch (action) {
        case 'path':
          next.length = index!;
        case 'open':
          if (row!['icon'] == 'up') {
            next.removeLast();
          } else if (row['directory']) {
            next.add(row['name']);
          } else {
            final String name = row['name'];
            final uri = dav.path([...names, name]);
            if (!mounted || !await confirm('$name\n${row['size']} 字节', '下载并加入书架') || !mounted) return null;
            await importPrivateBook(widget.library, widget.directory, name, (path) async {
              await dav._send('GET', uri, download: File(path), revision: row['deletable'] ? row['etag'] : null);
            });
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已加入书架  $name')));
            return null;
          }
        case 'create':
          await dav._send('MKCOL', dav.path([...names, data['name']], directory: true));
        case 'upload':
          final file = await openFile(
            acceptedTypeGroups: [const XTypeGroup(label: '电子书', extensions: bookExtensions)],
          );
          if (file == null) return null;
          if (!bookExtensions.contains(file.name.split('.').last.toLowerCase()) || await file.length() > 8 << 30) {
            throw const FormatException('文件类型或大小不支持');
          }
          await dav._send('PUT', dav.path([...names, file.name]), selected: file, create: true);
        case 'delete':
          if (row!['deletable'] != true || !mounted) return null;
          if (!await confirm("从 WebDAV 永久删除「${row['name']}」？", '删除') || !mounted) return null;
          await dav._send('DELETE', dav.path([...names, row['name']]), revision: row['etag']);
      }
      final (xml, _) = await dav._send('PROPFIND', dav.path(next, directory: true));
      final children = dav.children(xml!, next);
      items = [
        if (next.isNotEmpty) {'icon': 'up', 'name': '..'},
        ...children,
      ];
      names = next;
      return {'path': names, 'revision': ++revision, 'items': items};
    }

    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FileManagerScreen(
          action: action,
          config: {
            'hint': '筛选远程文件',
            'upload': true,
            'create': true,
            'primary': theme.primaryColor.toARGB32(),
            'background': colors.surface.toARGB32(),
            'card': colors.surface.toARGB32(),
            'disabled': theme.disabledColor.toARGB32(),
            'accent': colors.primary.toARGB32(),
            'text': colors.onSurface.toARGB32(),
            'secondary': colors.onSurfaceVariant.toARGB32(),
            'labels': const {'clear': '清空', 'delete': '删除', 'create': '新建文件夹', 'cancel': '取消', 'ok': '确定'},
          },
        ),
      ),
    );
  }

  Future<void> _server(String name, {List<String>? settings, bool browse = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '';
    });
    try {
      final values = browse ? _servers[name] : settings;
      if (values != null) {
        final dav = _dav = Dav(values[0], values[1], values[2]);
        if (browse) {
          await _browse(dav);
          return;
        }
        await dav.backups();
      }
      final updated = {..._servers};
      if (settings == null) {
        updated.remove(name);
      } else {
        updated[name] = settings;
      }
      await _storage.write(key: _serversKey, value: jsonEncode(updated));
      _servers = updated;
      _status = settings == null ? '已移除连接配置' : '已连接并保存书库';
    } catch (error) {
      _status = error is FormatException ? error.message : '书库操作失败，请检查连接和安全存储';
    } finally {
      _dav?.close();
      _dav = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _localCopies() async {
    final directory = await backupDirectory();
    final copies = await directory.list(followLinks: false)
        .where((entry) => entry is File && RegExp(r'^(backup|FunRead-\d+)\.zip$').hasMatch(entry.uri.pathSegments.last))
        .toList();
    copies.sort((a, b) => b.path.compareTo(a.path));
    if (!mounted || copies.isEmpty) return '还没有本地备份';
    final selected = await showModalBottomSheet<FileSystemEntity>(
      context: context,
      showDragHandle: true,
      builder: (dialog) => SafeArea(child: ListView.builder(
        itemCount: copies.length,
        itemBuilder: (_, i) => ListTile(title: Text(copies[i].uri.pathSegments.last),
            onTap: () => Navigator.pop(dialog, copies[i])),
      )),
    );
    if (selected == null || !mounted) return '';
    if (await selected.resolveSymbolicLinks() != selected.path) throw const FileSystemException('备份路径已变化');
    return _restore(null, local: XFile(selected.path));
  }

  Future<void> _run(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = action;
    });
    try {
      final combined = action == '本地和 WebDAV 同时备份';
      final remote = !combined && !action.startsWith('本地') && action != '忘记账号';
      final dav = _dav = remote ? Dav(_address, _user, _password, folder: _folder) : null;
      switch (action) {
        case '远程书库':
          await _browse(dav!);
          _status = '';
        case '保存账号':
          if ((_automatic || _checkBackups) && await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('保存 WebDAV 账号？'),
              content: Text([
                '服务器 ${dav!.root}',
                if (_automatic) '进入或退出阅读页时同步阅读进度。',
                if (_checkBackups) '启动时检查新备份，恢复前会再次询问。',
              ].join('\n')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('取消')),
                TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('确定')),
              ],
            ),
          ) != true) {
            _status = '';
            return;
          }
          if (_folder.isNotEmpty) await dav!._send('MKCOL', '');
          await dav!.backups();
          await _storage.write(key: _key, value: jsonEncode([
            _address, _user, _password, _automatic, _folder, _device, _enhanced, _checkBackups,
          ]));
          _status = '已连接并安全保存账号';
        case '忘记账号':
          await _storage.delete(key: _key);
          if (!mounted) return;
          _user = _password = '';
          _enhanced = false;
          _automatic = false;
          _checkBackups = false;
          _status = '账号已清除';
        case '同步阅读进度':
          await dav!.sync(widget.library, (done, total) {
            if (mounted) setState(() => _status = '同步 $done / $total');
          });
          _status = '同步完成';
        case '本地读取升级前书库':
          _status = await _chooseAccounts(await widget.library.servers());
        case '本地导入原版账号':
          _status = await _restore(null, accounts: true);
        case '本地副本':
          _status = await _localCopies();
        case '本地恢复':
        case '远程恢复':
          _status = await _restore(dav);
        case '本地导出原版 ZIP':
        case '本地分享 ZIP':
        case '本地另存 ZIP':
        case '本地备份':
        case '本地和 WebDAV 同时备份':
        case '远程备份':
          final legacy = action == '本地导出原版 ZIP';
          final keep = action == '本地备份' || combined;
          final destination = [
            if (keep) '保存到应用专属目录 files/FunReadBackups，卸载应用时会被删除。${_latest ? '将替换该目录的 backup.zip。' : ''}',
            if (combined) '同时上传到当前填写的 WebDAV 地址 $_address，子文件夹 $_folder。'
            else if (dav != null) '上传至 ${dav.root}。',
          ].join();
          if (!await _confirm(false, legacy: legacy, destination: destination) || !mounted) {
            _status = '';
            return;
          }
          final path = legacy
              ? await widget.library.backupAndroid(androidBackupSettings(
                  widget.settings,
                  jsonDecode(await rootBundle.loadString('android/app/src/main/assets/defaultData/readConfig.json')),
                ))
              : await widget.library.backup(portableSettings(widget.settings));
          final file = File(path);
          try {
            if (!mounted) return;
            if (keep) {
              final copy = await saveLocalBackup(await backupDirectory(), file, latest: _latest);
              _status = '已保存本地备份 ${copy.uri.pathSegments.last}';
            }
            if (dav != null || combined) {
              try {
                final target = dav ?? (_dav = Dav(_address, _user, _password, folder: _folder));
                await target.upload(file, device: _device);
                _status = keep ? '$_status，已上传 WebDAV' : '上传完成';
              } catch (_) {
                if (!keep) rethrow;
                _status = '$_status，WebDAV 上传失败';
              }
            } else if (action == '本地另存 ZIP') {
              final saved = await FlutterFileDialog.saveFile(params: SaveFileDialogParams(
                sourceFilePath: path, fileName: 'backup.zip', mimeTypesFilter: const ['application/zip'],
              ));
              _status = saved == null ? '' : '已保存备份  $saved';
            } else if (!keep) {
              await SharePlus.instance.share(ShareParams(files: [XFile(path)], title: 'FunRead 备份'));
              _status = '已生成备份';
            }
            if (mounted && (keep || dav != null)) {
              await widget.onSettings({'lastBackup': DateTime.now().millisecondsSinceEpoch});
            }
          } finally {
            await file.parent.delete(recursive: true);
          }
      }
    } catch (error) {
      _status = '操作失败  $error';
    } finally {
      _dav?.close();
      _dav = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(String title, String initial, ValueChanged<String> save, {bool secret = false}) async {
    var draft = initial;
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (value) => draft = value,
          onFieldSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialog, draft), child: const Text('确定')),
        ],
      ),
    );
    if (!mounted || result == null) return;
    final value = secret ? result : result.trim();
    if (value == initial) return;
    setState(() {
      save(value);
      _status = '更改尚未保存，请点「保存账号」验证并保存';
    });
  }

  Widget _category(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
    child: Text(title, style: TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.bold,
        color: Color(widget.colors['accent']!))),
  );

  Widget _row(String title, String summary, VoidCallback? tap, {VoidCallback? hold, Widget? trailing}) =>
      preferenceRow(widget.colors, title, summary, tap, hold: hold, trailing: trailing, busy: _busy,
          titleColor: tap == null ? Theme.of(context).disabledColor : null);

  Widget _field(String key, String fallback, String value, ValueChanged<String> save,
      {String hint = '', bool secret = false}) {
    final title = context.label(key, fallback);
    return _row(title, value.isEmpty ? hint : secret ? '*' * value.length : value,
        () => _edit(title, value, save, secret: secret));
  }

  Future<void> _keepLatest(bool value) async {
    try {
      await widget.onSettings({'onlyLatestBackup': value});
      if (mounted) setState(() => _latest = value);
    } catch (_) {
      if (mounted) setState(() => _status = '保存备份设置失败');
    }
  }

  Widget _toggle(String title, String summary, bool value, ValueChanged<bool>? save) {
    void change(bool next) => setState(() {
      save!(next);
      _status = '更改尚未保存，请点「保存账号」验证并保存';
    });
    return _row(title, summary, save == null ? null : () => change(!value),
        trailing: Switch(value: value, activeThumbColor: Color(widget.colors['accent']!), onChanged: _busy || save == null ? null : change));
  }

  @override
  Widget build(BuildContext context) {
    final label = context.label;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: Color(widget.colors['background']!),
        appBar: widget.remote ? AppBar(title: Text(label('add_remote_book', '远程书籍'))) :
            AppBar(title: Text(label('backup_restore', '备份与恢复')), actions: [
          IconButton(
            icon: const ImageIcon(AssetImage('assets/navigation/help.png')),
            tooltip: label('help', '帮助'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: Text(label('help', '帮助')),
                scrollable: true,
                content: const Text('输入 HTTPS 服务器地址、账号和授权密码，点「保存账号」验证连接。子文件夹留空可直接使用现有目录。更改同步选项后请再次保存。\n\n长按「恢复」选择本地 ZIP。请只恢复可信文件。备份未加密，请妥善保管。'),
                actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('确定'))],
              ),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'log') {
                Navigator.push<void>(context, MaterialPageRoute(
                    builder: (_) => DiagnosticLog(crash: false, log: diagnostics)));
              } else {
                _run(action);
              }
            },
            itemBuilder: (_) => [
              for (final action in ['保存账号', '忘记账号', '远程书库', '同步阅读进度'])
                PopupMenuItem(value: action, enabled: !_busy, child: Text(action)),
              PopupMenuItem(value: 'log', child: Text(label('log', '日志'))),
            ],
          ),
        ]),
        body: SafeArea(child: Column(children: [
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty)
            Padding(padding: const EdgeInsets.all(8), child: SelectableText(_status, maxLines: 3)),
          Expanded(child: ListView(children: [
            if (widget.remote) ...[
              if (_configured) _row('WebDav', _address, () => _run('远程书库')),
            ] else ...[
            _category(label('web_dav_set', 'WebDav 设置')),
            _field('web_dav_url', 'WebDav 服务器地址', _address, (value) {
              _address = value;
              _password = '';
            }, hint: label('web_dav_url_s', '输入你的服务器地址')),
            _field('web_dav_account', 'WebDav 账号', _user, (value) => _user = value,
                hint: label('web_dav_account_s', '输入你的 WebDav 账号')),
            _field('web_dav_pw', 'WebDav 密码', _password, (value) => _password = value,
                hint: label('web_dav_pw_s', '输入你的 WebDav 授权密码'), secret: true),
            _field('sub_dir', '子文件夹', _folder, (value) => _folder = value),
            _field('webdav_device_name', '设备名称', _device, (value) => _device = value),
            _toggle(label('sync_book_progress_t', '同步阅读进度'),
                label('sync_book_progress_s', '进入退出阅读界面时同步阅读进度'),
                _automatic, (value) => _automatic = value),
            _toggle(label('sync_book_progress_plus_t', '同步增强'),
                label('sync_book_progress_plus_s', '返回文字阅读页或网络恢复时检查云端进度，同步新进度会询问'),
                _enhanced, _automatic ? (value) => _enhanced = value : null),
            _category(label('backup_restore', '备份与恢复')),
            _row(label('backup_path', '备份路径'), 'files/FunReadBackups · 点击恢复本地副本', () => _run('本地副本')),
            _row(label('backup', '备份'), label('backup_summary', '本地和 WebDav 一起备份'), () async {
              final choice = await showDialog<String>(
                context: context,
                builder: (dialog) => SimpleDialog(title: Text(label('backup', '备份')), children: [
                  for (final action in [if (_configured) '本地和 WebDAV 同时备份', '本地备份', if (_configured) '远程备份', '本地另存 ZIP', '本地分享 ZIP'])
                    SimpleDialogOption(onPressed: () => Navigator.pop(dialog, action), child: Text(action)),
                ]),
              );
              if (mounted && choice != null) await _run(choice);
            }),
            _row(label('restore', '恢复'), label('restore_summary', '优先从 WebDav 恢复，长按从本地恢复'),
                () => _run(_configured ? '远程恢复' : '本地恢复'), hold: () => _run('本地恢复')),
            _row(label('restore_ignore', '恢复忽略列表'),
                label('restore_ignore_summary', '恢复时忽略一些内容不恢复，方便不同手机配置不同'), _exclusions),
            _row(label('only_latest_backup_t', '仅保留最新备份'),
                label('only_latest_backup_s', '本地备份仅保留最新备份文件'), () => _keepLatest(!_latest),
                trailing: Switch(value: _latest, activeThumbColor: Color(widget.colors['accent']!),
                    onChanged: _busy ? null : _keepLatest)),
            _toggle(label('auto_check_new_backup_t', '自动检查新备份'),
                label('auto_check_new_backup_s', '启动时检查 WebDAV 上是否有更新的备份'),
                _checkBackups, (value) => _checkBackups = value),
            for (final action in ['保存账号', '远程恢复', '本地导出原版 ZIP', '本地导入原版账号', '本地读取升级前书库'])
              _row(action, '', () => _run(action)),
            ],
            IgnorePointer(
              ignoring: _busy,
              child: ServersPanel(
                names: _servers.keys.toList(),
                save: (name, url, user, password) => _server(name, settings: [url, user, password]),
                open: (name) => _server(name, browse: true),
                remove: (name) => _server(name),
              ),
            ),
          ])),
        ])),
      ),
    );
  }
}
