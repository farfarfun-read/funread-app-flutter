import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/library_backup.dart';
import 'package:funread_app_flutter/library_home.dart';
import 'package:funread_app_flutter/library_offline.dart';
import 'package:funread_app_flutter/library_web.dart';
import 'package:funread_app_flutter/library_sources.dart' show sourceImportLink;
import 'package:funread_app_flutter/library_reader.dart';
import 'package:funread_app_flutter/reading_settings.dart';
import 'package:funread_app_flutter/source_reader.dart';
import 'package:funread_app_flutter/transfer_locks.dart';

Future<bool> stopFromWorker(String token) => Isolate.run(() => stopWebListeners(token));

void main() {
  Future<Library> open(Directory directory) async {
    final db = await Library.open(directory.path, 'zh_CN');
    addTearDown(db.close);
    return db;
  }

  Future<Directory> root() async {
    final temp = await Directory.systemTemp.createTemp('fr-reader-');
    addTearDown(() => temp.delete(recursive: true));
    return temp;
  }

  test('旧版本机偏好迁移阅读记录排序、帮助状态与备份时间，忽略密码、隐私授权和文件删除开关', () async {
    final data = await root();
    final dir = await Directory('${data.path}/shared_prefs').create();
    final local = File('${dir.path}/local.xml');
    await local.writeAsString('''
      <map>
        <string name="password">private</string>
        <int name="readRecordSort" value="2"/>
        <boolean name="firstReadMenu" value="false"/>
        <int name="readHelpVersion" value="1"/>
        <boolean name="firstBackup" value="false"/>
        <int name="webDavBookHelpVersion" value="1"/>
        <int name="bookSourceHelpVersion" value="1"/>
        <int name="ruleHelpVersion" value="1"/>
        <long name="lastBackup" value="123456"/>
        <boolean name="privacyPolicyOk" value="true"/>
        <boolean name="deleteBookOriginal" value="true"/>
      </map>
    ''');
    expect(await legacyLocalPreferences(data), {
      'recordSort': 2, 'readHelp': true, 'readMenuHelp': true, 'lastBackup': 123456,
      'backupHelpVersion': 1, 'bookSourceHelpVersion': 1, 'webDavBookHelpVersion': 1, 'ruleHelpVersion': 1,
    });
    await local.writeAsString('<map><int name="readRecordSort" value="8"/><long name="lastBackup" value="-1"/></map>');
    expect(await legacyLocalPreferences(data), isEmpty);
    await local.writeAsString('<map><broken');
    expect(await legacyLocalPreferences(data), isEmpty);
    final other = await local.rename('${dir.path}/other.xml');
    await other.writeAsString('<map><int name="readRecordSort" value="1"/></map>');
    await Link(local.path).create(other.path);
    expect(await legacyLocalPreferences(data), isEmpty);
  });

  test('单条历史删除会核对使用次数和时间，保留已重新搜索的记录', () async {
    final db = await open(await root());
    await db.saveQuery('雪');
    final old = (await db.history()).single;
    await db.saveQuery('雪');
    await db.saveQuery('山');
    await db.deleteHistory(old);
    final fresh = (await db.history(query: '雪')).single;
    expect(fresh['usage'], 2);
    await db.deleteHistory({...fresh, 'lastUseTime': 0});
    expect(await db.history(), hasLength(2));
    await db.deleteHistory(fresh);
    expect((await db.history()).single['word'], '山');
  });

  test('自动清除过期数据只按开关移除一天前的换源候选，保留关键词', () async {
    final db = await open(await root());
    await db.importSources(false, false, [{'bookSourceUrl': 's', 'bookSourceName': '书源'}]);
    final source = await db.source(false, 's');
    await db.saveQuery('雪');
    await db.cacheCandidates(source, '雪', [{'origin': 's', 'name': '雪', 'bookUrl': 'a'}]);
    final later = DateTime.now().add(const Duration(hours: 25));
    await db.clearExpired(later, search: false);
    expect((await db.candidates('雪')).single['bookUrl'], 'a');
    await db.clearExpired(later, search: true);
    expect(await db.candidates('雪'), isEmpty);
    expect((await db.history()).single['word'], '雪');
  });

  test('bundled Android paper preserves day, night, typography and footer', () {
    final options = androidSettings({
      'readConfig': jsonDecode(File('android/app/src/main/assets/defaultData/readConfig.json').readAsStringSync()),
    });
    final Map style = options['readingStyle'];
    expect(options['fontSize'], 22);
    expect(readingPaper(style, false)['background'], 0xfff7f3e9);
    expect(readingPaper(style, true)['background'], 0xff17191e);
    expect([style['indent'], style['lines'], style['paddingLeft']], [2, 12, 22]);
    expect([style['tipFooterLeft'], style['tipFooterRight']], [7, 6]);
    expect(paperPairs(style['styles']), [(0, 1), (2, 3), (4, 5), (6, 7), (8, 9), (10, 11)]);
    expect(style['styles'][2]['layout']['size'], 20);
  });

  test('Android 排版保留两端字号、随字号变化的字距、负行距与刘海设置', () {
    for (final size in [5, 50]) {
      final saved = androidBackupSettings({
        'fontSize': size,
        'readingStyle': {'lines': 7, 'letterSpacing': -.08, 'tipDividerColor': 0,
            'tipColor': -10131350, 'readBodyToLh': false, 'paddingDisplayCutouts': true},
      }, [{}]);
      final config = saved['readConfig'].first;
      expect(config['lineSpacingExtra'], 7);
      expect(config['textSize'], size);
      expect(config['letterSpacing'], -.08);
      expect(config['tipColor'], -10131350);
      final style = androidPreferences(saved['xml'])['readingStyle'];
      expect(style['paddingDisplayCutouts'], true);
      expect(style['readBodyToLh'], false);
    }
  });

  test('原版系统字体跟随全局设置，备份不暴露自选字体路径', () {
    for (final family in [0, 1, 2]) {
      final original = androidSettings({'system_typefaces': family});
      expect(original['readingStyle']['font'], family);
      expect(androidPreferences(androidConfig(original))['readingStyle']['font'], family);
      final xml = androidConfig({'readingStyle': {
        'font': 3, 'systemFont': family, 'fontName': '自选.ttf', 'fontSlot': 1, 'fontFolder': 'content://private',
      }});
      expect(androidPreferences(xml)['readingStyle']['font'], family);
      expect(xml, isNot(contains('自选.ttf')));
      expect(xml, isNot(contains('content://')));
    }
    expect(androidSettings({'system_typefaces': 3})['readingStyle'], isNot(contains('font')));
  });

  test('原版自动换源和阅读菜单开关可在备份间往返', () {
    for (final enabled in [true, false]) {
      for (final key in ['autoChangeSource', 'disableReturnKey', 'showReadTitleAddition', 'readBarStyleFollowPage',
        'noAnimScrollPage', 'previewImageByClick', 'optimizeRender', 'expandTextMenu', 'useZhLayout']) {
        final saved = androidSettings({key: enabled});
        expect(androidPreferences(androidConfig(saved))['readingStyle'][key], enabled);
      }
      final mode = enabled ? 1 : 0;
      final saved = androidSettings({'contentSelectSpeakMod': mode});
      expect(androidPreferences(androidConfig(saved))['readingStyle']['contentSelectSpeakMod'], mode);
    }
  });

  test('reading position survives indentation and changing UTF-16 character widths', () async {
    final text = ReadingText(
      '　　𠗣\n\n　　書',
      [
        [1, 2],
      ],
      [
        [0, 2],
        [4, 8],
      ],
    );
    for (final offset in [0, 1, 2, 3, 4]) {
      expect(text.original(text.rendered(offset)), offset);
    }
    expect(text.original(7), 3);
    expect(text.rendered(3), 8);
    expect(readingSettings({'taps': List.filled(9, -1), 'lines': 200, 'seconds': 0, 'font': 4, 'vertical': 36}), {
      'vertical': 36,
    });
    final actions = defaultTaps({'clickActionTopLeft': 8, 'clickActionTopRight': 12});
    expect(tapAction(1, 1, 100, 100, actions, false), 17);
    expect(tapAction(99, 1, 100, 100, actions, false), 20);
    expect(tapAction(50, 50, 100, 100, defaultTaps(), false), 0);
    expect(tapAction(99, 50, 100, 100, defaultTaps(), false), 1);
  });

  test('EPUB volumes merge overlapping ranges and preserve the original numbering rule', () async {
    final folder = await root();
    final db = await open(folder);
    expect(await db.epubPlan('5,1-2,2,4-9', 5, 3), [[0, 1, 3], [4]]);
    for (final invalid in ['1-2,4-3', '0', '9', '1,']) {
      await expectLater(db.epubPlan(invalid, 5, 1), throwsFormatException);
    }
    await expectLater(db.epubPlan('1', 5, 0), throwsFormatException);
    expect(await exportFilename('山', '甲', '', volume: 1), '山 作者：甲 [1]');
    db.preferences(androidPreferences(androidConfig({'episodeExportFileName': 'name + "-" + epubIndex'})));
    final file = await File('${folder.path}/books/tmp/book.txt').create(recursive: true);
    await file.writeAsString('第一章\n雪\n第二章\n海');
    final url = await db.importLocal(file.path, '《山海》作者：甲.txt');
    final chapters = await db.directory(url);
    final path = await db.exportText((await db.book(url))!, [chapters.last], true,
        'da2ae509-44fb-4e60-ac8d-636667d40244', volume: 2);
    expect(path, endsWith('山海-2.epub'));
    expect((await File(path).readAsBytes()).take(2), [80, 75]);
  });

  test('按原版目录规则选择前言并保留所有正文与章节字数', () async {
    final folder = await root();
    final db = await open(folder);
    await db.seedToc();
    final path = '${folder.path}/books/tmp/read.txt';
    await File(path).create(recursive: true);
    final first = '第一章 山中来信\n${'清晨，窗外飘着细雨。小路沿着山坡弯向远处，信箱里有一封刚刚送到的信。\n' * 20}';
    await File(path).writeAsString('$first第二章 渡口\n河边的渡船缓缓靠岸。\n第三章 归来\n院子里亮起了灯。\n');
    final url = await db.importLocal(path, '书籍.txt');
    final chapters = await db.directory(url);
    expect(chapters.map((row) => row['title']), ['前言', '第二章 渡口', '第三章 归来']);
    expect(chapters.map((row) => row['wordCount']), ['709字', '18字', '16字']);
    expect(await db.localChapter(chapters.first), first);
    final rules = await db.rules('txtTocRules');
    expect((await db.book(url))!['tocUrl'], rules.first['rule']);
    expect(await db.reindexText(chapters.first, rules[1]['rule']), 3);
    final changed = await db.directory(url);
    expect(changed.first['title'], '第一章 山中来信');
    await expectLater(db.reindexText(changed.first, 'ASCII', charset: true), throwsFormatException);
    expect(await db.reindexText(changed.first, 'UTF-8', charset: true), 3);
    expect((await db.book(url))!['charset'], 'UTF-8');
    expect(await db.splitLongChapter((await db.directory(url)).first, false), 3);
    expect(jsonDecode((await db.book(url))!['readConfig'])['splitLongChapter'], isFalse);
    expect(await db.localChapter((await db.directory(url)).first), first);
  });

  test('Android TXT defaults retain IDs, examples and enabled state after a batch edit', () async {
    final folder = await root();
    final db = await open(folder);
    expect(await db.seedToc(), 26);
    final rows = await db.rules('txtTocRules');
    expect(rows.first['name'], '目录(去空白)');
    expect(rows.first['example'], contains('第一章'));
    expect(rows.where((r) => r['enabled']).length, 12);
    expect(rows.last['id'], '-100');
    final path = '${folder.path}/books/tmp/test.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('卷一 起点\n山海\n卷二 终点\n风雪');
    final url = await db.importLocal(path, '山海.txt');
    expect((await db.directory(url)).map((r) => r['title']), ['卷一 起点', '卷二 终点']);
    await db.changeRules(true, rows.take(2).toList(), false);
    expect(await db.seedToc(), 0);
    expect((await db.rules('txtTocRules')).where((r) => r['enabled']).length, 10);
  });

  test('a private book reopens at the same UTF-16 offset and rejects stale writes', () async {
    final folder = await root();
    final path = '${folder.path}/books/tmp/book.txt';
    final file = await File(path).create(recursive: true);
    await file.writeAsString('第一章\n😀雪\n第二章\n海');
    final db = await open(folder);
    final url = await db.importLocal(path, '《山海》作者：甲.txt');
    final chapters = await db.directory(url);
    expect(chapters.map((r) => r['title']), ['第一章', '第二章']);
    final chapter = chapters.first;
    expect(await db.localChapter(chapter), '第一章\n😀雪\n');
    final book = (await db.book(url))!;
    final time = DateTime.now().millisecondsSinceEpoch;
    await db.progress(book, chapter, 6, time);
    await db.bookmark(chapter, 6, '雪', '笔记');
    await expectLater(db.progress(book, chapters.last, 0, time - 1), throwsFormatException);
    await expectLater(db.reader('clearRecords', url), throwsArgumentError);
    await db.close();
    final reopened = await open(folder);
    expect((await reopened.lastRead())?['bookUrl'], url);
    final state = await reopened.reader('text', url);
    expect([state['index'], state['position']], [0, 6]);
    expect((await reopened.marks(book)).single['content'], '笔记');
    const uid = 'da2ae509-44fb-4e60-ac8d-636667d40244';
    expect(await exportFilename('雪', '作者：川端 著', ''), '雪 作者：川端');
    expect(await exportFilename('雪', '川端', 'invalid('), '雪 作者：川端');
    reopened.preferences({'exportCharset': 'utf-16le', 'bookExportFileName': 'name + "/雪" + epubIndex'});
    final wide = File(await reopened.exportText(book, chapters, false, uid));
    expect(wide.path, endsWith('_雪.txt'));
    expect(await wide.readAsBytes(), containsAllInOrder([0x3d, 0xd8, 0, 0xde]));
    final legacy = androidPreferences(androidConfig({'exportCharset': 'GB2312'}));
    reopened.preferences(legacy);
    expect(reopened.exportCharset, 'GB2312');
    final exports = wide.parent.parent;
    final before = await exports.list().length;
    await expectLater(reopened.exportText(book, chapters, false, uid), throwsFormatException);
    expect(await exports.list().length, before);
    final strict = File(await reopened.exportText(book, [chapters.last], false, uid));
    expect((await strict.readAsBytes()).reversed.take(3), [10, 0xa3, 0xba]);
    reopened.preferences({'exportCharset': 'ASCII'});
    await expectLater(reopened.exportText(book, chapters, false, uid), throwsFormatException);
    reopened.preferences({});
    final text = File(await reopened.exportText(book, chapters, false, uid));
    expect(await text.readAsString(), contains('第二章\n海'));
    final options = androidPreferences(androidConfig({
      'barElevation': 6, 'transparentStatusBar': false, 'immNavigationBar': true, 'autoRefresh': true,
      'fontScale': 16, 'exportNoChapterName': true, 'exportUseReplace': false, 'precisionSearch': true,
      'useDefaultCover': true, 'coverShowName': false, 'coverShowAuthorN': false, 'recordLog': true,
      'antiAlias': true, 'replaceEnableDefault': false, 'autoClearExpired': false, 'ignoreAudioFocus': true,
      'mediaButtonOnExit': false, 'readAloudByMediaButton': true, 'pauseReadAloudWhilePhoneCalls': true,
    }));
    reopened.preferences(options);
    expect(reopened.precisionSearch, true);
    expect(reopened.exportUseReplace, false);
    expect(options['coverShowAuthorN'], false);
    expect(options['coverShowName'], false);
    expect(options['useDefaultCover'], true);
    expect(options['recordLog'], true);
    expect(options['antiAlias'], true);
    expect(reopened.replaceEnableDefault, false);
    expect(options['autoClearExpired'], false);
    expect(reopened.ignoreAudioFocus, true);
    expect(reopened.pauseReadAloudWhilePhoneCalls, true);
    expect(options['mediaButtonOnExit'], false);
    expect(options['readAloudByMediaButton'], true);
    for (final key in ['webServiceWakeLock', 'readAloudWakeLock', 'audioPlayWakeLock']) {
      final xml = '<map><boolean name="$key" value="true" /></map>';
      expect(androidPreferences(xml, local: true)[key], true);
      expect(androidPreferences(xml), isNot(contains(key)));
      expect(portableSettings({key: true}), isEmpty);
      expect(androidConfig({key: true}), isNot(contains(key)));
    }
    expect(options['fontScale'], 16);
    expect(options['barElevation'], 6);
    expect(options['transparentStatusBar'], false);
    expect(options['immNavigationBar'], true);
    expect(options['autoRefresh'], true);
    expect(portableSettings({'barElevation': -1}), isEmpty);
    expect(portableSettings({'fontScale': 17}), isEmpty);
    expect(portableSettings({'dayCover': true, 'nightCover': '../paper-1'}), {'dayCover': true});
    expect(portableSettings({'fontScale': 0})['fontScale'], 0);
    final plain = File(await reopened.exportText(book, chapters, false, uid));
    final content = await plain.readAsString();
    expect(content, isNot(contains('第二章')));
    expect(content, contains('😀雪'));
    expect(content, contains('海'));
    final epub = File(await reopened.exportText(book, chapters, true, uid));
    expect((await epub.readAsBytes()).take(2), [80, 75]);
    await expectLater(
      reopened.exportText(
        book,
        [
          {...chapters.first, 'url': 'stale'},
        ],
        true,
        uid,
      ),
      throwsFormatException,
    );
    await reopened.removeBook(book);
    expect(await reopened.lastRead(), isNull);
    expect(await reopened.directory(url), isEmpty);
    await expectLater(reopened.progress(book, chapter, 0, time + 1), throwsFormatException);
  });

  test('metadata edits keep progress and marks, stale bulk removal rolls back', () async {
    final folder = await root();
    final db = await open(folder);
    Future<Map> add(String title) async {
      final path = '${folder.path}/books/$title/book.txt';
      await File(path).create(recursive: true);
      await File(path).writeAsString('第一章\n正文');
      return (await db.book(await db.importLocal(path, '$title.txt')))!;
    }

    final old = await add('旧书');
    final other = await add('另一本');
    final chapter = (await db.directory(old['bookUrl'])).first;
    await db.bookmark(chapter, 4, '正文', '笔记');
    await db.progress(old, chapter, 4, DateTime.now().millisecondsSinceEpoch);
    final draft = {'name': '新书', 'author': '乙', 'type': 0, 'intro': '介绍', 'cover': '封面'};
    await db.editMetadata(old, draft);
    await expectLater(db.editMetadata(old, draft), throwsFormatException);
    final book = (await db.book(old['bookUrl']))!;
    expect(book['durChapterPos'], 4);
    expect(book['customIntro'], '介绍');
    expect((await db.marks(book)).single['content'], '笔记');
    await expectLater(db.removeBooks([other, old]), throwsFormatException);
    expect(await db.books(), hasLength(2));
    await db.removeBooks([other, book]);
    expect(await db.books(), isEmpty);
  });

  test('全局净化开关控制无单书设置的正文、目录与导出，单书设置优先，图片书和本地 EPUB 默认关闭', () async {
    expect(defaultBookReplacement({'type': 64}, true), isFalse);
    expect(defaultBookReplacement({'origin': 'loc_book', 'originName': '书.EPUB'}, true), isFalse);
    expect(defaultBookReplacement({'origin': 'https://example.org', 'bookUrl': 'a.epub'}, true), isTrue);
    final folder = await root();
    final db = await open(folder);
    final file = File('${folder.path}/books/test/book.txt');
    await file.create(recursive: true);
    await file.writeAsString('第一章 雪\n雪花');
    await db.importLocal(file.path, '山.txt');
    final book = (await db.book(file.path))!;
    final chapters = await db.directory(file.path);
    await db.importRules('replaceRule', [
      {'name': '测试', 'pattern': '雪', 'replacement': '雨', 'scopeContent': true,
        'scopeTitle': true, 'isEnabled': true, 'isRegex': false},
    ]);
    Future<String> exported() async {
      const uid = 'da2ae509-44fb-4e60-ac8d-636667d40244';
      return File(await db.exportText(book, chapters, false, uid)).readAsString();
    }
    expect(await exported(), contains('雨花'));
    db.preferences({'replaceEnableDefault': false});
    expect((await db.filteredChapter(book, chapters.first, '雪花')).text, '雪花');
    expect(await db.filtered(book, ['雪花'], title: true), ['雪花']);
    expect(await exported(), contains('雪花'));
    await db.bookReplace(book, true);
    expect((await db.filteredChapter(book, chapters.first, '雪花')).text, '雨花');
    expect(await db.filtered(book, ['雪花'], title: true), ['雨花']);
    expect(await exported(), contains('雨花'));
    db.preferences({'exportUseReplace': false, 'replaceEnableDefault': true});
    expect(await exported(), contains('雪花'));
  });

  test('先识别重复章名再净化正文，搜索、重排、切换移除标题和插图沿用同一位置', () async {
    final folder = await root();
    final db = await open(folder);
    final path = '${folder.path}/books/headings/book.txt';
    final file = await File(path).create(recursive: true);
    const original = '第一章\n甲😀\n广告甲。\n';
    await file.writeAsString('$original第二章\n结局');
    await db.importLocal(path, '山海.txt');
    final book = (await db.book(path))!;
    await db.importRules('replaceRule', [
      {'name': '仅正文', 'pattern': '广告|第一章', 'replacement': '', 'scopeContent': true,
        'scopeTitle': false, 'isEnabled': true, 'isRegex': true},
      {'name': '仅标题', 'pattern': '第一章', 'replacement': '序言', 'scopeContent': false,
        'scopeTitle': true, 'isEnabled': true, 'isRegex': false},
    ]);
    await db.bookReflow(book, true);
    final directory = await db.directory(path);
    final chapter = (await db.readingDirectory(book)).first;
    expect(chapter['title'], '序言');
    final result = await db.filteredChapter(book, chapter, original, anchors: [4, 7, 10, 12]);
    expect(result.text, '第一章\n甲😀甲。\n');
    expect(result.titleOffset, 4);
    expect(result.anchors, [4, 7, 7, 9]);
    expect(result.effective, hasLength(1));
    expect(await chapterText(db, book, null, directory, 0), result.text);
    expect(await chapterText(db, book, null, directory, 0, hideTitle: true), '甲😀甲。\n');
    final rawSearch = await db.filteredChapter(book, chapter, original, useReplace: false);
    expect(rawSearch.text, '第一章\n甲😀广告甲。\n');
    expect(rawSearch.effective, isEmpty);
    expect((await db.filteredChapter(book, directory.first, '序言\n甲😀')).titleOffset, 3);
    await db.keepTitle(chapter, true);
    final visible = await db.filteredChapter(book, chapter, original);
    expect(visible.titleOffset, 0);
    expect(visible.text, result.text);
    expect(await db.localChapter(chapter), original);
  });

  test('scoped edits change chapter rendering without rewriting raw text or other books', () async {
    final folder = await root();
    final db = await open(folder);
    await db.saveRule(true, null, {'name': '节', 'rule': r'^【\d+】'});
    final path = '${folder.path}/books/n/book.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('【1】风\n海\n【2】雨\n雪');
    await db.importLocal(path, '山水.txt');
    final book = (await db.book(path))!;
    final chapters = await db.directory(path);
    expect(chapters, hasLength(2));
    final draft = {
      'id': 4,
      'name': '雨雪',
      'pattern': '(雨|雪)',
      'replacement': r'$1！',
      'scope': book['name'],
      'isRegex': true,
      'isEnabled': true,
      'scopeTitle': true,
      'scopeContent': true,
      'timeoutMillisecond': 1000,
      'order': 0,
    };
    await db.saveReplacement(null, draft);
    expect((await db.readingDirectory(book)).last['title'], '【2】雨！');
    final filtered = await db.filteredChapter(book, chapters.last, '雪');
    expect(filtered.text, '雪！');
    expect(filtered.effective, [4]);
    expect(filtered.titleOffset, isNull);
    final illustrated = await db.filteredChapter(book, chapters.last, '雪😀雪\n雨', anchors: [0, 1, 3, 4, 4, 6]);
    expect(illustrated.text, '雪！😀雪！\n雨！');
    expect(illustrated.anchors, [0, 2, 4, 6, 6, 9]);
    await expectLater(db.filteredChapter(book, chapters.last, '雪😀雪', anchors: [2]), throwsFormatException);
    expect(await db.filtered({...book, 'name': '其他'}, ['雪']), ['雪']);
    expect(await db.localChapter(chapters.last), '【2】雨\n雪');
    final results = [['海', '甲', 'a'], ['雪山', '甲', 'b'], ['雪', '乙', 'b'], ['雪山', '甲', 'c']];
    expect(await searchGroups('雪', true, results), [[2], [1, 3]]);
    expect(await searchGroups('雪', false, results), [[2], [1, 3], [0]]);
    expect(db.threadCount, 16);
    expect(db.sourceWorkers(12), 9);
    db.preferences({'threadCount': 2});
    expect(db.sourceWorkers(12), 2);
    expect(db.sourceWorkers(0), 0);
    db.preferences({'threadCount': 999});
    expect(db.threadCount, 999);
    expect(db.sourceWorkers(12), 9);
    for (final invalid in [0, 1000, '8', null]) {
      db.preferences({'threadCount': invalid});
      expect(db.threadCount, 16);
    }
    await db.shrinkDatabase();
    expect(await db.localChapter(chapters.last), '【2】雨\n雪');
    await db.bookSpeech(book, '125');
    expect(jsonDecode((await db.book(path))!['readConfig'])['ttsEngine'], '125');
    await db.bookAnimation((await db.book(path))!, 3);
    expect(jsonDecode((await db.book(path))!['readConfig'])['pageAnim'], 3);
    await expectLater(db.bookAnimation(book, null), throwsFormatException);
    await db.bookReplace((await db.book(path))!, false);
    await db.bookAnimation((await db.book(path))!, null);
    expect(await db.filtered(book, ['雪']), ['雪']);
    await db.bookReflow((await db.book(path))!, true);
    expect(await db.filtered(book, ['标题\n甲😀\n乙'], chapter: '标题'), ['甲😀乙']);
    expect(await db.filtered(book, ['甲\n乙'], title: true), ['甲\n乙']);
    expect(await db.localChapter(chapters.last), '【2】雨\n雪');
    await db.bookReflow((await db.book(path))!, false);
    await db.bookReplace((await db.book(book['bookUrl']))!, true);
    final chapter = chapters.last;
    await db.editChapter(chapter, null, '新标题', '新内容\n雪');
    expect(await db.originalChapter(chapter), '【2】雨\n雪');
    expect(await db.localChapter(chapter), '新内容\n雪');
    expect((await db.directory(book['bookUrl'])).last['title'], '新标题');
    await expectLater(db.editChapter(chapter, null, '过期', '旧文'), throwsFormatException);
    await db.editChapter(chapter, '新内容\n雪', chapter['title'], null);
    expect(await db.localChapter(chapter), '【2】雨\n雪');
    final rule = (await db.replacements()).single;
    await db.changeReplacements([rule], false);
    expect(await db.filtered(book, ['雪']), ['雪']);
    await expectLater(db.saveReplacement(rule, {...draft, 'pattern': '('}), throwsFormatException);
    await db.changeReplacements([rule], null);
    expect(await db.replacements(), isEmpty);
  });

  test('paired loopback browser reads the book store and rejected uploads cannot name paths', () async {
    final folder = await root();
    final db = await open(folder);
    final held = <bool>{};
    final service = LibraryWeb(db, folder, wakeLock: true, locks: TransferLocks(acquire: (wifi) {
      expect(held.add(wifi), true);
      return () => expect(held.remove(wifi), true);
    }));
    // The WebSocket listener needs the adjacent port, which the OS may already have assigned.
    late int port;
    for (var attempt = 0; ; attempt++) {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = socket.port;
      await socket.close();
      try {
        await service.start('127.0.0.1', port);
        break;
      } on FormatException catch (error) {
        if (attempt >= 3 || !error.message.contains('Address already in use')) rethrow;
      }
    }
    addTearDown(service.stop);
    expect(held, {true, false});
    service.foreground(false);
    service.foreground(false);
    expect(held, isEmpty);
    service.foreground(true);
    expect(held, {true, false});
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final url = Uri.parse('http://127.0.0.1:$port/');
    final denied = await (await client.getUrl(url.resolve('getBookshelf'))).close();
    expect(denied.statusCode, 403);
    await denied.drain<void>();
    final login = await client.getUrl(url.resolve('?pair=${service.token}'));
    login.followRedirects = false;
    final response = await login.close();
    expect(response.statusCode, 303);
    final cookie = response.cookies.single;
    expect(cookie.httpOnly, isTrue);
    await response.drain<void>();
    final request = await client.getUrl(url.resolve('getBookshelf'));
    request.cookies.add(cookie);
    final result = jsonDecode(await (await request.close()).transform(utf8.decoder).join());
    expect(result['isSuccess'], true);
    expect(result['data'], isEmpty);
    await expectLater(
      service.handle(
        '/addLocalBook',
        {
          'fileName': ['../x.txt'],
        },
        '',
        'x',
        () => true,
      ),
      throwsFormatException,
    );
    final ws = await WebSocket.connect(
      'ws://127.0.0.1:${port + 1}/searchBook',
      headers: {'Cookie': 'funread=${service.token}'},
    );
    ws.add('{"key":"书"}');
    await ws.drain<void>();
    expect(ws.closeCode, 1000);
    expect(ws.closeReason, 'Search finish');
    final stopped = Completer<void>();
    service.expired = () => stopped.complete();
    final token = service.token;
    expect(await stopFromWorker('stale'), false);
    expect(await stopFromWorker(token), true);
    expect(await stopFromWorker(token), false);
    await stopped.future.timeout(const Duration(seconds: 5));
    service.foreground(true);
    expect(held, isEmpty);
    final rebound = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    await rebound.close();
    await service.start('127.0.0.1', port);
    expect(held, {true, false});
    final expired = Completer<void>();
    service.expired = () => expired.complete();
    service.timeout();
    service.timeout();
    expect(expired.isCompleted, false);
    await expired.future.timeout(const Duration(seconds: 5));
    expect(held, isEmpty);
    final restarted = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    await restarted.close();
  });

  test('shared book links only offer enabled same-origin HTTPS sources', () {
    const source = {'enabled': 1, 'bookSourceUrl': 'https://books.example/a', 'ruleBookInfo': '{}'};
    final link = Uri.parse('https://books.example/story');
    expect(matchesBookLink(source, link), isTrue);
    expect(matchesBookLink({...source, 'enabled': 0}, link), isFalse);
    for (final url in ['http://books.example', 'https://books.example.bad.net', 'https://books.example:444',
        'https://name@books.example']) {
      expect(matchesBookLink(source, Uri.parse(url)), isFalse);
    }
  });

  test('day and night bottom colors survive custom themes and Android settings', () {
    final options = androidPreferences(androidConfig({
      'bitmapCacheSize': 32, 'sourceEditMaxLine': 24,
      'barElevation': 32, 'customWelcome': true, 'dayPalette': {'bottom': 0xff112233},
      'nightPalette': {'bottom': 0xff010203},
    }));
    expect(options['customWelcome'], true);
    expect(options['barElevation'], 32);
    expect(options['sourceEditMaxLine'], 24);
    expect(options['bitmapCacheSize'], 32);
    expect(portableSettings({'sourceEditMaxLine': 9, 'bitmapCacheSize': 1025, 'userAgent': 'private'}), isEmpty);
    expect(appPalette({}, false)['bottom'], 0xffeceff8);
    expect(appPalette(options, true)['bottom'], 0xff010203);
    final saved = namedTheme(' 晴 ', false, appPalette(options, false));
    expect(mergeThemes({}, [saved]).single['bottomBackground'], '#112233');
    expect(saved['themeName'], '晴');
    expect(portableSettings({'localPassword': 'private'}), isEmpty);
  });

  test('theme import updates only selected names and rejects invalid batches', () {
    const theme = {'themeName': '海', 'primaryColor': '#333333', 'accentColor': '#555555',
      'backgroundColor': '#eeeeee', 'private': 'ignored'};
    final day = {...theme, 'themeName': '日'};
    final merged = mergeThemes({'日': day, '海': {...theme, 'accentColor': '#444444'}}, [theme]);
    expect(merged.first, day);
    expect(merged.last['accentColor'], '#555555');
    expect(merged.last.containsKey('private'), isFalse);
    expect(() => mergeThemes({}, [theme, theme]), throwsFormatException);
    expect(() => mergeThemes({}, [theme, {'themeName': '夜'}]), throwsFormatException);
  });

  test('typed Android shares route separately and imported layouts preserve existing reader data', () {
    expect(importRoute(Uri.parse('funread://source/addToBookshelf')), 'addToBookshelf');
    expect(importRoute(Uri.parse('funread://source/readConfig')), 'readConfig');
    expect(importRoute(Uri.parse('funread://booksource/importonline')), 'bookSource');
    final result = importedLayout({'volume': false}, {
      'name': '夏', 'bgType': 2, 'bgStr': '/external/path.png', 'textColor': '#000000',
      'bgStrNight': '#000000', 'textColorNight': '#ffffff', 'paragraphSpacing': 7,
    }, {'bgStr': 'data'});
    expect(result['volume'], false);
    expect(result['paragraphSpacing'], 7);
    expect(result['styles'].first, defaultPapers.first);
    expect(readingPaper(result, false)['image'], 'custom');
    expect(readingPaper(result, true)['name'], '夏夜');
    expect(jsonEncode(result), isNot(contains('/external')));
    final full = [...result['styles'] as List, ...List.filled(10, defaultPapers.last)];
    final config = {'name': '夏', 'bgStr': '#ffeecc', 'textColor': '#000000',
      'bgStrNight': '#000000', 'textColorNight': '#ffffff'};
    final updated = importedLayout({'styles': full}, config, {});
    expect(updated['styles'], hasLength(16));
    expect([updated['day'], updated['night']], [4, 5]);
    expect(readingPaper(updated, false)['background'], 0xffffeecc);
    expect(readingPaper(updated, false)['image'], isNull);
    expect(full[4]['image'], 'custom');
    final added = importedLayout(updated, {...config, 'name': '冬'}, {});
    expect(added['styles'], hasLength(18));
    expect(added['night'], 17);
    final limit = {'styles': List.filled(maxPaperSlots, defaultPapers.first)};
    expect(() => importedLayout(limit, config, {}), throwsFormatException);
    expect(() => importedLayout({}, {}, {}), throwsFormatException);
  });

  test('排版包携带日间图片和字体，主题删除后按编号找回背景', () async {
    final original = androidBackupSettings({
      'readingStyle': {'styles': [
        {...defaultPapers.first, 'image': 'custom', 'slot': 2, 'darkStatusIcon': false},
        {...defaultPapers.last, 'name': '纸张夜'},
      ], 'day': 0, 'night': 1},
    }, [{}]);
    final config = original['readConfig'].first;
    expect(config['darkStatusIcon'], false);
    final image = utf8.encode('test picture');
    final bytes = await exportReaderPackage(config, {'bgStr': image, 'textFont': utf8.encode('OTTOtest')});
    final data = await readerPackage(bytes);
    final result = importedLayout({}, data['config'], data['assets']);
    expect(base64Decode(data['assets']['bgStr']), image);
    expect(result['font'], 3);
    expect(result['fontSlot'], 0);
    final another = importedLayout(result, {...config, 'name': '另一套'}, data['assets']);
    expect(another['fontSlot'], 1);
    expect(another['styles'][result['day']]['layout']['fontSlot'], 0);
    final without = importedLayout(another, {...config, 'name': '系统'}, {});
    expect(without['font'], 0);
    expect(without, isNot(contains('fontSlot')));
    expect(customFontLayouts(without).map(fontKey), ['reader-font-0', 'reader-font-1']);
    expect(readingPaper(result, false)['darkStatusIcon'], false);
    expect(readingPaper(result, false)['image'], 'custom');
    expect(paperSlot([{'slot': 2, 'image': 'custom'}, {}, {}], 0), 2);
    expect(paperSlot([{'slot': 2, 'image': 'custom'}, {}, {}], 2), 0);
  });

  test('subscription articles accept source imports only and keep the encoded batch URL', () {
    const batch = 'https://farfarfun-read.github.io/funread-cache/dist/book/verified/part-001.json';
    for (final kind in ['bookSource', 'rssSource']) {
      final link = Uri.https('import', '/$kind', {'src': batch}).replace(scheme: 'funread');
      expect(sourceImportLink(link.toString()), isTrue);
      expect(importTarget(link), batch);
      expect(importRoute(link), kind);
    }
    for (final link in ['funread://import/addToBookshelf', 'funread://import/theme',
        'https://import/bookSource', 'funread://other/bookSource', 'javascript:alert(1)']) {
      expect(sourceImportLink(link), isFalse);
    }
  });

  test('import links cannot grant file access or override the WebDAV filename operation', () {
    expect(
      () => importTarget(Uri.parse('funread://source/bookSource?src=file:///data/secret')),
      throwsFormatException,
    );
    expect(
      () => importTarget(Uri.parse('funread://source/bookSource?src=content://other/1')),
      throwsFormatException,
    );
    expect(
      importTarget(Uri.parse('funread://source/bookSource?src=https://example.org/a')),
      'https://example.org/a',
    );
    expect(themeColor('#123456'), 0xff123456);
    expect(themeColor('blue'), isNull);
    expect(importKind(['pattern', 'name']), 'replaceRule');
    expect(importKind(['bookSourceUrl']), 'bookSource');
  });

  test('按所选顺序导出替换规则，置顶与置底复核旧记录', () async {
    final db = await open(await root());
    await db.importRules('replaceRule', [
      for (var id = 1; id <= 3; id++) {'id': id, 'name': '规则$id', 'pattern': '文本$id'},
    ]);
    final rows = (await db.replacements()).cast<Map>();
    final selected = [rows.last, rows.first];
    expect(await db.exportReplacements(selected), selected);
    await db.moveReplacements(selected, true, batch: true);
    final moved = (await db.replacements()).cast<Map>();
    expect(moved.first['id'], selected.first['id']);
    await db.moveReplacements([moved.first, moved[1]], false, batch: true);
    expect((await db.replacements()).last['id'], moved[1]['id']);
    await expectLater(db.exportReplacements([{...rows.first, 'name': '已过期'}]), throwsFormatException);
  });

  test('import is atomic and online speech receives only its phrase and speed', () async {
    final db = await open(await root());
    await expectLater(
      db.importRules('replaceRule', [
        {'pattern': 'old'},
        {'pattern': '('},
      ]),
      throwsFormatException,
    );
    expect(await db.replacements(), isEmpty);
    const dictionary = {'name': '雪', 'showRule': 'a', 'urlRule': 'b'};
    await db.importRules('dictRule', [dictionary]);
    final previous = (await db.rules('dictRules')).single;
    await db.reviewRules('dictRule', [[previous, {...dictionary, 'showRule': 'c', 'enabled': false, 'sortNumber': 7}]]);
    await expectLater(db.reviewRules('dictRule', [[previous, dictionary]]), throwsFormatException);
    final changed = (await db.rules('dictRules')).single;
    expect([changed['showRule'], changed['enabled'], changed['order']], ['c', false, 7]);
    await db.saveRule(false, changed, dictionary);
    final edited = (await db.rules('dictRules')).single;
    expect([edited['showRule'], edited['enabled'], edited['order']], ['a', false, 7]);
    const replacement = {'id': 14, 'pattern': 'abc'};
    await db.importRules('replaceRule', [replacement]);
    final Map original = (await db.replacements()).single;
    await db.reviewRules('replaceRule', [[original, {...replacement, 'replacement': 'xyz'}]]);
    expect((await db.replacements()).single['replacement'], 'xyz');
    const engine = {
      'id': 11, 'name': 'test',
      'url': 'https://example.org/?q={{java.encodeURI(speakText)}}&speed={{speakSpeed}}',
    };
    expect(await db.importRules('httpTts', [engine]), 1);
    final savedEngine = (await db.speechEngines()).single;
    expect(savedEngine['id'], 11);
    await db.reviewRules('httpTts', [[savedEngine, {...engine, 'name': 'updated'}]]);
    await expectLater(db.reviewRules('httpTts', [[savedEngine, engine]]), throwsFormatException);
    expect((await db.speechEngines()).single['name'], 'updated');
    for (final speed in [5, 10, 50]) {
      expect(speechRequest(savedEngine, 'test', speed), 'https://example.org/?q=test&speed=$speed');
    }
    expect(readingSettings({'ttsSpeechRate': 46, 'ttsFollowSys': 'false'}), isEmpty);
    const style = {'ttsSpeechRate': 45, 'ttsFollowSys': false};
    expect(readingSettings(style), style);
  });

  test('QR pairing links round trip and PDF page rows restore the selected page', () async {
    const address = 'http://192.168.1.2:1122/?pair=26ab00bcd687fed2';
    expect(scanCode(qrPixels(address), 240, 240, 240, gallery: false), address);
    final folder = await root();
    final db = await open(folder);
    final path = '${folder.path}/books/one/book.pdf';
    await File(path).create(recursive: true);
    await File(path).writeAsString('%PDF-1.5');
    await expectLater(db.importLocal(path, '画.pdf', pages: 0), throwsFormatException);
    await db.importLocal(path, '画.pdf', pages: 3);
    final pages = await db.directory(path);
    expect(pages.last['title'], '第 3 页');
    await db.progress((await db.book(path))!, pages.last, 0, DateTime.now().millisecondsSinceEpoch);
    expect((await db.book(path))!['durChapterIndex'], 2);
  });

  test('发布版本随书源、订阅和朗读引擎双版备份往返，导出不泄露本机修订号', () async {
    final db = await open(await root());
    const book = {'bookSourceUrl': 'https://source.test', 'bookSourceName': '书源', 'lastUpdateTime': '42'};
    const rss = {'sourceUrl': 'https://source.test', 'sourceName': '订阅', 'lastUpdateTime': 35};
    const engine = {'id': 9, 'name': '语音', 'url': 'https://voice.test', 'lastUpdateTime': 71};
    await db.reviewSources(false, [[null, book]]);
    await db.reviewSources(true, [[null, rss]]);
    await db.importRules('httpTts', [engine]);
    Future<void> verify(Library target) async {
      for (final (kind, rows, stamp) in [
        ('bookSource', await target.allSources(false), 42),
        ('rssSource', await target.allSources(true), 35),
        ('httpTts', await target.speechEngines(), 71),
      ]) {
        final original = rows.single['lastUpdateTime'];
        final exported = (await target.publishedSources(kind, rows)).single;
        expect(exported['lastUpdateTime'], stamp, reason: kind);
        expect(original, isNot(stamp), reason: kind);
        expect(rows.single['lastUpdateTime'], original);
        expect(exported.keys, unorderedEquals(rows.single.keys));
      }
    }
    await verify(db);
    for (final android in [false, true]) {
      final targetDir = await root(), target = await open(targetDir);
      final archive = android ? await db.backupAndroid(androidConfig({})) : await db.backup({});
      final copy = '${targetDir.path}/backups/one/copy.zip';
      await File(copy).create(recursive: true);
      await File(archive).copy(copy);
      await target.restore(copy);
      await verify(target);
    }
    final original = (await db.speechEngines()).single;
    await db.reviewRules('httpTts', [[original, {...engine, 'lastUpdateTime': 72}]]);
    await expectLater(db.deleteSpeech(original), throwsFormatException);
    expect(await db.importVersions('httpTts', await db.speechEngines()), [72]);
  });

  test('archives relocate private copies and repeated restore does not overwrite progress', () async {
    final sourceDir = await root(), targetDir = await root();
    final source = await open(sourceDir), target = await open(targetDir);
    final path = '${sourceDir.path}/books/one/book.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('第一章\n雪\n第二章\n风');
    await source.importLocal(path, '冬.txt');
    final original = (await source.directory(path)).last;
    await source.editChapter(original, null, '风雪', '雪后😀');
    final archive = await source.backup({'layout': 2});
    final copy = '${targetDir.path}/backups/one/copy.zip';
    await File(copy).create(recursive: true);
    await File(archive).copy(copy);
    final skipped = await target.restore(copy, exclude: ['local', 'settings']);
    expect(skipped['books'], 0);
    expect(skipped['settings'], isEmpty);
    expect(await target.books(), isEmpty);
    final restored = await target.restore(copy);
    expect(restored['books'], 1);
    expect(restored['settings'], {'layout': 2});
    final book = (await target.books()).single;
    expect(book['bookUrl'], startsWith(targetDir.path));
    final chapters = await target.directory(book['bookUrl']);
    expect(await target.localChapter(chapters.last), '雪后😀');
    expect(chapters.last['title'], '风雪');
    await target.editChapter(chapters.last, '雪后😀', '风雪', null);
    expect(await target.localChapter(chapters.last), '第二章\n风');
    expect(await target.hasChapterEdits(book['bookUrl']), isTrue);
    await target.editChapter(chapters.last, null, original['title'], null);
    expect(await target.hasChapterEdits(book['bookUrl']), isFalse);
    final time = DateTime.now().millisecondsSinceEpoch;
    await target.progress(book, chapters.last, 2, time);
    expect((await target.restore(copy))['books'], 0);
    expect((await target.books()).single['durChapterPos'], 2);
    expect(await target.chapterEdit(chapters.last), isNull);
    await expectLater(target.restore(archive), throwsFormatException);
    expect(portableSettings({'night': true, 'password': 'secret', 'fontSize': 1000}), {'night': true});
  });

  test('release downloads match the running Android architecture', () {
    final assets = [
      for (final abi in ['armeabi-v7a', 'arm64-v8a', 'x86_64'])
        {'name': 'funread-$abi.apk', 'browser_download_url': 'https://example.org/$abi.apk'},
    ];
    expect(releaseApk(assets, Abi.androidArm64), 1);
    expect(releaseApk(assets, Abi.androidArm), 0);
    expect(releaseApk(assets, Abi.androidX64), 2);
    assets.last['state'] = 'uploading';
    expect(releaseApk(assets, Abi.androidX64), -1);
  });

  test('只向当前通道提供更高版本的同仓库 APK，不按字符串比较版本号', () {
    const base = 'https://github.com/farfarfun-read/funread-app-flutter/releases';
    const apk = 'funread-arm64-v8a.apk';
    Map release(String tag) => {
      'tag_name': tag, 'html_url': '$base/tag/$tag', 'body': '更新说明',
      'assets': [{'name': apk, 'browser_download_url': '$base/download/$tag/$apk'}],
    };
    final next = release('v.0.0.10');
    expect(readerUpdate(next, 'v0.0.9', Abi.androidArm64)?.apk, '$base/download/v.0.0.10/$apk');
    expect(readerUpdate(next, 'v0.0.10', Abi.androidArm64), isNull);
    expect(readerUpdate(next, 'v0.1.0', Abi.androidArm64), isNull);
    expect(readerUpdate(next, 'v0.0.10debug', Abi.androidArm64)?.notes, '更新说明');
    expect(readerUpdate(next, 'v0.0.3', Abi.androidArm)!.apk, isNull);
    final hourly = release('hourly-100');
    expect(readerUpdate(hourly, 'hourly-99', Abi.androidArm64)?.apk, '$base/download/hourly-100/$apk');
    expect(readerUpdate(hourly, 'hourly-101', Abi.androidArm64), isNull);
    expect(readerUpdate(hourly, 'v0.0.3', Abi.androidArm64)!.apk, isNull);
    expect(readerUpdate(next, 'hourly-101', Abi.androidArm64)!.apk, isNull);
    for (final malformed in [
      {...next, 'body': 1}, {...next, 'assets': {}}, {...next, 'assets': [null]},
    ]) {
      expect(() => readerUpdate(malformed, 'v0.0.1', Abi.androidArm64), throwsFormatException);
    }
    next['assets'].single['browser_download_url'] = 'https://example.org/$apk';
    expect(() => readerUpdate(next, 'v0.0.1', Abi.androidArm64), throwsFormatException);
    next['html_url'] = '$base/../tag/v.0.0.10';
    expect(() => readerUpdate(next, 'v0.0.1', Abi.androidArm64), throwsFormatException);
    expect(() => readerUpdate(release('../v0.0.9'), 'v0.0.1', Abi.androidArm64), throwsFormatException);
  });

  test('numeric document URIs distinguish EPUB and archive headers from plain text', () {
    expect(sharedExtension('PK\x03\x04'.codeUnits), 'zip');
    expect(sharedExtension('${'PK\x03\x04'.padRight(30, '\x00')}mimetypeapplication/epub+zip'.codeUnits), 'epub');
    expect(sharedExtension('7z\xbc\xaf\x27\x1c'.codeUnits), '7z');
    expect(sharedExtension('Rar!\x1a\x07'.codeUnits), 'rar');
    expect(sharedExtension('%PDF-1.7'.codeUnits), 'pdf');
    expect(sharedExtension('PK'.codeUnits), 'txt');
    expect(sharedConfig('[{"bookSourceName":"雪","bookSourceUrl":"https://example.invalid"}]'), true);
    expect(sharedConfig('[{"name":"雪","author":"甲"}]'), true);
    for (final plain in ['[序章] 正文', '[]', '{"chapter":1}', '[1,2]']) {
      expect(sharedConfig(plain), false);
    }
  });

  test('书架六列布局和等待更新数量可通过原版设置往返', () {
    final values = androidPreferences(androidConfig({'layout': 4, 'waitCount': true, 'folders': true}));
    expect(values['layout'], 4);
    expect(values['waitCount'], true);
    expect(values['folders'], true);
  });

  test('添加网址优先使用启用的同站书源，回退规则须匹配完整网址', () async {
    final target = Uri.parse('https://example.org/book/12');
    final direct = {'enabled': 1, 'bookSourceUrl': target.origin};
    final rule = {'enabled': 1, 'bookSourceUrl': 'https://other.org', 'bookUrlPattern': r'https://example\.org/book/\d+'};
    final rows = [
      {...direct, 'enabled': 0}, {...rule, 'bookUrlPattern': '['}, rule,
    ];
    expect(await bookSourceForUrl(target, [...rows, direct]), direct);
    expect(await bookSourceForUrl(target, rows), rule);
    expect(await bookSourceForUrl(Uri.parse('$target/other'), rows), isNull);
  });

  test('legacy shelf export hides file paths and import matches both title and author', () {
    final rows = shelfList([
      {'name': '雨', 'author': '甲', 'intro': 'a', 'customIntro': 'b', 'bookUrl': '/private', 'origin': 's'},
      {'name': '雨', 'author': '乙'},
    ]);
    expect(rows.first, {'name': '雨', 'author': '甲', 'intro': 'b'});
    expect(rows.last, {'name': '雨', 'author': '乙'});
    expect(shelfTitles([...rows, ...rows, {'name': '  '}]), {('雨', '甲'), ('雨', '乙')});
    expect(() => shelfTitles([{'name': 123}]), throwsFormatException);
  });

  test('managed papers are staged in native backups and fall back to color for Android', () async {
    final folder = await root();
    final db = await open(folder);
    final options = portableSettings({
      'readingStyle': {
        'styles': [
          {'image': 'custom', 'name': '本地', 'background': 0xff123456, 'color': 0xffffffff},
        ],
      },
    });
    final bytes = await File('assets/bg/山水画.jpg').readAsBytes();
    await File('${folder.path}/paper-0').writeAsBytes(bytes);
    final zip = await db.backup(options);
    await db.restore(zip);
    expect(await File('${File(zip).parent.path}/paper-0').readAsBytes(), bytes);
    final config = androidBackupSettings(options, [{}])['readConfig'].first;
    expect(config['bgType'], 0);
    expect(config['bgStr'], '#ff123456');
  });

  test('Android language and display modes round trip and only bundled locales are selectable', () {
    for (final locale in appLanguages.values) {
      expect(File('assets/strings/$locale.json').existsSync(), isTrue);
    }
    for (final mode in ['0', '1', '2', '3']) {
      for (final language in ['auto', 'zh', 'tw', 'en']) {
        final settings = androidPreferences(androidConfig({'language': language, 'themeMode': mode}));
        expect(settings['language'], language);
        expect(displayMode(settings), mode);
      }
    }
    expect(portableSettings({'language': '../private', 'themeMode': '99'}), isEmpty);
    expect(displayMode({'night': true}), '2');
    expect(displayMode({'night': false}), '1');
  });

  test('reader screen overrides round trip without accepting invalid modes', () {
    final options = androidPreferences(androidConfig({
      'readingStyle': {
        'tocCountWords': false, 'tocUiUseReplace': true, 'ttsEngine': '123', 'pageTouchSlop': 39, 'preDownloadNum': 0, 'seconds': 1, 'selectText': false, 'keepLight': '300', 'screenOrientation': '4', 'brightnessAuto': false, 'brightness': 50,
        'nightBrightness': 22, 'hideStatusBar': true, 'hideNavigationBar': false,
      },
    }));
    final style = options['readingStyle'];
    expect(style['screenOrientation'], '4');
    expect(style['keepLight'], '300');
    expect(style['tocCountWords'], false);
    expect(style['tocUiUseReplace'], true);
    expect(style['ttsEngine'], '123');
    expect(androidPreferences('<map><string name="appTtsEngine">42</string></map>')['readingStyle']['ttsEngine'], '42');
    final network = androidPreferences(androidConfig({'webPort': 4444, 'threadCount': 2}));
    expect(network['webPort'], 4444);
    expect(network['threadCount'], 2);
    expect(portableSettings({'webPort': 80, 'threadCount': 0}), isEmpty);
    expect(speechChoice('{"value":"com.example.voice","token":"secret"}'), '{"title":"","value":"com.example.voice"}');
    expect(speechChoice('{"value":"https://example.invalid"}'), isNull);
    expect(style['pageTouchSlop'], 39);
    expect(style['preDownloadNum'], 0);
    expect(style['seconds'], 1);
    expect(style['selectText'], false);
    expect(style['brightnessAuto'], false);
    expect(style['brightness'], 50);
    expect(style['nightBrightness'], 22);
    expect(style['hideStatusBar'], true);
    expect(style['hideNavigationBar'], false);
    expect(readingSettings({'screenOrientation': '9', 'keepLight': '-2', 'brightness': 300}), isEmpty);
  });

  test('only packaged reading backgrounds can be restored from Android styles', () {
    for (final name in paperImages) {
      expect(File('assets/bg/$name').existsSync(), isTrue);
    }
    final options = androidSettings({
      'readConfig': [
        {'bgType': 1, 'bgStr': '山水画.jpg', 'bgAlpha': 65, 'textColor': '#111111'},
        {'bgType': 1, 'bgStr': '../private.jpg', 'textColor': '#111111'},
      ],
    });
    expect(options['readingStyle']['styles'].single['image'], '山水画.jpg');
    final config = androidBackupSettings(options, [{}])['readConfig'].first;
    expect(config['bgType'], 1);
    expect(config['bgAlpha'], 65);
    expect(config['bgStr'], '山水画.jpg');
  });

  test('Android shared layout, active papers and theme survive ZIP without external paths', () async {
    final db = await open(await root());
    final options = androidSettings({
      'themeMode': '2',
      'showMangaUi': false, 'disableMangaScale': false, 'enableMangaHorizontalScroll': true,
      'hideMangaTitle': true, 'mangaPreDownloadNum': 0, 'mangaAutoPageSpeed': 9999,
      'mangaColorFilter': '{"l":23,"a":8}', 'mangaFooterConfig': '{"hideChapter":true}',
      'mangaEInkThreshold': 231,
      'textFullJustify': false,
      'doubleHorizontalPage': '3',
      'colorPrimaryNight': -1,
      'readStyleSelect': 1,
      'shareLayout': true,
      'exportCharset': 'GB18030', 'bookExportFileName': 'name + " - " + author',
      'readConfig': [
        {},
        {'name': '雪', 'bgStr': '#ffffff', 'textColor': '#111111', 'bgStrNight': '#222222', 'textColorNight': '#eeeeee'},
      ],
      'shareReadConfig': {
        'tipHeaderLeft': 7, 'tipFooterRight': 6, 'showHeaderLine': true, 'headerMode': 1, 'footerMode': 0,
        for (final (i, key) in paddingKeys.indexed) key: i + 1,
        'paragraphSpacing': 3, 'titleMode': 1, 'titleSize': 6, 'titleTopSpacing': 8, 'titleBottomSpacing': 9,
        'textSize': 25, 'textBold': 1, 'underline': true, 'pageAnim': 0, 'pageAnimEInk': 3, 'paragraphIndent': '　　',
        'letterSpacing': 0.04, 'textFont': '/private/font.ttf',
      },
      'themeConfig': [
        {'themeName': '雪', 'primaryColor': '#ffffff', 'accentColor': '#aaaaaa', 'backgroundColor': '#eeeeee', 'token': 'secret'},
      ],
    });
    final defaults = jsonDecode(await File('android/app/src/main/assets/defaultData/readConfig.json').readAsString());
    final payload = androidBackupSettings(options, defaults);
    expect(payload['readConfig'].length, greaterThanOrEqualTo(5));
    expect(jsonEncode(payload), isNot(contains('secret')));
    expect(jsonEncode(payload), isNot(contains('/private')));
    final archive = await db.backupAndroid(payload);
    final restored = androidSettings((await db.restore(archive))['settings']);
    expect(restored['mangaFlags'], 512 | 16);
    expect(restored['showMangaUi'], isFalse);
    expect(restored['mangaPreDownloadNum'], 0);
    expect(restored['mangaSpeed'], 9999);
    expect(restored['mangaThreshold'], 231);
    expect(jsonDecode(restored['mangaColor'])['l'], 23);
    expect(jsonDecode(restored['mangaFooter'])['hideChapter'], isTrue);
    expect(restored['night'], true);
    expect(restored['nightPalette'], {'primary': 0xffffffff});
    expect(restored['themeConfig'].single['themeName'], '雪');
    expect(restored['fontSize'], 25);
    expect(restored['exportCharset'], 'GB18030');
    expect(restored['bookExportFileName'], 'name + " - " + author');
    final style = restored['readingStyle'];
    expect(style['shareLayout'], true);
    expect(style['titleMode'], 1);
    expect(style['titleSize'], 6);
    expect(style['paragraphSpacing'], 3);
    for (final (i, key) in paddingKeys.indexed) {
      expect(style[key], i + 1, reason: key);
    }
    expect(style['tipHeaderLeft'], 7);
    expect(style['tipFooterRight'], 6);
    expect(style['headerMode'], 1);
    expect(style['showHeaderLine'], true);
    expect(pageTips(2, 4, 0, 2), ['3/4', '1/2', '62.5%', '1/2  62.5%']);
    expect(style['titleTopSpacing'], 8);
    expect(style['titleBottomSpacing'], 9);
    expect(style['animation'], 5);
    final ink = readerAnimations(style, true);
    expect(ink['animation'], 4);
    final saved = readerAnimations({...ink, 'animation': 0}, true);
    expect(saved['animation'], 5);
    expect(saved['inkAnimation'], 0);
    expect(style['justify'], false);
    expect(style['underline'], true);
    expect(style['doubleHorizontalPage'], '3');
    expect(style['indent'], 2);
    expect(style['letters'], 10);
    expect(style['weight'], 1);
    expect(readingPaper(style, true)['background'], 0xff222222);
    expect(readingPaper(style, false)['color'], 0xff111111);
  });

  test('Android preferences preserve supported options without importing secrets or consent', () {
    final settings = androidPreferences("""
      <map>
        <boolean name="privacy" value="true"/>
        <boolean name="showDiscovery" value="false"/>
        <string name="defaultHomePage">rss</string>
        <string name="progressBarBehavior">chapter</string>
        <string name="prevKeyCodes">29,4,111,67,29,0,99999</string>
        <string name="webDavPassword">secret</string>
        <int name="bookGroupStyle" value="1"/>
        <int name="bookshelfLayout" value="999"/>
        <int name="clickActionBottomRight" value="13"/>
        <int name="chineseConverterType" value="2"/>
        <boolean name="ttsFollowSys" value="false"/>
        <boolean name="readAloudByPage" value="true"/>
        <boolean name="streamReadAloudAudio" value="true"/>
        <int name="ttsTimer" value="180"/>
      </map>
    """);
    expect(settings['showDiscovery'], false);
    expect(settings['defaultHomePage'], 'rss');
    expect(settings['readingStyle']['progressBarBehavior'], 'chapter');
    expect(settings['readingStyle']['prevKeyCodes'], '29');
    expect(settings['folders'], true);
    expect(settings.keys, isNot(contains('layout')));
    expect(settings.keys, isNot(contains('privacy')));
    expect(jsonEncode(settings), isNot(contains('secret')));
    expect(settings['readingStyle']['taps'].last, 13);
    expect(settings['readingStyle']['converter'], 2);
    expect(settings['readingStyle']['ttsFollowSys'], false);
    expect(settings['readingStyle']['readAloudByPage'], true);
    expect(settings['readingStyle']['streamReadAloudAudio'], true);
    expect(androidPreferences(androidConfig(settings))['readingStyle']['streamReadAloudAudio'], true);
    expect(settings['readingStyle']['ttsTimer'], 180);
    expect(readingSettings({'ttsTimer': 181, 'readAloudByPage': 1}), isEmpty);
  });

  test('reconnecting cannot replace an existing private file or leave an orphan copy', () async {
    final folder = await root();
    final db = await open(folder);
    Future<void> save(String path) async {
      await File(path).writeAsString('第一章\n山水');
    }
    final url = await importPrivateBook(db, folder, '冬.txt', save);
    expect((await privateBookFile(folder, url))?.path, url);
    final outside = await File('${folder.path}/book.txt').create();
    expect(await privateBookFile(folder, outside.path), isNull);
    final link = await Link('${File(url).parent.path}/book.md').create(outside.path);
    expect(await privateBookFile(folder, link.path), isNull);
    expect(await privateBookFile(folder, '${File(url).parent.path}/../../book.txt'), isNull);
    final original = (await db.book(url))!;
    await expectLater(importPrivateBook(db, folder, '春.txt', save, previous: original), throwsFormatException);
    expect((await db.books()).single['bookUrl'], url);
    expect(await Directory('${folder.path}/books').list().length, 1);
  });

  test('Android export restores only supported settings and never exports local paths', () async {
    final folder = await root();
    final db = await open(folder);
    final path = '${folder.path}/books/one/book.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('第一章\n雪');
    await db.importLocal(path, '冬.txt');
    final config = androidConfig({
      'password': 'secret',
      'defaultHomePage': 'rss',
      'readingStyle': {'progressBarBehavior': 'chapter', 'taps': defaultTaps({'clickActionTopLeft': 8})},
    });
    expect(config, isNot(contains('secret')));
    final archive = await db.backupAndroid(config);
    final result = await db.restore(archive);
    expect(result['androidLocalPending'], 0);
    expect(result['books'], 0);
    final settings = androidSettings(result['settings']);
    expect(settings, androidPreferences(config));
    expect(settings['readingStyle']['taps'].first, 17);
    expect(settings['readingStyle']['progressBarBehavior'], 'chapter');
  });

  test('automatic sync isolates the selected URL and rejects ambiguous progress files', () {
    final first = {'bookUrl': 'one', 'name': '月', 'author': '甲'};
    final second = {...first, 'bookUrl': 'two'};
    final third = {...first, 'bookUrl': 'three', 'author': '乙'};
    final books = [first, second, third];
    expect(progressBooks(books, 'three'), [third]);
    expect(progressBooks(books, 'removed'), isEmpty);
    expect(() => progressBooks(books, 'one'), throwsFormatException);
    expect(() => progressBooks(books, null), throwsFormatException);
  });

  test('Room upgrade reads WebDAV rows without trusting unknown or corrupt server configs', () {
    final config = jsonEncode({'url': 'https://example.org', 'username': 'reader', 'password': 'sample'});
    final rows = [
      {'type': 'WEBDAV', 'name': 'old', 'config': config},
      {'type': 'OTHER', 'name': 'skip', 'config': config},
      {'type': 'WEBDAV', 'name': 'bad', 'config': '{'},
    ];
    expect(restoredServers(rows, []), {'old': ['https://example.org/', 'reader', 'sample']});
    expect(restoredServers(rows, ['old']), isEmpty);
  });

  test('account import skips untrusted URLs, hidden controls, invalid data and existing names', () {
    final choices = restoredServers([
      ['old', 'https://old.org', 'user', 'pass'],
      ['one', 'https://example.org/books', 'user', 'pass'],
      ['one', 'https://other.org', 'user', 'pass'],
      ['two', 'http://example.org', 'user', 'pass'],
      ['bad', 'https://x@example.org', 'user', 'pass'],
      ['hide', 'https://example.org', 'user\nexample', 'pass'],
      [null],
    ], ['old']);
    expect(choices, {'one': ['https://example.org/books/', 'user', 'pass']});
    expect(portableSettings({'servers': choices}), isEmpty);
  });

  test('WebDAV rejects credentials in URLs and only applies a matching later chapter', () async {
    expect(() => Dav('http://example.org/', 'a', 'b'), throwsFormatException);
    expect(() => Dav('https://a:b@example.org/', 'a', 'b'), throwsFormatException);
    final dir = await root();
    final db = await open(dir);
    final path = '${dir.path}/books/one/book.txt';
    await File(path).create(recursive: true);
    await File(path).writeAsString('第一章\n水\n第二章\n月');
    await db.importLocal(path, '水月.txt');
    final book = (await db.books()).single;
    final data = await db.syncProgress(book, null);
    expect(data.first, 'upload');
    final remote = jsonDecode(data[1]);
    remote['durChapterIndex'] = 1;
    remote['durChapterTitle'] = '错误';
    await expectLater(db.syncProgress(book, jsonEncode(remote)), throwsFormatException);
    remote['durChapterTitle'] = '第二章';
    expect(await db.syncProgress(book, jsonEncode(remote)), ['download']);
    await expectLater(db.syncProgress(book, jsonEncode(remote)), throwsFormatException);
    expect((await db.books()).single['durChapterIndex'], 1);
  });

  for (final rss in [false, true]) {
    test('手动拖动保留隐藏来源的顺序，拒绝过期排序并支持反序 rss=$rss', () async {
      final db = await open(await root());
      final url = rss ? 'sourceUrl' : 'bookSourceUrl';
      final name = rss ? 'sourceName' : 'bookSourceName';
      await db.importSources(rss, false, [
        for (final id in ['a', 'b', 'c']) {url: id, name: id},
      ]);
      final before = await db.allSources(rss);
      final visible = [before.first, before.last];
      await db.reorderSources(rss, visible, 0, 1, reverse: false);
      final after = await db.allSources(rss);
      expect(after.map((row) => row[url]), before.reversed.map((row) => row[url]));
      await expectLater(db.reorderSources(rss, visible, 0, 1, reverse: false), throwsFormatException);
      await db.reorderSources(rss, after.reversed.toList(), 0, 2, reverse: true);
      expect((await db.allSources(rss)).map((row) => row[url]), [after.last[url], after.first[url], after[1][url]]);
    });

    test('批量添加和移除分组保留其它名称，遇到过期记录整批回滚 rss=$rss', () async {
      final db = await open(await root());
      final url = rss ? 'sourceUrl' : 'bookSourceUrl';
      final name = rss ? 'sourceName' : 'bookSourceName';
      final group = rss ? 'sourceGroup' : 'bookSourceGroup';
      await db.importSources(rss, false, [
        for (final id in ['a', 'b']) {url: id, name: id, group: '原组，$id组'},
      ]);
      final before = await db.allSources(rss);
      await db.changeSources(rss, before, '添加分组', group: '新组；原组');
      final after = await db.allSources(rss);
      for (final row in after) {
        expect(row[group], '原组,${row[url]}组,新组');
      }
      await db.changeSources(rss, [after.last], '移除分组', group: '原组');
      await expectLater(db.changeSources(rss, after, '移除分组', group: '新组'), throwsFormatException);
      expect((await db.source(rss, after.first[url]))[group], after.first[group]);
      await db.changeSources(rss, await db.allSources(rss), '移除分组', group: '原组,新组');
      for (final row in await db.allSources(rss)) {
        expect(row[group], '${row[url]}组');
      }
    });

    test('来源版本按条比较，重开、手动回退和编辑不会复用旧授权或覆盖新记录 rss=$rss', () async {
      final directory = await root();
      final initial = await Library.open(directory.path, 'zh_CN');
      final kind = rss ? 'rssSource' : 'bookSource';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      final name = rss ? 'sourceName' : 'bookSourceName';
      final one = {key: 'a', name: '甲', 'lastUpdateTime': 42};
      final two = {key: 'b', name: '乙', 'lastUpdateTime': 65};
      try {
        await initial.reviewSources(rss, [[null, one], [null, two]]);
      } finally {
        await initial.close();
      }
      final db = await open(directory);
      final first = await db.source(rss, 'a'), second = await db.source(rss, 'b');
      expect(await db.importVersions(kind, [second, first]), [65, 42]);
      expect(first['lastUpdateTime'], isNot(42));
      await db.reviewSources(rss, [[first, {...one, 'lastUpdateTime': 20}]]);
      final rolledBack = await db.source(rss, 'a');
      expect(rolledBack['lastUpdateTime'], greaterThan(first['lastUpdateTime']));
      expect(await db.importVersions(kind, [rolledBack]), [20]);
      await expectLater(db.reviewSources(rss, [[second, {...two, 'lastUpdateTime': 74}], [first, one]]),
          throwsFormatException);
      expect(await db.importVersions(kind, [await db.source(rss, 'b')]), [65]);
      await db.editSource(rss, rolledBack, {...rolledBack, name: '改名'});
      final edited = await db.source(rss, 'a');
      expect(await db.importVersions(kind, [edited]), [edited['lastUpdateTime']]);
      await db.removeSource(rss, second);
      await db.reviewSources(rss, [[null, {key: 'b', name: '重建'}]]);
      expect(await db.importVersions(kind, [await db.source(rss, 'b')]), [0]);
    });

    test('Web 列表和单条读取返回发布时间，删除校验已读版本和完整内容 rss=$rss', () async {
      final dir = await root();
      final db = await open(dir);
      final web = LibraryWeb(db, dir);
      final kind = rss ? 'RssSource' : 'BookSource';
      final key = rss ? 'sourceUrl' : 'bookSourceUrl', name = rss ? 'sourceName' : 'bookSourceName';
      const first = 'https://first.invalid', second = 'https://second.invalid';
      Map source(String url, String rule) => {
        key: url, name: '测试来源', 'lastUpdateTime': 42,
        'ruleContent': rss ? rule : {'content': rule, 'nextContentUrl': 'a'},
      };
      Future<Map> read() async => await web.handle('/get$kind', {'url': [second]}, '', null, () => true) as Map;
      Future<List<Map>> list() async =>
          (await web.handle('/get${kind}s', {}, '', null, () => true) as List).cast<Map>();
      Future<Object?> remove(List<Map> rows, {LibraryWeb? client, bool live = true}) =>
          (client ?? web).handle('/delete${kind}s', {}, jsonEncode(rows), null, () => live);
      await db.reviewSources(rss, [[null, source(first, 'one')], [null, source(second, 'two')]]);
      final initial = await list();
      expect(initial.map((item) => item['lastUpdateTime']), [42, 42]);
      final original = initial.singleWhere((item) => item[key] == first);
      final previous = await read();
      expect(previous, initial.singleWhere((item) => item[key] == second));
      expect(previous['enabled'], isTrue);
      expect(previous['ruleContent'], source(second, 'two')['ruleContent']);
      final snapshot = await db.source(rss, second);
      expect(snapshot['lastUpdateTime'], isNot(42));
      expect(previous.keys, unorderedEquals(snapshot.keys));
      await expectLater(remove([previous], client: LibraryWeb(db, dir)), throwsFormatException);
      await expectLater(remove([previous, previous]), throwsFormatException);
      await expectLater(remove([{...previous, 'lastUpdateTime': -1}]), throwsFormatException);
      await expectLater(remove([previous], live: false), throwsFormatException);

      // Both versions have the same public date, address and display name.
      await db.reviewSources(rss, [[snapshot, source(second, 'updated')]]);
      await expectLater(remove([original, previous]), throwsFormatException);
      final latest = await read();
      expect(latest['lastUpdateTime'], 42);
      expect(latest['ruleContent'], source(second, 'updated')['ruleContent']);
      await expectLater(remove([original, previous]), throwsFormatException);
      expect(await db.allSources(rss), hasLength(2));
      // An identical reimport can invalidate a session without altering the exported fields.
      final saved = await db.source(rss, second);
      await db.reviewSources(rss, [[saved, source(second, 'updated')]]);
      expect((await db.source(rss, second))['lastUpdateTime'], isNot(saved['lastUpdateTime']));
      await expectLater(remove([latest]), throwsFormatException);
      final reread = await read();
      expect(reread, latest);
      await db.changeSources(rss, [await db.source(rss, second)], '分组', group: '更新后的分组');
      await expectLater(remove([original, reread]), throwsFormatException);
      final current = await read();
      expect(current[rss ? 'sourceGroup' : 'bookSourceGroup'], '更新后的分组');
      expect(await remove([current]), '');
      expect(await db.allSources(rss), hasLength(1));
      expect(await remove([original]), '');
      expect(await list(), isEmpty);
    });

    test('group and edit refuse stale source snapshots rss=$rss', () async {
      final db = await open(await root());
      final url = rss ? 'sourceUrl' : 'bookSourceUrl',
          name = rss ? 'sourceName' : 'bookSourceName',
          group = rss ? 'sourceGroup' : 'bookSourceGroup';
      await db.importSources(rss, false, [
        for (final key in ['a', 'b']) {url: key, name: key},
      ]);
      final initial = await db.allSources(rss);
      await db.changeSources(rss, [initial.last], '分组', group: '图文');
      await expectLater(db.changeSources(rss, initial, '分组', group: '新组'), throwsFormatException);
      expect((await db.source(rss, initial.first[url]))[group], isNull);
      await expectLater(db.editSource(rss, initial.last, initial.last), throwsFormatException);
      final current = await db.source(rss, initial.last[url]);
      await db.editSource(rss, current, {...current, name: '更新'});
      expect((await db.source(rss, current[url]))[name], '更新');
      await expectLater(db.editSource(rss, current, current), throwsFormatException);
      await expectLater(db.reviewSources(rss, [[current, current]]), throwsFormatException);
      final fresh = await db.source(rss, current[url]);
      expect(await db.reviewSources(rss, [[fresh, {...fresh, name: '覆盖'}], [null, {url: 'c', name: '新增'}]]), 2);
      expect((await db.source(rss, current[url]))[name], '覆盖');
    });
  }

  test('RSS expressions and private source state stay separate from exported book rules', () {
    const expression = '{{source.getVariable()}}';
    expect(
      webSource({
        'sourceUrl': 'https://example.org',
        'ruleContent': expression,
        '#variable': 'private',
        '#session': true,
        #variable: 'private variable',
        #session: true,
      }),
      {'sourceUrl': 'https://example.org', 'ruleContent': expression},
    );
    expect(webSource({'bookSourceUrl': 'https://example.org', 'ruleContent': '{"content":"p"}'})['ruleContent'], {
      'content': 'p',
    });
  });

  test('feed changes invalidate pending refreshes, not saved articles', () async {
    final db = await open(await root());
    const origin = 'https://example.org/rss';
    const link = 'https://example.org/post';
    final rows = [
      {'sourceUrl': origin, 'sourceName': '示例'},
    ];
    expect(await db.importSources(true, false, rows), 1);
    expect(await db.importSources(true, false, rows), 0);
    final source = await db.source(true, origin);
    final articles = [
      {'origin': origin, 'link': link, 'title': '标题', 'sort': '', 'group': '文', 'read': false},
    ];
    await db.saveArticles(source, '', articles);
    await db.saveVariable(origin, '', '新闻');
    await expectLater(db.saveVariable(origin, '', 'stale'), throwsFormatException);
    final runtime = await db.runtimeSource(source);
    expect(sourceUrlRule('@js:source.getVariable()', runtime, '', 1), '新闻');
    await db.articleContent(source, link, '正文');
    await db.starArticle(origin, link);
    await db.readArticle(link, '标题');
    expect((await db.articles(origin, '')).single['read'], true);
    await db.removeSource(true, source);
    await expectLater(db.saveArticles(source, '', articles), throwsFormatException);
    expect(await db.articles(origin, ''), isEmpty);
    expect((await db.favorite(origin, link))!['content'], '正文');
    expect(await db.sourceVariable(origin), '');
    expect((await db.favorite(origin, link))!['title'], '标题');
    expect((await db.rssHistory()).single['record'], link);
  });

  test('XPath attributes, CSS fallbacks, JSON slices and recursive predicates', () {
    const doc = '<ul><li><a href="a">甲</a></li><li><a href="b">乙</a></li></ul>';
    final rows = sourceRows(
      doc,
      Uri.parse('https://example.org/'),
      {'list': '@XPath://ul/li', 'name': '@XPath:.//a/text()', 'path': '@XPath:.//a/@href'},
      'list',
      {'name': 'name', 'link': 'path'},
    );
    expect(rows, [
      {'name': '甲', 'link': 'https://example.org/a'},
      {'name': '乙', 'link': 'https://example.org/b'},
    ]);
    final values = {
      'groups': [
        {
          'books': [
            {'price': 3, 'name': 'a'},
            {'price': 5, 'name': 'b'},
          ],
        },
      ],
      'backup': 'yes',
      'users': [1, 2, 3, 4],
    };
    expect(sourceField(values, r'$..books[?(@.price >= 4)].name'), 'b');
    expect(sourceField(values, r'$.users[-1,0]'), '4\n1');
    expect(sourceField(values, r'$.users[1:4:2]'), '2\n4');
    expect(sourceField(values, r'$.users[::2]%%$.users[1::2]'), '1\n2\n3\n4');
    expect(sourceField(values, r'$.missing||$.backup'), 'yes');
    expect(sourceField(values, r'$.backup&&$.users[-1]'), 'yes\n4');
    expect(() => sourceField(values, r'$.users[::0]'), throwsFormatException);
  });

  test('列表规则展开直接命中的 JSON 数组，空数组回退，通配符保留每行结构', () {
    List names(String list, String field) => sourceRows(
      '{"empty":[],"data":{"list":[{"title":"甲"},{"title":"乙"}]},"matrix":[["丙","丁"]]}',
      Uri.parse('https://example.org/'),
      {'list': list, 'name': field}, 'list', {'name': 'name'},
    ).map((row) => row['name']).toList();
    expect(names(r'$.empty||$.data.list', r'$.title'), ['甲', '乙']);
    expect(names(r'$.data.list[*]', r'$.title'), ['甲', '乙']);
    expect(names(r'$.matrix[*]', r'$[1]'), ['丁']);
  });

  test('JSON and HTML source fields retain order and resolve relative links', () {
    final base = Uri.parse('https://example.org/index/');
    final feeds = sourceRows(
      '{"items":[{"title":"文章","page_url":"../post"}]}',
      base,
      {'list': r'$.items[*]', 'name': r'$.title', 'url': r'$.page_url'},
      'list',
      {'title': 'name', 'link': 'url'},
    );
    expect(feeds.single, {'title': '文章', 'link': 'https://example.org/post'});
    final rows = sourceRows(
      '<ul><li><a href="1"> 甲 </a></li><li><a href="/2">乙</a></li></ul>',
      base,
      {'list': '-li', 'name': 'a@text', 'path': 'a@href'},
      'list',
      {'name': 'name', 'url': 'path'},
    );
    expect(rows.first, {'name': '乙', 'url': 'https://example.org/2'});
    expect(rows.last['url'], 'https://example.org/index/1');
    final books = sourceRows('<div><b>校园</b><p>青春##故事</p><i>展开收起</i></div>',
        Uri.parse('https://example.org'), {
          'bookList': 'div', 'intro': '标签：{{@@b@text}}{{@@p@all}}{{@@i@text}}##展开收起',
        }, 'bookList', {'intro': 'intro'});
    expect(books.single['intro'], '标签：校园青春##故事');
    expect(sourceField({'v': '修订 第12章'}, r'$.v##修订 ##'), '第12章');
  });

  test('章节地址按目录解析，购买脚本可返回网页或成功状态，不执行非网页跳转', () async {
    const book = {'origin': 'https://books.example', 'tocUrl': 'https://books.example/toc/index'};
    const row = {'title': '雪', 'url': '1?q=test, {"method":"POST"}'};
    expect(chapterUri(book, row).toString(), 'https://books.example/toc/1?q=test');
    expect(chapterUri({'origin': 'loc_book'}, row), isNull);
    expect(chapterUri(book, {'url': 'file:///tmp/a'}), isNull);
    expect(chapterUri(book, {'url': 'https://user@books.example/1'}), isNull);
    const source = {'bookSourceUrl': 'https://books.example/base', 'loginUrl': '/login'};
    expect(chapterWebSource(source, chapterUri(book, row)!), same(source));
    for (final link in ['http://books.example', 'https://other.example', 'https://books.example:8443']) {
      expect(chapterWebSource(source, Uri.parse(link)), isNull);
    }
    Future<Uri?> pay(String script) => chapterPayment({
      'bookSourceUrl': book['origin'], 'ruleContent': {'payAction': script},
    }, book, row);
    expect((await pay('chapter.title == "雪" ? baseUrl : null')).toString(), 'https://books.example/toc/1?q=test');
    expect((await pay('https://books.example/buy/{{chapter.index + 1}}?title={{java.get("title")}}'))
        ?.queryParameters['title'], '雪');
    expect(await pay('true'), isNull);
    for (final script in ['', 'false', '"javascript:alert(1)"', '"https://user@books.example/"']) {
      await expectLater(pay(script), throwsFormatException);
    }
  });

  test('来源允许局域网和 VPN 地址，拒绝非网页协议与内嵌凭据', () {
    for (final url in [
      'file:///etc/hosts',
      'content://book/1',
      'javascript:alert(1)',
      'https://user:pass@example.org',
    ]) {
      expect(() => sourceUri(url), throwsFormatException);
    }
    for (final url in ['http://127.0.0.1:8080', 'http://192.168.1.20', 'http://10.1.2.3',
        'https://100.64.0.2', 'http://[fd00::1]', 'http://[::1]']) {
      final uri = sourceUri(url);
      final source = {'bookSourceUrl': url, 'enabled': 1, 'ruleBookInfo': {}};
      expect(scriptUri('/feed', source), uri.resolve('/feed'));
      expect(matchesBookLink(source, uri.resolve('/book')), isTrue);
      if (uri.scheme == 'http') {
        expect(() => loginPost(source, '/login,{"method":"POST","body":"pass=secret"}'), throwsFormatException);
      }
    }
  });

  test('script URL expressions, inline libraries and field transformations share the source contract', () {
    const source = {
      'bookSourceUrl': 'https://example.org',
      'jsLib': "function name(value) { return '《'+value+'》'; }",
    };
    expect(sourceUrlRule('/search?q={{key}}&p={{page+2}}', source, 'a&b', 3), '/search?q=a%26b&p=5');
    final rows = sourceRows(
      '{"items":[{"title":"书"}]}',
      Uri.parse('https://example.org'),
      {'list': '@js:JSON.parse(result).items', 'title': r'$.title@js:name(result)'},
      'list',
      {'name': 'title'},
      source: source,
    );
    expect(rows.single['name'], '《书》');
    expect(() => sourceScript('throw new Error("bad")', const {}), throwsFormatException);
    expect(sourceScript('typeof process', const {}), 'undefined');
    expect(sourceScript('java.base64Decode(java.base64Encode(result))', {'result': '雪😀'}), '雪😀');
  });

  test('remote files never escape the account directory and conditional deletion needs strong tags', () {
    final legacy = ['https://example.org/reader/', 'user', 'pass', false];
    final dav = Dav.saved(legacy);
    expect(dav.root.toString(), legacy.first);
    final nested = Dav.saved([...legacy, '书 架', '手机', false]);
    addTearDown(nested.close);
    expect(nested.root.pathSegments, ['reader', '书 架', '']);
    addTearDown(dav.close);
    expect(dav.path(['书 架', 'a+b.txt']), '%E4%B9%A6%20%E6%9E%B6/a%2Bb.txt');
    for (final invalid in ['..', 'a/b', 'a\\b', '%2F', 'https://evil.invalid']) {
      expect(() => dav.path([invalid]), throwsFormatException);
      expect(() => Dav.saved([...legacy, invalid]), throwsFormatException);
    }
    final entries = dav.children('''<multistatus xmlns="DAV:">
      <response><href>/reader/</href></response>
      <response><href>/reader/../secret.txt</href></response>
      <response><href>https://other.org/reader/wrong.txt</href></response>
      <response><href>/reader/a.txt</href><getetag>"a"</getetag></response>
      <response><href>/reader/b.pdf</href><getetag>W/"b"</getetag></response>
    </multistatus>''', []);
    expect(entries.map((r) => r['name']), ['a.txt', 'b.pdf']);
    expect(entries.map((r) => r['deletable']), [true, false]);
    expect(dav.backupNames('''<multistatus xmlns="DAV:">
      <response><href>/reader/backup.zip</href></response>
      <response><href>/reader/backup2026-01-02-手机.zip</href></response>
      <response><href>/reader/FunRead-456-手机.zip</href></response>
      <response><href>/reader/FunRead-123.zip</href></response>
      <response><href>/reader/sub/backup.zip</href></response>
      <response><href>/other/backup.zip</href></response>
    </multistatus>'''), ['backup2026-01-02-手机.zip', 'backup.zip', 'FunRead-456-手机.zip', 'FunRead-123.zip']);
    const listing = '''<multistatus xmlns="DAV:">
      <response><href>/reader/backup.zip</href><getlastmodified>Thu, 01 Jan 1970 00:02:00 GMT</getlastmodified></response>
      <response><href>/reader/FunRead-789.zip</href><getlastmodified>Thu, 01 Jan 1970 00:01:30 GMT</getlastmodified></response>
      <response><href>/reader/FunRead-999.zip</href><getlastmodified>invalid</getlastmodified></response>
      <response><href>/reader/book.zip</href><getlastmodified>Thu, 01 Jan 1970 00:03:00 GMT</getlastmodified></response>
    </multistatus>''';
    expect(dav.newerBackup(listing, 59999), ('backup.zip', 120000));
    expect(dav.newerBackup(listing, 60000), isNull);
    expect(androidSettings({}), isEmpty);
  });

  test('offline media stays private and collecting a deleted chapter retains other files', () async {
    final folder = await root();
    final db = await open(folder);
    const source = {'bookSourceUrl': 'https://example.org', 'bookSourceName': '音频', 'bookSourceType': 1};
    await db.importSources(false, false, [source]);
    final saved = await db.source(false, source['bookSourceUrl'] as String);
    final book = {
      'origin': source['bookSourceUrl'],
      'bookUrl': 'sample',
      'tocUrl': 'contents',
      'name': '音频',
      'author': '甲',
    };
    await db.onlineBook(book, [
      {'title': '一', 'url': 'url', 'volume': false, 'vip': false, 'pay': false},
    ], saved['lastUpdateTime']);
    final chapter = (await db.directory('sample')).single;
    const id = '00000000-1111-2222-3333-444444444444';
    final file = await File('${folder.path}/media/$id/0').create(recursive: true);
    final other = await File('${folder.path}/media/user/a').create(recursive: true);
    await db.cacheMedia(saved, chapter, jsonEncode([id, 1, true]));
    await cleanMedia(db);
    expect((await savedMedia(db, 'sample'))[0]!.file(0).path, file.path);
    expect(await db.cachedText(chapter), isNull);
    await db.clearText('sample');
    await cleanMedia(db);
    expect(await file.exists(), isFalse);
    expect(await other.exists(), isTrue);
  });

  test('login checks see the final response without receiving account data', () {
    final base = Uri.parse('https://example.org/a');
    void check(String script) => checkSourceLogin(
      {'loginCheckJs': script, 'header': 'private'}, base, '已登录', 203, 'OK', 'text/html',
    );
    check('''
      if (result.body() !== "已登录" || result.code() !== 203 || !result.isSuccessful() ||
          result.url() !== "https://example.org/a" || result.message() !== "OK" ||
          result.headers().get("Content-Type") !== "text/html" ||
          result.headers().get("Set-Cookie") !== null || source.header) throw Error();
      result
    ''');
    expect(() => check('false'), throwsFormatException);
    expect(() => check('source.login()'), throwsFormatException);
    expect(() => check("java.ajax('/login')"), throwsFormatException);
  });

  test('rule variables share one row without executing saved text or leaking across rows', () {
    final rows = sourceRows(
      '{"items":[{"n":"{{throw 1}}"},{"n":"乙"}]}',
      Uri.parse('https://example.org'),
      {
        'list': r'$.items[*]',
        'before': '@get:{a}',
        'name': r'@put:{"n":"$.n"}@get:{n}',
        'copy': "@js:java.put('a', java.get('n') + java.get('bookName'))",
        'after': '@get:{a}',
      },
      'list',
      {'before': 'before', 'name': 'name', 'copy': 'copy', 'after': 'after'},
      book: {'name': '书'},
    );
    expect(rows.first['after'], '{{throw 1}}书');
    expect(rows.last, {'before': '', 'name': '乙', 'copy': '乙书', 'after': '乙书'});
  });

  test('script requests stay inside the source and replay only supplied content', () async {
    const source = {'bookSourceUrl': 'https://example.org/base'};
    expect(scriptUri('/a', source).toString(), 'https://example.org/a');
    for (final url in ['//other.org/', 'http://example.org/', 'file:///etc/hosts', '/a,{"method":"POST"}']) {
      expect(() => scriptUri(url, source), throwsFormatException);
    }
    expect(() => sourceScript("java.ajax('/a')", {}), throwsA(isA<ScriptRequest>()));
    expect(sourceScript("java.ajax('/a')", {}, replies: {'/a': '章节'}), '章节');
    await expectLater(
      evaluateSource(source, (_) => sourceScript("java.ajax('//other.org/')", {})),
      throwsFormatException,
    );
  });

  test('speech resumes at a complete character and rejects stale engine edits', () async {
    expect(narrationSegments('春😀夏秋冬', 2, pages: [0, 3, 5]), [(1, '😀'), (3, '夏秋'), (5, '冬')]);
    expect(narrationParagraphs('春😀夏秋冬\n\n…\n冬'), [0, 10]);
    expect(narrationParagraphs('春😀夏秋冬\n\n…\n冬', pages: [0, 3, 5]), [0, 3, 5, 10]);
    for (final enabled in [false, true]) {
      final options = androidSettings({'mediaButtonPerNext': enabled, 'systemMediaControlCompatibilityChange': !enabled});
      expect(androidPreferences(androidConfig(options))['readingStyle']['mediaButtonPerNext'], enabled);
      expect(androidPreferences(androidConfig(options))['readingStyle']['systemMediaControlCompatibilityChange'], !enabled);
    }
    expect(narrationSegments('😀雪\n雪\n雪', 1), [(0, '😀雪'), (4, '雪'), (6, '雪')]);
    final db = await open(await root());
    const config = {'name': '测试', 'url': 'https://example.org/{{speakText}}'};
    await db.saveSpeech(null, config);
    final before = (await db.speechEngines()).single;
    await db.saveSpeech(before, {...config, 'name': '新名称'});
    await expectLater(db.deleteSpeech(before), throwsFormatException);
    final updated = (await db.speechEngines()).single;
    expect(updated['name'], '新名称');
    await db.deleteSpeech(updated);
    expect(await db.speechEngines(), isEmpty);
  });

  test('manga keeps nonadjacent repeats and audio stops at the last chapter', () {
    expect(mangaChapter(['a', 'a', 'b', 'a'], false, false, 99), [
      1,
      2,
      3,
      [0, 2, 3],
    ]);
    expect(mangaChapter([], true, false, 2), [2, 0, 0, []]);
    expect(audioSequence(0, 5, 6, 4), [1, -1]);
    expect(audioSequence(3, 5, 6, 4), [0, 0]);
    expect(audioSequence(2, 5, 6, 4), [3, 4]);
    expect(utterances('第一段\r\n\n第二段'), ['第一段\r', '第二段']);
    expect(mediaLinks('<img src="/1"><img data-src="2">', Uri.parse('https://example.org/book/'), false), [
      'https://example.org/1',
      'https://example.org/book/2',
    ]);
  });
}
