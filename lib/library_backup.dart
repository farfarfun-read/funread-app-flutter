import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';
import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'app_labels.dart';
import 'check_source.dart' show stopSourceChecks;
import 'diagnostics.dart';
import 'direct_link.dart';
import 'link_rule.dart' show coverRuleFields, editCoverRule, restoreDirectLinkRule;
import 'logs.dart' show DiagnosticLog;
import 'file_manager.dart';
import 'export_files.dart' show savedBookFolder, saveSharedBook;
import 'local_backups.dart';
import 'import_files.dart';
import 'local_book_files.dart';
import 'selection_bar.dart';
import 'servers.dart';
import 'library_offline.dart';
import 'manga_settings.dart';
import 'restore_ignore.dart';
import 'reading_settings.dart';
import 'reader_theme.dart';
import 'speech_defaults.dart' show upgradeRestoredSpeech;
import 'api.dart';

part 'remote_books.dart';

const appLanguages = {
  'en': Locale('en'), 'zh': Locale('zh'), 'tw': Locale('zh', 'TW'), 'hk': Locale('zh', 'HK'),
  'ja': Locale('ja'), 'vi': Locale('vi'), 'pt': Locale('pt'), 'es': Locale('es'),
};

String displayMode(Map settings) => settings['themeMode'] ??
    (settings['night'] == true ? '2' : settings['night'] == false ? '1' : '0');

const homePages = ['bookshelf', 'explore', 'rss', 'my'];

String? _legacyBookFolder(String raw) {
  if (raw.length > 8192 || raw.startsWith('//') || raw.contains(RegExp(r'[\x00-\x1f]'))) return null;
  return savedBookFolder(raw.startsWith('/') ? Directory(raw).uri.toString() : raw)?.toString();
}

// CacheActivity kept the last export folder in ACache under Java String.hashCode().
Future<String?> legacyExportBookFolder(Directory data) async {
  final hash = 'exportBookPath'.codeUnits.fold(0, (value, unit) => (value * 31 + unit).toSigned(32));
  try {
    final file = File('${await data.resolveSymbolicLinks()}/cache/ACache/$hash');
    if (!await file.exists() || await file.resolveSymbolicLinks() != file.path || await file.length() > 32768) {
      return null;
    }
    return _legacyBookFolder(await file.readAsString());
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

// LocalConfig is a separate SharedPreferences file. Never copy its password,
// crash state, consent or destructive file-removal flags into preferences.json.
Future<Map<String, dynamic>> legacyLocalPreferences(Directory data) async {
  try {
    final file = File('${await data.resolveSymbolicLinks()}/shared_prefs/local.xml');
    if (!await file.exists() || await file.resolveSymbolicLinks() != file.path || await file.length() > 512 << 10) {
      return {};
    }
    final root = XmlDocument.parse(await file.readAsString()).rootElement;
    if (root.name.local != 'map') return {};
    final local = <String, dynamic>{};
    for (final node in root.childElements) {
      final key = node.getAttribute('name');
      final value = node.getAttribute('value') ?? '';
      switch ((node.name.local, key)) {
        case ('int', 'readRecordSort'):
          final sort = int.tryParse(value);
          if (sort != null && sort >= 0 && sort <= 2) local['recordSort'] = sort;
        case ('long', 'lastBackup'):
          final date = int.tryParse(value);
          if (date != null && date > 0 && date <= DateTime.now().millisecondsSinceEpoch) local['lastBackup'] = date;
        case ('int', 'backupHelpVersion') || ('int', 'bookSourceHelpVersion') ||
            ('int', 'webDavBookHelpVersion') || ('int', 'ruleHelpVersion'):
          if ((int.tryParse(value) ?? 0) >= 1) local[key!] = 1;
        case ('boolean', 'firstBackup') || ('boolean', 'firstOpenBookSources') || ('boolean', 'firstOpenWebDavBook'):
          if (value == 'false') {
            final name = switch (key) {
              'firstBackup' => 'backupHelpVersion',
              'firstOpenBookSources' => 'bookSourceHelpVersion',
              _ => 'webDavBookHelpVersion',
            };
            local[name] = 1;
          }
        case ('int', 'readHelpVersion') || ('int', 'readMenuHelpVersion'):
          if ((int.tryParse(value) ?? 0) >= 1) local[key == 'readHelpVersion' ? 'readHelp' : 'readMenuHelp'] = true;
        case ('boolean', 'firstRead') || ('boolean', 'firstReadMenu'):
          if (value == 'false') local[key == 'firstRead' ? 'readHelp' : 'readMenuHelp'] = true;
      }
    }
    return local;
  } on FileSystemException {
    return {};
  } on FormatException {
    return {};
  }
}

Future<Map<String, bool>> legacyRestorePreferences(Directory data) async {
  try {
    final file = File('${await data.resolveSymbolicLinks()}/files/restoreIgnore.json');
    if (!await file.exists() || await file.resolveSymbolicLinks() != file.path || await file.length() > 8192) {
      return {};
    }
    return restoreFlags(jsonDecode(await file.readAsString()));
  } on FileSystemException {
    return {};
  } on FormatException {
    return {};
  }
}

const _legacyArtwork = {
  'welcomeImagePath': 'welcome-day', 'welcomeImagePathDark': 'welcome-night',
  'defaultCover': 'dayCover', 'defaultCoverDark': 'nightCover',
};

// v1.3.1 writes both kinds of images to externalFilesDir/covers, falling back to filesDir.
Future<Map<String, bool>> migrateLegacyArtwork(
  Directory support, Directory? external, Map<String, String> paths,
) async {
  final covers = <String, bool>{};
  for (final slot in _legacyArtwork.values) {
    final path = paths[slot];
    if (path == null) continue;
    final name = path.split('/').last;
    if (!RegExp(r'^[0-9a-f]{32}\.[^./\\\x00-\x1f]*$').hasMatch(name)) continue;
    if (![support, ?external].any((dir) => path == '${dir.path}/covers/$name')) continue;
    try {
      final source = File(path);
      // Scoped storage may hide ancestors of the platform-provided root.
      // Check both components below it without following either link.
      final folder = await FileSystemEntity.type(source.parent.path, followLinks: false);
      if (folder != FileSystemEntityType.directory ||
          await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) {
        continue;
      }
      final cover = slot.endsWith('Cover');
      final dir = cover ? Directory('${support.parent.path}/databases') : support;
      if (cover) {
        await dir.create();
        if (await dir.resolveSymbolicLinks() != '${await support.parent.resolveSymbolicLinks()}/databases') continue;
      }
      final target = File('${dir.path}/$slot');
      if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound ||
          await FileSystemEntity.type('${target.path}.tmp', followLinks: false) != FileSystemEntityType.notFound) {
        continue;
      }
      await saveArtwork(target, XFile(path));
      if (cover) covers[slot] = true;
    } on Exception catch (error, stack) {
      diagnostics.record('导入旧版图片 $slot', error, stack);
    }
  }
  return covers;
}

Map<String, dynamic> androidPreferences(String xml, {
  Map configs = const {}, bool local = false, Map<String, String>? artwork,
}) {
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
      case 'long' when name == 'remoteServerId':
        values[name] = int.tryParse(value);
      case 'string' when local && _legacyArtwork.containsKey(name):
        artwork?[_legacyArtwork[name]!] = node.innerText;
      case 'string' when local && const ['defaultBookTreeUri', 'importBookPath', 'exportBookPath'].contains(name):
        values[name] = _legacyBookFolder(node.innerText);
      case 'string' when const ['mangaFooterConfig', 'mangaColorFilter', 'doubleHorizontalPage', 'screenOrientation', 'keep_light', 'language', 'themeMode', 'defaultHomePage', 'progressBarBehavior', 'prevKeyCodes', 'nextKeyCodes', 'appTtsEngine', 'bookImportFileName', 'bookExportFileName', 'episodeExportFileName', 'exportCharset', 'searchGroup', 'searchScope'].contains(name):
        values[name] = node.innerText;
    }
  }
  return {
    ...androidSettings({...values, ...configs}),
    // BackupConfig excludes device paths and wake locks from export and restore.
    if (local)
      for (final key in ['defaultBookTreeUri', 'importBookPath', 'exportBookPath'])
        if (values[key] is String) key: values[key],
    if (local)
      for (final key in ['webServiceWakeLock', 'readAloudWakeLock', 'audioPlayWakeLock'])
        if (values[key] is bool) key: values[key],
  };
}

const _androidHome = {
  'showMangaUi': 'showMangaUi',
  'mangaPreDownloadNum': 'mangaPreDownloadNum',
  'mangaSpeed': 'mangaAutoPageSpeed',
  'mangaThreshold': 'mangaEInkThreshold',
  'mangaColor': 'mangaColorFilter',
  'mangaFooter': 'mangaFooterConfig',
  'fontScale': 'fontScale',
  'transparentStatusBar': 'transparentStatusBar',
  'immNavigationBar': 'immNavigationBar',
  'barElevation': 'barElevation',
  'autoRefresh': 'auto_refresh',
  'remoteServerId': 'remoteServerId',
  'autoCheckNewBackup': 'autoCheckNewBackup',
  'onlyLatestBackup': 'onlyLatestBackup',
  'precisionSearch': 'precisionSearch',
  'openBookInfoByClickTitle': 'openBookInfoByClickTitle',
  'batchChangeSourceDelay': 'batchChangeSourceDelay',
  'showAddToShelfAlert': 'showAddToShelfAlert',
  'loadCoverOnlyWifi': 'loadCoverOnlyWifi',
  'useDefaultCover': 'useDefaultCover',
  'coverShowName': 'coverShowName',
  'coverShowAuthor': 'coverShowAuthor',
  'coverShowNameN': 'coverShowNameN',
  'coverShowAuthorN': 'coverShowAuthorN',
  'exportUseReplace': 'exportUseReplace',
  'exportNoChapterName': 'exportNoChapterName',
  'exportPictureFile': 'exportPictureFile',
  'enableCustomExport': 'enableCustomExport',
  'bookImportFileName': 'bookImportFileName',
  'localBookImportSort': 'localBookImportSort',
  'bookExportFileName': 'bookExportFileName',
  'episodeExportFileName': 'episodeExportFileName',
  'exportCharset': 'exportCharset',
  'exportType': 'exportType',
  'webDavCacheBackup': 'webDavCacheBackup',
  'parallelExportBook': 'parallelExportBook',
  'importKeepName': 'importKeepName',
  'importKeepGroup': 'importKeepGroup',
  'importKeepEnable': 'importKeepEnable',
  'recordLog': 'recordLog',
  'antiAlias': 'antiAlias',
  'replaceEnableDefault': 'replaceEnableDefault',
  'autoClearExpired': 'autoClearExpired',
  'ignoreAudioFocus': 'ignoreAudioFocus',
  'pauseReadAloudWhilePhoneCalls': 'pauseReadAloudWhilePhoneCalls',
  'mediaButtonOnExit': 'mediaButtonOnExit',
  'readAloudByMediaButton': 'readAloudByMediaButton',
  'webPort': 'webPort',
  'threadCount': 'threadCount',
  'bitmapCacheSize': 'bitmapCacheSize',
  'imageRetainNum': 'imageRetainNum',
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
  'saveTabPosition': 'saveTabPosition',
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
  'streamReadAloudAudio': 'streamReadAloudAudio',
  'mediaButtonPerNext': 'mediaButtonPerNext',
  'systemMediaControlCompatibilityChange': 'systemMediaControlCompatibilityChange',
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
    'xml': androidConfig(settings, layout: true),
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
    if (androidMangaFlags.keys.any((key) => values[key] is bool)) 'mangaFlags': mangaOptions(values),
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
  final excluded = layout ? _preferenceExclusions(settings) : const <String>{};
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
    if (values['mangaFlags'] case final int flags)
      for (final entry in androidMangaFlags.entries) entry.key: flags & entry.value != 0,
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
      if (value == null || excluded.contains(entry.key)) continue;
      if (value is String) {
        xml.element('string', attributes: {'name': entry.key}, nest: value);
      } else {
        final tag = value is bool ? 'boolean' : entry.key == 'remoteServerId' ? 'long' : 'int';
        xml.element(tag, attributes: {'name': entry.key, 'value': '$value'});
      }
    }
  });
  return xml.buildDocument().toXmlString();
}

// These indices belong to earlier Flutter releases, independently of Android's named preferences.
const _restoreTables = {
  '书架与目录': ['books', 'chapters', 'book_groups'],
  '本地书籍文件和目录': ['local'],
  '书源与订阅源': ['book_sources', 'rssSources'],
  '规则、辅助按键和朗读引擎': ['replace_rules', 'txtTocRules', 'dictRules', 'keyboardAssists', 'httpTTS', 'ruleSubs'],
  '书签与收藏': ['bookmarks', 'rssStars'],
  '阅读记录': ['readRecord'],
  '阅读与显示设置': ['settings'],
  '搜索历史': ['search_keywords'],
};

Set<int> _ignoredTables(Map settings) => {
  if (settings['restoreIgnore'] case final List indices)
    for (final index in indices.whereType<int>())
      if (index >= 0 && index < _restoreTables.length) index,
};

Set<String> _preferenceExclusions(Map settings) {
  final flags = restoreFlags(settings['restoreIgnoreConfig']);
  final plan = backupPlan([for (final entry in flags.entries) if (entry.value) entry.key]);
  return {
    ...(plan['excluded'] as List).cast<String>(),
    if (plan['read'] == true) 'readConfig',
    if (plan['local'] == true) 'local',
    if (flags['themeConfig'] == true) 'themeConfig',
    if (flags['coverConfig'] == true) 'coverConfig',
  };
}

Set<String> restoreExclusions(Map settings) => {
  ..._preferenceExclusions(settings),
  for (final index in _ignoredTables(settings)) ..._restoreTables.values.elementAt(index),
};

Map<String, dynamic> restoredSettings(Map raw, Map current, Set<String> excluded, {required bool android}) {
  if (excluded.contains('settings')) return {};
  final options = android ? androidSettings(raw) : portableSettings(raw);
  for (final entry in _androidHome.entries) {
    if (excluded.contains(entry.value)) options.remove(entry.key);
  }
  if (excluded.contains('themeMode')) options..remove('themeMode')..remove('night');
  if (excluded.contains('themeConfig')) options..remove('dayPalette')..remove('nightPalette');
  if (excluded.contains('coverConfig')) options..remove('dayCover')..remove('nightCover');
  if (excluded.contains('readConfig')) {
    options.remove('fontSize');
    final style = options.remove('readingStyle');
    if (style is Map) {
      // Android stores playback, brightness and other independent preferences outside readConfig.json.
      final updates = {
        for (final entry in _androidReading.entries)
          if (!excluded.contains(entry.value) && style.containsKey(entry.key) &&
              (!android || raw.containsKey(entry.value))) entry.key: style[entry.key],
      };
      final Map previous = current['readingStyle'] ?? const {};
      // The system typeface is an independent preference. A custom font still takes precedence.
      if (style.containsKey('systemFont') || style.containsKey('font') && style['font'] != 3) {
        final family = systemTypeface(style);
        if (previous['font'] != 3) updates['font'] = family;
        if (previous['font'] == 3 || previous.containsKey('systemFont')) updates['systemFont'] = family;
      }
      if (updates.isNotEmpty) options['readingStyle'] = {...previous, ...updates};
    }
  }
  return options;
}

Map<String, dynamic> portableSettings(Map values) => {
  if (values['remoteServerId'] case final int id when id >= -1) 'remoteServerId': id == 0 ? -1 : id,
  if (values['checkSource'] case final Map checks) 'checkSource': sourceChecks(checks),
  if (_portableSourceOptions(values['changeSource'] is Map ? values['changeSource'] : const {})
      case final source when source.isNotEmpty) 'changeSource': source,
  if (exportEncoding(values['exportCharset']) case final String encoding) 'exportCharset': encoding,
  if (values['exportType'] case final int type when type == 0 || type == 1) 'exportType': type,
  if (values['batchChangeSourceDelay'] case final int delay when delay >= 0 && delay <= 9999)
    'batchChangeSourceDelay': delay,
  if (values['localBookImportSort'] case final int sort when sort >= 0 && sort <= 2) 'localBookImportSort': sort,
  for (final key in ['bookImportFileName', 'bookExportFileName', 'episodeExportFileName'])
    if (values[key] case final String rule when rule.length <= 4096 &&
      !rule.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) key: rule,
  if (values['barElevation'] case final int elevation when elevation >= 0 && elevation <= 32) 'barElevation': elevation,
  if (values['fontScale'] case final int scale when scale == 0 || (scale >= 8 && scale <= 16)) 'fontScale': scale,
  if (values['webPort'] case final int port when port >= 1024 && port <= 65530) 'webPort': port,
  if (values['sourceEditMaxLine'] case final int lines when lines >= 10 && lines <= 2147483647) 'sourceEditMaxLine': lines,
  if (values['bitmapCacheSize'] case final int mb when mb >= 1 && mb <= 1024) 'bitmapCacheSize': mb,
  if (values['imageRetainNum'] case final int count when count >= 0 && count <= 999) 'imageRetainNum': count,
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
    'autoCheckNewBackup',
    'onlyLatestBackup',
    'fast',
    'night',
    'unread',
    'waitCount',
    'time',
    'record',
    'precisionSearch',
    'openBookInfoByClickTitle',
    'showAddToShelfAlert',
    'loadCoverOnlyWifi',
    'useDefaultCover',
    'coverShowName',
    'coverShowAuthor',
    'coverShowNameN',
    'coverShowAuthorN',
    'exportUseReplace',
    'exportNoChapterName',
    'exportPictureFile',
    'webDavCacheBackup',
    'parallelExportBook',
    'enableCustomExport',
    'importKeepName',
    'importKeepGroup',
    'importKeepEnable',
    'recordLog',
    'antiAlias',
    'replaceEnableDefault',
    'autoClearExpired',
    'ignoreAudioFocus',
    'pauseReadAloudWhilePhoneCalls',
    'mediaButtonOnExit',
    'readAloudByMediaButton',
    'dayCover',
    'nightCover',
    'transparentStatusBar',
    'immNavigationBar',
    'autoRefresh',
    'defaultToRead',
    'showDiscovery',
    'showRss',
    'showMangaUi',
    'customWelcome',
    'dayTitle',
    'nightTitle',
    'dayLogo',
    'nightLogo',
  ])
    if (values[key] is bool) key: values[key],
  if (homePages.contains(values['defaultHomePage'])) 'defaultHomePage': values['defaultHomePage'],
  for (final entry in const {'sort': 5, 'layout': 4, 'recordSort': 2, 'saveTabPosition': 70}.entries)
    if (values[entry.key] case final int value when value >= 0 && value <= entry.value) entry.key: value,
  if (values['mangaFlags'] case final int flags when flags >= 0 && flags < 1024)
    'mangaFlags': flags & savedMangaFlags,
  if (values['mangaPreDownloadNum'] case final int count when count >= 0 && count <= 9999)
    'mangaPreDownloadNum': count,
  if (values['mangaFooter'] case final String data) 'mangaFooter': mangaFooterJson(mangaFlags(data)),
  if (values['mangaColor'] case final String data) 'mangaColor': mangaColorJson(mangaColors(data)),
  if (values['mangaSpeed'] case final int speed when speed >= 1 && speed <= 9999) 'mangaSpeed': speed,
  if (values['mangaThreshold'] case final int level when level >= 0 && level <= 255) 'mangaThreshold': level,
  if (values['readingStyle'] case final Map style) 'readingStyle': readingSettings(style),
  if (values['fontSize'] case final num value when value >= 5 && value <= 50) 'fontSize': value.toDouble(),
};

const _storage = FlutterSecureStorage();
const _key = 'funread.webdav';
const _localPasswordKey = 'funread.localPassword';
const _serversKey = 'funread.webdav.servers';
const _uploadNotice = '超过一天未备份时，自动上传书架、书签、阅读记录、搜索历史、规则及设置。规则可能包含私密信息。不会上传本地书文件或已保存的 WebDAV 账号。';

Future<String> _deviceName() async {
  if (Platform.isAndroid) {
    try {
      final model = await Process.run('/system/bin/getprop', ['ro.product.model']);
      if (model.exitCode == 0) return model.stdout.toString().trim();
    } on ProcessException {
      // Device names are optional on restricted systems.
    }
  }
  return '';
}

Future<Map> _androidSettingsForBackup(Map settings) async {
  final defaults = await rootBundle.loadString('android/app/src/main/assets/defaultData/readConfig.json');
  return androidBackupSettings(settings, jsonDecode(defaults))..['localProgress'] = true;
}

Future<int?> automaticBackup(Library db, Map settings, DateTime at) async {
  final now = at.millisecondsSinceEpoch;
  if (now - (settings['lastBackup'] as int? ?? 0) <= Duration.millisecondsPerDay) return null;
  String? raw;
  String? device;
  Dav? dav;
  try {
    try {
      raw = await _storage.read(key: _key);
      if (raw != null) {
        final account = Dav._readerAccount(raw);
        if (account.length > 5 && account[5] is String) device = account[5];
        // Neither progress sync nor update checks authorize uploading an archive.
        if (account.length > 8 && account[8] == true) dav = Dav.saved(account);
      }
    } catch (_, stack) {
      diagnostics.record('自动备份', const FormatException('无法读取账号，仅备份到本地'), stack);
    }
    final name = dailyBackupName(at, device ?? await _deviceName());
    if (dav != null) {
      try {
        if ((await dav.backups().timeout(const Duration(seconds: 10))).contains(name)) return now;
      } catch (_, stack) {
        diagnostics.record('自动备份', const FormatException('云端目录不可用，仅备份到本地'), stack);
        dav.close();
        dav = null;
      }
    }
    // The Android archive excludes local book files, chapter caches and saved accounts.
    final archive = File(await db.backupAndroid(await _androidSettingsForBackup(settings)));
    try {
      final latest = settings['onlyLatestBackup'] != false;
      final copy = await saveLocalBackup(await backupDirectory(automatic: true), archive, latest: latest, historyName: name);
      try {
        if (await selectedBackupFolder() case final folder?) {
          await copyBackupToFolder(copy, folder, latest: latest, automatic: true);
        }
      } catch (_, stack) {
        diagnostics.record('自动备份', const FileSystemException('所选目录保存失败，已保留应用专属副本'), stack);
      }
      if (dav != null) {
        try {
          if (await _storage.read(key: _key) == raw) {
            await dav._send('PUT', dav.path([name]), upload: archive, create: true);
          }
        } catch (_, stack) {
          diagnostics.record('自动备份', const FormatException('云端上传失败，已保留本地副本'), stack);
        }
      }
    } finally {
      await archive.parent.delete(recursive: true);
    }
    return now;
  } finally {
    dav?.close();
  }
}

// The export uses saved credentials only. Never merge these transient values into portable settings.
Future<String> exportAndroidBackup(Library db, Map settings, {bool includeAccounts = false}) async {
  if (!includeAccounts) return db.backupAndroid(settings);
  final password = await _storage.read(key: _localPasswordKey);
  if (password == null || password.trim().isEmpty) throw const FormatException('请先设置本地密码');
  final sync = await _storage.read(key: _key);
  final saved = await _storage.read(key: _serversKey);
  final accounts = <String, Object>{'password': password};
  var xml = settings['xml'];
  try {
    if (sync != null) {
      final List row = jsonDecode(sync);
      Dav.saved(row).close();
      final config = XmlDocument.parse(xml);
      for (final (key, value) in [
        ('web_dav_url', row[0]), ('web_dav_account', row[1]), ('webDavDir', row.length > 4 ? row[4] : ''),
      ]) {
        config.rootElement.children.add(XmlElement(XmlName.parts('string'), [XmlAttribute(XmlName.parts('name'), key)], [XmlText(value)]));
      }
      xml = config.toXmlString();
      accounts['syncPassword'] = row[2];
    }
    if (saved != null) {
      final servers = Map<String, List<dynamic>>.from(jsonDecode(saved));
      remoteServerIds(servers);
      if (servers.isNotEmpty) {
        accounts['servers'] = [
          for (final (index, entry) in servers.entries.indexed)
            {
              'id': entry.value[3], 'name': entry.key, 'type': 'WEBDAV', 'sortNumber': index,
              'config': jsonEncode({'url': entry.value[0], 'username': entry.value[1], 'password': entry.value[2]}),
            },
        ];
      }
    }
  } catch (_) {
    throw const FormatException('已保存的账号配置无效，未导出');
  }
  if (accounts.length == 1) throw const FormatException('没有已保存的账号');
  return db.backupAndroid({...settings, 'xml': xml, 'androidAccounts': accounts});
}

Future<void> editBackupPassword(BuildContext context, Map colors, {bool firstOpen = false}) async {
  var password = '';
  final save = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialog) => readerAlert(
      colors, dialog.label('set_local_password', '设置本地密码'),
      Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 9),
          child: Text(dialog.label('set_local_password_summary', '本地密码用来对备份的敏感信息加密和解密,如需在不同设备之间同步,本地密码需一致.')),
        ),
        TextField(
          obscureText: true, autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false,
          style: const TextStyle(fontSize: 18, letterSpacing: 0),
          decoration: InputDecoration(
            hintText: 'password', isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 4),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(colors['accent'] ?? colors['primary']))),
          ),
          onChanged: (value) => password = value,
          onSubmitted: (value) {
            if (value.isNotEmpty) Navigator.pop(dialog, true);
          },
        ),
      ]),
      [
        if (!firstOpen) TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: Text(dialog.label('local_password_clear', '清除密码'))),
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('cancel', '取消'))),
        TextButton(onPressed: () {
          Navigator.pop(dialog, password.isNotEmpty ? true : null);
        }, child: Text(MaterialLocalizations.of(dialog).okButtonLabel)),
      ], opening: true, contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
    ),
  );
  if (save == null) return;
  try {
    if (save) {
      await _storage.write(key: _localPasswordKey, value: password);
    } else {
      await _storage.delete(key: _localPasswordKey);
    }
    if (context.mounted) {
      final result = save ? context.label('local_password_saved', '本地密码已保存') : context.label('local_password_cleared', '本地密码已清除');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.label('secure_storage_error', '安全存储不可用'))));
    }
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

StreamSubscription<bool>? onReaderReconnect(VoidCallback check, ValueChanged<String> report) {
  if (!Platform.isAndroid) return null;
  return Connectivity().onConnectivityChanged
      .map((networks) => networks.any((entry) => entry != ConnectivityResult.none))
      .distinct().skip(1).listen((online) {
        if (online) check();
      }, onError: (Object error) => report('网络状态不可用'));
}

Future<bool> resumeReadingProgress(
  BuildContext context, Library db, String url, bool Function() current,
) async {
  var accepted = false;
  await syncSavedBook(db, url, opening: true, resumed: true, current: current, confirm: (chapter, position) async {
    if (!context.mounted || !current()) return false;
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        content: Text('远端进度在「$chapter」位置 $position，比本地更靠前。使用远端进度继续阅读？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.label('cancel', '取消'))),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(dialog.label('ok', '确定'))),
        ],
      ),
    );
    accepted = choice == true && current();
    return accepted;
  });
  return accepted && current();
}

Future<void> pauseReadingProgress(
  Library db, String url, Future<void> writes, bool Function() current,
) async {
  try {
    await writes;
    if (current()) await syncSavedBook(db, url, opening: false, current: current);
  } catch (_, stack) {
    diagnostics.record('自动同步', const FormatException('未能上传阅读进度，已保留本地进度'), stack);
  }
}

Future<void> syncSavedBook(Library db, String url, {
  required bool opening,
  bool resumed = false,
  bool Function()? current,
  Future<bool> Function(String, int)? confirm,
}) async {
  final raw = await _storage.read(key: _key);
  if (raw == null) return;
  final account = Dav._readerAccount(raw);
  if (account[3] != true || (resumed && (account.length < 7 || account[6] != true))) return;
  Future<bool> valid() async {
    if (raw != await _storage.read(key: _key)) throw const FormatException('WebDAV 账号已变更，请重新同步');
    return current?.call() ?? true;
  }
  final dav = Dav.saved(account);
  try {
    if (opening) {
      await dav.sync(db, (_, _) {}, url: url, downloadOnly: true,
          current: valid, confirm: confirm ?? (_, _) async => false);
    } else {
      // Background and exit can only publish a newer local position, never download.
      await dav.readerProgress(db, url, ProgressDirection.sync, current: valid,
          confirm: (_, _) async => false).timeout(const Duration(seconds: 6));
    }
  } finally {
    dav.close();
  }
}

// A restore prompt is valid for this account and this server revision only.
// Keep the connection details in memory and out of preferences and logs.
class BackupCandidate {
  const BackupCandidate._(this.name, this.modified, this._directory, this._username, this._revision);
  final String name;
  final int modified;
  final Uri _directory;
  final String _username;
  final String? _revision;
  (String, int) get selection => (name, modified);
}

Future<(String, int)?> checkSavedBackups(int last, {bool enabled = true}) async =>
    (await pendingBackup(last, enabled: enabled))?.selection;

Future<BackupCandidate?> pendingBackup(int last, {bool enabled = true}) async {
  if (!enabled) return null;
  final raw = await _storage.read(key: _key);
  if (raw == null) return null;
  final account = jsonDecode(raw);
  if (account is! List || account.length < 8 || account[7] != true) return null;
  final dav = Dav.saved(account);
  try {
    final (xml, _) = await dav._send('PROPFIND', '').timeout(const Duration(seconds: 10));
    return dav.backupCandidate(xml!, last);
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

  static List _readerAccount(String raw) {
    try {
      final account = jsonDecode(raw);
      if (account is! List || account.length < 3 || account.take(3).any((v) => v is! String) ||
          account.length > 4 && account[4] is! String) {
        throw const FormatException();
      }
      // Accounts saved before the sync switch have no automatic network permission.
      return account.length == 3 ? [...account, false] : account;
    } on FormatException {
      // Never include the stored credentials from a JSON parse error.
      throw const FormatException('请重新保存 WebDAV 账号');
    }
  }

  static Future<bool> hasReaderAccount() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return false;
      Dav.saved(_readerAccount(raw)).close();
      return true;
    } on Exception {
      // An unavailable key store must not prevent offline reading.
      return false;
    }
  }

  static Future<String?> savedReaderProgress(Library db, String url, ProgressDirection direction, {
    required bool Function() current, required Future<bool> Function(String, int) confirm,
  }) async {
    final raw = await _storage.read(key: _key);
    if (raw == null) throw const FormatException('请先在备份与恢复中保存 WebDAV 账号');
    final account = _readerAccount(raw);
    if (account[3] != true) {
      throw const FormatException('请先开启同步阅读进度');
    }
    final dav = Dav.saved(account);
    try {
      return await dav.readerProgress(db, url, direction, confirm: confirm, current: () async {
        if (raw != await _storage.read(key: _key)) throw const FormatException('WebDAV 账号已变更，请重新同步');
        return current();
      });
    } finally {
      dav.close();
    }
  }

  Future<String?> readerProgress(Library db, String url, ProgressDirection direction, {
    required Future<bool> Function() current, required Future<bool> Function(String, int) confirm,
  }) async {
    final book = progressBooks(await db.books(), url).singleOrNull;
    if (book == null) throw const FormatException('书籍已不在书架中');
    if (!await current()) return null;
    final path = 'bookProgress/${progressFile(book)}';
    final (remote, tag) = await _send('GET', path);
    final plan = await db.syncProgress(book, remote, preview: true, direction: direction);
    if (!await current()) return null;
    if (plan.first == 'download') {
      if (direction == ProgressDirection.overwrite) throw const FormatException('无法生成本地阅读进度');
      if (plan[3] == true) {
        if (!await confirm(plan[1], plan[2]) || !await current()) return null;
        // A confirmation applies only to the progress shown to the reader.
        if (await _send('GET', path) != (remote, tag)) throw const FormatException('远程数据已更新，请重新同步');
      }
      if (!await current()) return null;
      final result = await db.syncProgress(book, remote, direction: direction);
      return result.first;
    }
    if (plan.first != 'upload') return plan.first;
    if (direction == ProgressDirection.pull) throw const FormatException('无法拉取云端阅读进度');
    if (remote != null && (tag == null || !_strongTag.hasMatch(tag))) {
      throw const FormatException('服务端未返回有效的 ETag，已保留远端进度');
    }
    if (direction == ProgressDirection.overwrite &&
        (!await confirm(book['durChapterTitle'] ?? '', book['durChapterPos']) || !await current())) {
      return null;
    }
    final fresh = progressBooks(await db.books(), url).singleOrNull;
    if (fresh == null || const ['origin', 'name', 'author', 'type', 'syncTime', 'durChapterIndex',
        'durChapterTitle', 'durChapterPos', 'durChapterTime'].any((key) => book[key] != fresh[key])) {
      throw const FormatException('阅读进度已变更，请重新同步');
    }
    if (!await current()) return null;
    if (remote == null) await _send('MKCOL', 'bookProgress/');
    if (!await current()) return null;
    final String body = plan[1];
    await _send('PUT', path, text: body, revision: tag, create: remote == null);
    await db.syncProgress(book, body);
    return 'upload';
  }

  Dav(String url, String username, String password, {String folder = ''})
    : _username = username, _authorization = 'Basic ${base64Encode(utf8.encode('$username:$password'))}' {
    final base = _address(url, username, password);
    root = folder.isEmpty ? base : base.resolve(path([folder], directory: true));
  }

  static final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');
  static Uri _address(String url, String username, String password) {
    final base = Uri.tryParse(url.endsWith('/') ? url : '$url/');
    if (base == null || _controls.hasMatch(url) || base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment) {
      throw const FormatException('请输入不含账号和查询参数的 HTTPS 目录地址');
    }
    if (username.isEmpty || username.contains(':') || _controls.hasMatch(username) || password.isEmpty) {
      throw const FormatException('请填写账号和密码');
    }
    return base;
  }

  late final Uri root;
  final String _username, _authorization;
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
          _controls.hasMatch(name) ||
          RegExp(r'[/\\]|%[0-9a-fA-F]{2}').hasMatch(name)) {
        throw const FormatException('无效的远程文件名');
      }
    }
    return names.map(Uri.encodeComponent).join('/') + (directory && names.isNotEmpty ? '/' : '');
  }

  List<Map> _children(String xml, List<String> names) {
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
    return rows;
  }

  List<Map> children(String xml, List<String> names) {
    final rows = _children(xml, names);
    rows.sort(
      (a, b) => a['directory'] == b['directory']
          ? (a['name'] as String).compareTo(b['name'])
          : a['directory']
          ? -1
          : 1,
    );
    return rows;
  }

  Future<List<RemoteFile>> remoteBooks(List<String> names) async {
    final (xml, _) = await _send('PROPFIND', path(names, directory: true));
    final seen = <String>{};
    return [
      for (final entry in _children(xml!, names))
        if ((entry['directory'] || bookFilename(entry['name'])) && seen.add(entry['name'])) RemoteFile.fromDav(entry),
    ];
  }

  Future<void> downloadBook(List<String> names, RemoteFile row, File target) async {
    if (row.folder || !bookFilename(row.name) || row.size > 8 << 30 ||
        row.revision != null && !_strongTag.hasMatch(row.revision!)) {
      throw const FormatException('远程文件无效或过大');
    }
    await _send('GET', path([...names, row.name]), download: target, revision: row.revision);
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

  (String, int)? newerBackup(String xml, int last) => backupCandidate(xml, last)?.selection;

  BackupCandidate? backupCandidate(String xml, int last) {
    BackupCandidate? newest;
    for (final row in _archives(xml)) {
      final int modified;
      try {
        modified = HttpDate.parse(row['modified']).millisecondsSinceEpoch;
      } on HttpException {
        continue;
      }
      if (modified - last > Duration.millisecondsPerMinute && (newest == null || modified > newest.modified)) {
        newest = BackupCandidate._(row['name'], modified, root, _username, row['deletable'] ? row['etag'] : null);
      }
    }
    return newest;
  }

  Future<void> downloadCheckedBackup(BackupCandidate selected, File target) async {
    if (root != selected._directory || _username != selected._username) {
      throw const FormatException('账号已变更，请重新检查备份');
    }
    final (xml, _) = await _send('PROPFIND', '');
    final match = _archives(xml!).where((row) => row['name'] == selected.name).singleOrNull;
    if (match == null || HttpDate.parse(match['modified']).millisecondsSinceEpoch != selected.modified ||
        selected._revision != null && match['etag'] != selected._revision) {
      throw const FormatException('远程备份已变化，请重新选择');
    }
    await _send('GET', path([selected.name]), download: target, revision: match['deletable'] ? match['etag'] : null);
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
    Future<bool> Function()? current,
    Future<bool> Function(String, int)? confirm,
  }) async {
    final books = progressBooks(await db.books(), url);
    if (books.isEmpty) return;
    if (!downloadOnly) await _send('MKCOL', 'bookProgress/');
    for (final (index, book) in books.indexed) {
      final path = 'bookProgress/${progressFile(book)}';
      Future<(String?, String?)> read() => _send('GET', path).timeout(const Duration(seconds: 6));
      if (current != null && !await current()) return;
      final (remote, tag) = await (downloadOnly ? read() : _send('GET', path));
      if (downloadOnly && remote == null) return;
      final plan = await db.syncProgress(book, remote, preview: confirm != null, reading: downloadOnly);
      if (confirm != null && plan.first == 'download') {
        if (current != null && !await current()) return;
        if (await confirm(plan[1], plan[2])) {
          if (current != null && !await current()) return;
          if (await read() != (remote, tag)) throw const FormatException('远程数据已更新，请重新同步');
          if (current != null && !await current()) return;
          await db.syncProgress(book, remote, reading: downloadOnly);
        }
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

Map<String, List<String>> restoredServers(List rows, Iterable<String> existing, {
  Map<String, int>? ids, Map<String, (String, String)>? syncPaths,
}) {
  final result = <String, List<String>>{};
  for (var row in rows) {
    if (row case {'type': 'WEBDAV', 'name': String name, 'config': String config}) {
      if (config.length > 1024 * 1024) continue;
      try {
        final fields = jsonDecode(config);
        if (fields is! Map) continue;
        row = [name, fields['url'], fields['username'], fields['password'], row['id']];
      } on FormatException {
        continue;
      }
    }
    if (row case [String name, String address, String user, String password, ...final extra] when extra.length <= 1) {
      final title = name.trim();
      if (title.isEmpty || title.length > 64 || existing.contains(title) || result.containsKey(title)) continue;
      if ([title, address, user].any((text) => text.contains(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]')))) continue;
      try {
        final root = Dav._address(address, user, password);
        result[title] = [root.toString(), user, password];
        if (extra.firstOrNull case final int id when id > 0) ids?[title] = id;
        if (extra.firstOrNull case {'url': String url, 'folder': String folder} when syncPaths != null) {
          final dav = Dav(url, user, password, folder: folder);
          if (dav.root == root) syncPaths[title] = (url, folder);
          dav.close();
        }
      } on FormatException {
        continue;
      }
    }
  }
  return result;
}

class BackupScreen extends StatefulWidget {
  final bool remote;
  final BackupCandidate? checkedBackup;
  const BackupScreen({
    this.remote = false,
    this.checkedBackup,
    this.openBook,
    this.importArchive,
    this.bookHelp,
    this.backupHelp,
    required this.colors,
    super.key,
    required this.library,
    required this.directory,
    required this.settings,
    required this.onSettings,
  });
  final Future<void> Function(String)? openBook;
  final RemoteArchiveImporter? importArchive;
  final Future<void> Function()? bookHelp, backupHelp;
  final Map<String, int> colors;
  final Library library;
  final Directory directory;
  final Map settings;
  final Future<void> Function(Map<String, dynamic>) onSettings;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  Future<void> _exclusions() {
    final flags = restoreFlags(widget.settings['restoreIgnoreConfig']);
    return restoreIgnoreDialog(context, widget.colors,
      [for (final key in restorePreferences.keys) flags[key] == true],
      (index, value) async {
        final key = restorePreferences.keys.elementAt(index);
        await widget.onSettings({'restoreIgnoreConfig': {...flags, key: value}});
        flags[key] = value;
      },
    );
  }

  Future<void> _tableExclusions() {
    final ignored = _ignoredTables(widget.settings);
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (_) => RestoreIgnorePanel(
        title: '按数据类型忽略',
        items: _restoreTables.keys.toList(),
        initial: List.generate(_restoreTables.length, ignored.contains),
        save: (index, value) async {
          final next = {...ignored}..remove(index);
          if (value) next.add(index);
          await widget.onSettings({'restoreIgnore': next.toList()});
          ignored..clear()..addAll(next);
        },
      ),
    );
  }

  Map<String, List<dynamic>> _servers = {};
  String _selected = '';
  bool _serversReadable = true;
  String? get _defaultAddress {
    if (!_configured) return null;
    try {
      final dav = Dav(_address, _user, _password, folder: _folder);
      final address = dav.root.resolve('books/').toString();
      dav.close();
      return address;
    } on FormatException {
      return null;
    }
  }
  bool _automatic = true, _cloudBackup = false;
  Uri? _backupFolder;
  String _folderLabel(Uri folder) => folder.scheme == 'file' ? folder.toFilePath() : folder.toString();
  late bool _latest = widget.settings['onlyLatestBackup'] != false;
  bool _enhanced = false;
  late bool _checkBackups = widget.settings['autoCheckNewBackup'] != false;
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
      _device = await _deviceName();
      _backupFolder = await selectedBackupFolder();
      try {
        final saved = await _storage.read(key: _serversKey);
        if (saved != null) {
          final entries = Map<String, List<dynamic>>.from(jsonDecode(saved));
          final updated = remoteServerIds(entries);
          if (updated) await _storage.write(key: _serversKey, value: jsonEncode(entries));
          _servers = entries;
          _selected = entries.entries.where((e) => e.value[3] == widget.settings['remoteServerId']).firstOrNull?.key ?? '';
        }
      } catch (_) {
        _serversReadable = false;
        _status = '无法读取其他远程书库，原有配置已保留';
      }
      final raw = await _storage.read(key: _key);
      if (!mounted || raw == null) return;
      final settings = jsonDecode(raw);
      Dav._address(settings[0], settings[1], settings[2]);
      _address = settings[0];
      _user = settings[1];
      _password = settings[2];
      _automatic = settings.length >= 4 && settings[3] == true;
      _folder = settings.length > 4 ? settings[4] : '';
      if (settings.length > 5) _device = settings[5];
      _enhanced = settings.length > 6 && settings[6] == true;
      _checkBackups = widget.settings['autoCheckNewBackup'] != false && settings.length > 7 && settings[7] == true;
      _cloudBackup = settings.length > 8 && settings[8] == true;
      if (widget.checkedBackup != null && _checkBackups) {
        final dav = _dav = Dav.saved(settings);
        try {
          _status = await _restore(dav, checked: widget.checkedBackup);
        } catch (error) {
          _status = error is FormatException ? error.message : '恢复备份失败，请检查网络和文件';
        } finally {
          dav.close();
          _dav = null;
        }
      }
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

  Future<bool> _confirm(bool restore, {
    bool legacy = false, String destination = '',
    ValueChanged<bool>? includeRule, ValueChanged<bool>? includeCover, ValueChanged<bool>? includeAccounts,
  }) async {
    final selected = <ValueChanged<bool>>{};
    Widget option(ValueChanged<bool> change, String label, String hint) => StatefulBuilder(
      builder: (context, update) => CheckboxListTile(
        contentPadding: EdgeInsets.zero, value: selected.contains(change),
        onChanged: (value) {
          update(() => value == true ? selected.add(change) : selected.remove(change));
          change(value == true);
        },
        title: Text(label), subtitle: Text(hint),
      ),
    );
    return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(restore ? '合并备份？' : '创建备份？'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
            restore
                ? '保留现有书籍，跳过已勾选的忽略项。原版 ZIP 不含本地书籍文件，远程书库账号请单独导入。备份可包含书源脚本、字体和图片，恢复设置会替换对应资源，请仅恢复可信文件。'
                : legacy
                ? '导出供原版恢复的书架、阅读进度、书源与请求头、规则、订阅、书签、搜索历史、阅读记录和部分设置。本地书保留文件名，恢复时需重新关联。ZIP 不含本地书文件、原路径和正文修改。账号默认不导出。原版恢复时可能覆盖同名记录。ZIP 文件本身未加密，请妥善保管。'
                : '$destination包含本地电子书、正文修改、书源规则与请求头、订阅、收藏、书签、搜索历史、阅读记录、显示设置、使用中的字体和背景图片。备份文件未加密，请妥善保管。',
            ),
            if (includeAccounts != null) option(includeAccounts, '包含已保存的 WebDAV 账号和远程书库',
                '本地密码会加密同步密码和远程书库列表。同步服务器地址、目录和用户名按原版格式明文保存。'),
            if (includeRule != null) option(includeRule,
                context.label('upload_backup_include', '包含自定义直链上传规则'),
                context.label('upload_backup_plain', '规则中的私有地址、密钥和脚本将以明文写入 ZIP 文件。')),
            if (includeCover != null) option(includeCover, '包含自定义封面规则',
                '搜索地址和封面规则可能包含密钥或脚本，将以明文保存。'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('确定')),
          ],
        ),
      ) == true;
  }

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
            const Text('仅使用自己的可信备份。旧格式无法验证完整性。请逐一核对网址，导入不会自动登录。替换同步账号需另行确认。'),
            TextFormField(
              initialValue: password,
              decoration: const InputDecoration(labelText: '原版本地备份密码'),
              obscureText: true, autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false,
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
    if (!_serversReadable) return '无法读取原有连接配置，请检查安全存储';
    final ids = <String, int>{};
    final syncPaths = <String, (String, String)>{};
    final choices = restoredServers(rows, _servers.keys, ids: ids, syncPaths: syncPaths);
    if (!mounted) return '';
    if (choices.isEmpty) return '没有可新增的 HTTPS 书库，同名配置已跳过';
    final selected = <String>{};
    final sync = await showDialog<bool>(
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
              onPressed: selected.length == 1 ? () => Navigator.pop(dialog, true) : null,
              child: const Text('用作同步账号'),
            ),
            TextButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(dialog, false),
              child: const Text('保存到其他远程书库'),
            ),
          ],
        ),
      ),
    );
    if (sync == null || !mounted) return '';
    if (sync) {
      final name = selected.single;
      final row = choices[name]!;
      final (address, folder) = syncPaths[name] ?? (row[0], '');
      final saved = await _storage.read(key: _key);
      if (!mounted || await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(saved == null ? '设置同步账号？' : '替换本机同步账号？'),
          content: Text('服务器 ${row[0]}\n账号 ${row[1]}\n\n请核对服务器和账号。保存后不会连接服务器，自动同步、同步增强和启动检查均会关闭。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('确认使用')),
          ],
        ),
      ) != true || !mounted) {
        return '';
      }
      if (await _storage.read(key: _key) != saved) return '同步账号已变更，请重新导入';
      if (!mounted) return '';
      await _storage.write(key: _key, value: jsonEncode([
        address, row[1], row[2], false, folder, _device, false, false,
      ]));
      _address = address;
      _folder = folder;
      _user = row[1];
      _password = row[2];
      _automatic = _enhanced = _checkBackups = _cloudBackup = false;
      if (mounted) await widget.onSettings({'autoCheckNewBackup': false});
      return '已保存同步账号，自动同步和启动检查已关闭';
    }
    final updated = {..._servers, for (final name in selected) name: <dynamic>[...choices[name]!, ?ids[name]]};
    remoteServerIds(updated);
    await _storage.write(key: _serversKey, value: jsonEncode(updated));
    _servers = updated;
    return '已保存 ${selected.length} 个远程书库，未更改同步账号';
  }

  Future<String> _restore(Dav? dav, {bool accounts = false, XFile? local, BackupCandidate? checked}) async {
    String? remote;
    if (dav == null) {
      local ??= await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'FunRead', extensions: ['zip']),
        ],
      );
      if (local == null) return '';
    } else if (checked == null) {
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
    if (!mounted || (checked == null && !accounts && !await _confirm(true))) return '';
    final root = await Directory('${widget.directory.path}/backups').create(recursive: true);
    final stage = await root.createTemp('restore-');
    try {
      final file = File('${stage.path}/copy.zip');
      if (dav == null) {
        await local!.saveTo(file.path);
      } else if (checked != null) {
        await dav.downloadCheckedBackup(checked, file);
      } else {
        await dav.download(remote!, file);
      }
      if (!mounted) return '';
      if (accounts) return await _accounts(file.path);
      stopDownloads(widget.library);
      await stopSourceChecks(widget.library);
      if (!mounted) return '';
      final excluded = restoreExclusions(widget.settings);
      final result = await widget.library.restore(file.path, exclude: excluded.toList());
      final speechStatus = await upgradeRestoredSpeech(widget.library, excluded);
      final settings = {...result['settings'] as Map};
      final hasRule = settings.containsKey('directLinkUploadRule');
      final rule = settings.remove('directLinkUploadRule');
      final pending = result['androidLocalPending'];
      final options = restoredSettings(settings, widget.settings, excluded, android: pending != null);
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
      if (pending == null && !excluded.contains('readConfig') && options['readingStyle'] is Map) {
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
      var coverStatus = '';
      if (mounted && settings.containsKey('coverRule')) {
        final cover = coverRuleFields(settings['coverRule']);
        if (cover == null) {
          coverStatus = ' 已跳过无效的封面规则。';
        } else {
          final updated = await editCoverRule(context, widget.colors, cover, restore: true);
          if (updated != null) options['coverRule'] = updated;
          coverStatus = updated == null ? ' 已保留当前封面规则。' : ' 已恢复封面规则。';
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (mounted) await widget.onSettings({...options, 'lastBackup': checked != null && checked.modified > now ? checked.modified : now});
      final ruleStatus = speechStatus + coverStatus + (mounted && hasRule ? await restoreDirectLinkRule(context, rule) : '');
      if (pending != null) {
        return '原版备份已合并，新增 ${result['books']} 本书。网络书籍首次打开时加载目录。'
            '备份中有 $pending 本本地书籍，打开时请选择对应的原文件。未导入账号、字体文件和外部背景图片。$ruleStatus';
      }
      return '恢复完成，新增 ${result['books']} 本书${skipped == 0 ? '' : '，跳过 $skipped 个无法载入的字体、封面或背景'}$ruleStatus';
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _connect(String name) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '';
      _selected = name;
    });
    try {
      final values = _servers[name];
      if (name.isNotEmpty && values == null) throw const FormatException('书库已变更');
      final int id = values?[3] ?? -1;
      if (id != widget.settings['remoteServerId']) await widget.onSettings({'remoteServerId': id});
      if (!mounted) return;
      if (values == null && !_configured) {
        _status = '请先在备份与恢复中保存 WebDav 账号';
        return;
      }
      final dav = _dav = values == null
          ? Dav(_address, _user, _password, folder: _folder)
          : Dav(values[0], values[1], values[2]);
      final configure = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => RemoteBooks(
          dav: dav, useDefault: values == null, library: widget.library, directory: widget.directory,
          colors: widget.colors, openBook: widget.openBook, importArchive: widget.importArchive,
          bookFolder: savedBookFolder(widget.settings['defaultBookTreeUri']), help: widget.bookHelp,
          firstHelp: widget.bookHelp != null && widget.settings['webDavBookHelpVersion'] != 1
              ? () async {
                  await widget.bookHelp!();
                  if (mounted) await widget.onSettings({'webDavBookHelpVersion': 1});
                } : null,
        )),
      );
      if (mounted && configure != true && Navigator.canPop(context)) Navigator.pop(context);
    } catch (_) {
      _status = '无法打开书库，请检查连接和安全存储';
    } finally {
      _dav?.close();
      _dav = null;
      if (mounted) setState(() => _busy = false);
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

  Future<void> _server(String name, {String? previous, List<String>? settings, bool browse = false}) async {
    if (_busy || !_serversReadable) return;
    setState(() {
      _busy = true;
      _status = '';
    });
    try {
      final existing = _servers[previous ?? name];
      if (previous != null && (existing == null || previous != name && _servers.containsKey(name))) {
        throw const FormatException('书库配置已变更，请重新打开');
      }
      final keepLogin = settings != null && settings.last.isEmpty && previous != null &&
          existing![0] == settings[0] && existing[1] == settings[1];
      final values = browse ? existing : settings;
      if (values != null && !keepLogin) {
        final dav = _dav = Dav(values[0], values[1], values[2]);
        if (browse) {
          await _browse(dav);
          return;
        }
        await dav.backups();
      }
      final updated = {..._servers};
      final oldId = existing?[3];
      if (settings == null) {
        updated.remove(name);
      } else {
        if (previous != null && previous != name) updated.remove(previous);
        updated[name] = keepLogin ? existing : <dynamic>[...settings, ?oldId];
        remoteServerIds(updated);
      }
      await _storage.write(key: _serversKey, value: jsonEncode(updated));
      _servers = updated;
      if (settings == null) {
        if (_selected == name) _selected = '';
        if (oldId == widget.settings['remoteServerId']) await widget.onSettings({'remoteServerId': -1});
      }
      if (previous != null && _selected == previous) _selected = name;
      _status = settings == null ? '已移除连接配置' : keepLogin ? '已保存书库名称' : '已连接并保存书库';
    } catch (error) {
      _status = error is FormatException ? error.message : '书库操作失败，请检查连接和安全存储';
    } finally {
      _dav?.close();
      _dav = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseBackupFolder({bool clear = false}) async {
    if (_busy) return;
    try {
      Uri? folder;
      if (!clear) {
        final selection = await pickExportDirectory(context, widget.colors, previous: _backupFolder);
        if (selection == null || !mounted) return;
        folder = selection.$1;
        final destination = _folderLabel(folder);
        final confirmed = await readerDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: Text(context.label('backup_path', '备份路径')),
            content: Text('本地手动和自动备份会另存到\n$destination\n\n'
                'ZIP 未加密。手动备份可包含本地书文件，自动备份含阅读记录、书源和设置。'
                '仅保留最新时，只清理本机创建且未修改的上一份同类副本。应用专属目录仍保留一份。'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('dialog_confirm', '确定'))),
            ],
          ),
        );
        if (confirmed != true || !mounted || _busy) return;
      }
      setState(() => _busy = true);
      await setBackupFolder(folder);
      _backupFolder = folder;
      _status = clear ? '已恢复应用专属目录，原文件已保留' : '已保存备份路径';
    } catch (_) {
      _status = '无法更改备份路径，请检查目录和授权';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _localCopies() async {
    final copies = await localBackupFiles();
    if (!mounted || copies.isEmpty) return '还没有本地备份';
    final selected = await showModalBottomSheet<FileSystemEntity>(
      context: context,
      showDragHandle: true,
      builder: (dialog) => SafeArea(child: ListView.builder(
        itemCount: copies.length,
        itemBuilder: (_, i) => ListTile(title: Text(copies[i].uri.pathSegments.last),
            subtitle: copies[i].parent.path.endsWith('/automatic') ? const Text('自动备份 · 原版格式') : null,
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
          if ((_automatic || _checkBackups || _cloudBackup) && await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('保存 WebDAV 账号？'),
              scrollable: true,
              content: Text([
                '服务器 ${dav!.root}',
                if (_automatic) '进入或退出阅读页时同步阅读进度。',
                if (_checkBackups) '启动时检查新备份，恢复前会再次询问。',
                if (_cloudBackup) _uploadNotice,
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
            _address, _user, _password, _automatic, _folder, _device, _enhanced, _checkBackups, _cloudBackup,
          ]));
          if (mounted) await widget.onSettings({'autoCheckNewBackup': _checkBackups});
          _status = '已连接并安全保存账号';
        case '忘记账号':
          await _storage.delete(key: _key);
          if (!mounted) return;
          _user = _password = '';
          _enhanced = false;
          _automatic = _cloudBackup = false;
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
        case '远程导入原版账号':
          _status = await _restore(dav, accounts: true);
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
          final folder = _backupFolder;
          final destination = [
            if (keep) '保存到应用专属目录 files/FunReadBackups，卸载应用时会被删除。${_latest ? '将替换该目录的 backup.zip。' : ''}',
            if (keep && folder != null) '同时另存到 ${_folderLabel(folder)}。',
            if (combined) '同时上传到当前填写的 WebDAV 地址 $_address，子文件夹 $_folder。'
            else if (dav != null) '上传至 ${dav.root}。',
          ].join();
          DirectLinkRule? rule;
          try {
            rule = await DirectLinkRule.configured();
          } catch (error, stack) {
            diagnostics.record('读取备份直链规则', error, stack);
          }
          final cover = coverRuleFields(widget.settings['coverRule']);
          var includeRule = false, includeCover = false, includeAccounts = false;
          if (!mounted || !await _confirm(false, legacy: legacy, destination: destination,
              includeCover: cover == null ? null : (value) => includeCover = value,
              includeAccounts: legacy ? (value) => includeAccounts = value : null,
              includeRule: rule == null ? null : (value) => includeRule = value) || !mounted) {
            _status = '';
            return;
          }
          final settings = legacy
              ? await _androidSettingsForBackup(widget.settings)
              : (portableSettings(widget.settings)..remove('bitmapCacheSize'));
          if (includeCover && cover != null) settings['coverRule'] = cover;
          if (includeRule && rule != null) settings['directLinkUploadRule'] = rule.toJson();
          final path = legacy
              ? await exportAndroidBackup(widget.library, settings, includeAccounts: includeAccounts)
              : await widget.library.backup(settings);
          final file = File(path);
          try {
            if (!mounted) return;
            if (keep) {
              final copy = await saveLocalBackup(await backupDirectory(), file, latest: _latest);
              _status = '已保存本地备份 ${copy.uri.pathSegments.last}';
              if (folder != null) {
                try {
                  final name = await copyBackupToFolder(copy, folder, latest: _latest, automatic: false);
                  _status = '$_status，已另存 $name';
                } catch (_) {
                  _status = '$_status，所选目录保存失败，请检查授权和剩余空间';
                }
              }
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
          enableIMEPersonalizedLearning: !secret,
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

  Future<void> _automaticDav(bool value, {bool upload = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final raw = await _storage.read(key: _key);
      if (upload && raw == null) {
        _status = '请先保存 WebDAV 账号';
        return;
      }
      if (raw != null) {
        final account = List<dynamic>.from(jsonDecode(raw));
        if (value) {
          final dav = Dav.saved(account);
          final root = dav.root;
          dav.close();
          if (!mounted || await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              scrollable: true,
              title: Text(upload ? '自动备份到 WebDAV' : context.label('auto_check_new_backup_t', '自动检查新备份')),
              content: Text(upload ? '上传到已保存的服务器 $root\n$_uploadNotice' : '启动时使用已保存的账号检查 $root 的新备份？恢复前会再次询问。'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('dialog_cancel', '取消'))),
                TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(context.label('ok', '确定'))),
              ],
            ),
          ) != true) {
            return;
          }
        }
        // A server restored from an archive has no device-local authorization.
        if (await _storage.read(key: _key) != raw) throw const FormatException('账号已变更');
        final index = upload ? 8 : 7;
        const defaults = [false, '', '', false, false, false];
        while (account.length <= index) {
          account.add(defaults[account.length - 3]);
        }
        account[index] = value;
        await _storage.write(key: _key, value: jsonEncode(account));
      }
      if (!mounted) return;
      if (upload) {
        _cloudBackup = value;
      } else {
        await widget.onSettings({'autoCheckNewBackup': value});
        _checkBackups = value;
      }
    } catch (_) {
      _status = '保存 WebDAV 设置失败，请检查安全存储';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _toggle(String title, String summary, bool value, ValueChanged<bool>? save) {
    void change(bool next) => setState(() {
      save!(next);
      _status = '更改尚未保存，请点「保存账号」验证并保存';
    });
    return _row(title, summary, save == null ? null : () => change(!value),
        trailing: ReaderSwitch(value: value, onChanged: _busy || save == null ? null : change));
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
          if (widget.backupHelp != null) IconButton(
            icon: const ImageIcon(AssetImage('assets/navigation/help.png')),
            tooltip: label('help', '帮助'),
            onPressed: widget.backupHelp,
          ),
          SizedBox(width: 40, child: PopupMenuButton<String>(
            padding: EdgeInsets.zero,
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
          )),
        ]),
        body: SafeArea(child: Column(children: [
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty)
            Padding(padding: const EdgeInsets.all(8), child: SelectableText(_status, maxLines: 3)),
          Expanded(child: ListView(children: [
            if (!widget.remote) ...[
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
                label('sync_book_progress_plus_s', '返回阅读页或网络恢复时检查云端进度，同步新进度会询问'),
                _enhanced, _automatic ? (value) => _enhanced = value : null),
            _category(label('backup_restore', '备份与恢复')),
            _row(label('backup_path', '备份路径'),
                _backupFolder == null ? label('select_backup_path', '请选择备份路径') : _folderLabel(_backupFolder!),
                _chooseBackupFolder, hold: () => _run('本地副本'),
                trailing: _backupFolder == null ? null : IconButton(
                  tooltip: '恢复应用专属目录', icon: const Icon(Icons.clear),
                  onPressed: _busy ? null : () => _chooseBackupFolder(clear: true),
                )),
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
                trailing: ReaderSwitch(value: _latest,
                    onChanged: _busy ? null : _keepLatest)),
            _row(label('auto_check_new_backup_t', '自动检查新备份'),
                label('auto_check_new_backup_s', '启动时检查 WebDAV 上是否有更新的备份'),
                () => _automaticDav(!_checkBackups),
                trailing: ReaderSwitch(value: _checkBackups,
                    onChanged: _busy ? null : _automaticDav)),
            _row('自动备份到 WebDAV', '每天最多一次，仅使用已保存并确认的账号',
                () => _automaticDav(!_cloudBackup, upload: true),
                trailing: ReaderSwitch(value: _cloudBackup,
                    onChanged: _busy ? null : (value) => _automaticDav(value, upload: true))),
            _row('按数据类型忽略', '选择恢复时跳过的书架、书源、规则等数据', _tableExclusions),
            for (final action in ['本地副本', '保存账号', '远程恢复', '本地导出原版 ZIP', '本地导入原版账号', '远程导入原版账号', '本地读取升级前书库'])
              _row(action, '', () => _run(action)),
            ],
            IgnorePointer(
              ignoring: _busy || !_serversReadable,
              child: ServersPanel(
                names: _servers.keys.toList(),
                summary: {for (final entry in _servers.entries) entry.key: (entry.value[0], entry.value[1])},
                selected: widget.remote ? _selected : null,
                defaultAddress: widget.remote ? _defaultAddress : null,
                save: (name, url, user, password) => _server(name, settings: [url, user, password]),
                update: (previous, name, url, user, password) =>
                    _server(name, previous: previous, settings: [url, user, password]),
                open: (name) async {
                  if (widget.remote) {
                    setState(() => _selected = name);
                  } else {
                    await _server(name, browse: true);
                  }
                },
                remove: (name) => _server(name),
              ),
            ),
          ])),
          if (widget.remote)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
              TextButton(onPressed: _busy ? null : () => _connect(''), child: Text(label('text_default', '默认'))),
              const Spacer(),
              TextButton(onPressed: _busy ? null : () => Navigator.maybePop(context), child: Text(label('dialog_cancel', '取消'))),
              TextButton(onPressed: _busy || _selected.isEmpty && _defaultAddress == null ? null : () => _connect(_selected),
                  child: Text(label('ok', '确认'))),
            ])),
        ])),
      ),
    );
  }
}
