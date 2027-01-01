import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app/app_labels.dart';
import 'package:funread_app/reader_form.dart';
import 'package:funread_app/reader_theme.dart';
import 'package:funread_app/source_fields.dart';

void main() {
  testWidgets('视频源只填列表和可选播放地址，保存保留视频标记', (tester) async {
    Map? saved;
    await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
      original: const {'sourceName': '短片', 'sourceUrl': 'https://example.org/', 'ruleContent': '@video:video@src'},
      rss: true, save: (row) async { saved = row; },
    )));
    expect(find.text('编辑视频源'), findsOneWidget);
    expect(find.text('WEB_VIEW'), findsNothing);
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey((2, 'ruleContent')));
    expect(tester.widget<TextField>(field).controller!.text, 'video@src');
    await tester.enterText(field, '');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(saved?['ruleContent'], '@video:');
  });

  for (final rss in [false, true]) {
    final name = rss ? 'sourceName' : 'bookSourceName';
    final address = rss ? 'sourceUrl' : 'bookSourceUrl';
    final first = {name: '第一条', address: 'https://one.invalid', 'enabled': false,
      if (rss) 'ruleTitle': 'article' else 'ruleSearch': {'name': 'title'},
    };

    testWidgets('退出只提示尚未保存的改动，选择是保留，选择否退出且不提交 rss=$rss', (tester) async {
      var saved = false;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SourceFieldsPanel(
          original: first, rss: rss, save: (row) async { saved = true; },
        ))), child: const Text('打开'),
      )))));
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      Future<void> back() async {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      final input = find.byKey(ValueKey((0, name)));
      await tap('打开');
      await tester.enterText(input, '临时');
      await tester.enterText(input, '第一条');
      final enabled = find.byType(Checkbox).first;
      for (final selected in [true, false]) {
        await tester.tap(enabled);
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(enabled).value, selected);
      }
      await back();
      expect(find.text('打开'), findsOneWidget);
      await tap('打开');
      await tester.enterText(input, '新名称');
      await back();
      expect(find.text('尚未保存，是否继续编辑'), findsOneWidget);
      await tap('是');
      expect(find.text('新名称'), findsOneWidget);
      await back();
      await tap('否');
      expect(find.text('打开'), findsOneWidget);
      expect(saved, isFalse);
    });

    testWidgets('粘贴和扫码替换全部标签页的草稿，异常不回显内容，不自动保存 rss=$rss', (tester) async {
      var clipboard = jsonEncode(rss ? first : [first, {name: '第二条', address: 'https://two.invalid'}]);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      Map? saved;
      String? scanned;
      final downloads = <String>[];
      final second = {...first, name: '扫码来源', 'enabled': true,
        if (rss) 'ruleTitle': 'rss-new' else 'ruleSearch': {'name': 'book-new'},
      };
      await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
        original: const {}, rss: rss, scan: () async => scanned,
        download: (url) async { downloads.add(url); return jsonEncode(second); },
        save: (row) async { saved = row; },
      )));
      Future<void> menu(String label) async {
        await tester.tap(find.byTooltip('更多菜单'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      final tab = find.text(rss ? '列表' : '搜索');
      final rule = find.byKey(ValueKey((1, rss ? 'ruleTitle' : 'name')));
      await menu('粘贴源');
      expect(find.text('第一条'), findsOneWidget);
      expect(find.text('第二条'), findsNothing);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(rule).controller!.text, rss ? 'article' : 'title');
      await tester.enterText(rule, '暂存');
      clipboard = '{"private": "secret"';
      await menu('粘贴源');
      expect(find.textContaining('格式不对'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      expect(find.text('暂存'), findsOneWidget);
      await menu('二维码导入');
      expect(find.text('暂存'), findsOneWidget);
      scanned = rss ? jsonEncode(second) : 'https://fixture.invalid/source.json';
      await menu('二维码导入');
      expect(downloads, rss ? isEmpty : [scanned]);
      expect(find.text('扫码来源'), findsOneWidget);
      expect(saved, isNull);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(rule).controller!.text, rss ? 'rss-new' : 'book-new');
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(saved![name], '扫码来源');
      expect(saved!['enabled'], isTrue);
    });
  }

  testWidgets('逐层确认书源链接，取消、循环或无效响应保留草稿，最终旧规则只回填到编辑器', (tester) async {
    const url = 'https://origin.invalid/library';
    const next = 'https://mirror.invalid/rules';
    final downloads = <String>[];
    final replies = <String?>[];
    var saved = false;
    await tester.pumpWidget(MaterialApp(home: SourceFieldsPanel(
      original: const {'bookSourceName': '原名', 'bookSourceUrl': 'https://old.invalid'},
      rss: false, save: (_) async { saved = true; }, scan: () async => url,
      download: (link) async {
        downloads.add(link);
        return replies.removeAt(0);
      },
    )));
    final name = find.byKey(const ValueKey((0, 'bookSourceName')));
    await tester.enterText(name, '草稿');
    Future<void> scan(List<String?> values, List<String> expected, {String? error}) async {
      downloads.clear();
      replies.addAll(values);
      await tester.tap(find.byTooltip('更多菜单'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('二维码导入'));
      await tester.tap(find.text('二维码导入'));
      await tester.pumpAndSettle();
      expect(downloads, expected);
      expect(replies, isEmpty);
      expect(saved, isFalse);
      if (error != null) {
        expect(find.text(error), findsOneWidget);
        expect(find.textContaining('secret'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
    }
    await scan(['  $next\n', null], [url, next]);
    expect(find.text('草稿'), findsOneWidget);
    await scan([next, url], [url, next], error: '书源链接重复或过多');
    await scan([for (var i = 1; i <= 6; i++) '$next/$i'], [url, for (var i = 1; i <= 5; i++) '$next/$i'],
        error: '书源链接重复或过多');
    await scan(['https://user:secret@mirror.invalid/'], [url], error: '无效的书源链接');
    await scan([next, 'invalid: secret'], [url, next], error: '书源格式不对');
    expect(find.text('草稿'), findsOneWidget);
    await scan([next, jsonEncode([{
      'bookSourceName': '旧版回放527', 'bookSourceUrl': 'https://legacy.example.invalid', 'enable': false,
      'ruleSearchUrl': '/q?k=searchKey&p=searchPage', 'ruleSearchList': 'li|article',
      'ruleSearchName': 'a@text#旧#新', 'ruleBookContent': r'$p@text',
    }])], [url, next]);
    expect(find.text('旧版回放527'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    for (final value in ['/q?k={{key}}&p={{page}}', 'li||article', 'a@text##旧##新']) {
      expect(find.text(value), findsOneWidget);
    }
    await tester.tap(find.text('正文'));
    await tester.pumpAndSettle();
    expect(find.text('p@text'), findsOneWidget);
  });

  testWidgets('书源和订阅源的地址及规则按 CodeView 着色，保留组合输入和长文本', (tester) async {
    const orange = Color(0xffe65100), blue = Color(0xff1565c0);
    for (final rss in [false, true]) {
      final key = rss ? 'sourceUrl' : 'bookSourceUrl';
      await tester.pumpWidget(MaterialApp(key: ValueKey(rss), home: SourceFieldsPanel(
        original: {key: 'https://host/q?k={{key}}&p={{page}}'}, rss: rss, save: (_) async {},
      )));
      final field = find.byKey(ValueKey((0, key)));
      final controller = tester.widget<TextField>(field).controller!;
      TextSpan span() => controller.buildTextSpan(context: tester.element(field), withComposing: true);
      List<(String, Color?)> tokens() {
        final result = span();
        expect(result.toPlainText(), controller.text);
        return [
          for (final part in result.children!)
            if (part.style?.color != null) (part.toPlainText(), part.style!.color),
        ];
      }
      expect(tokens(), [
        (':', orange), ('?', orange), ('=', orange), ('{', blue), ('{', blue), ('}', blue), ('}', blue),
        ('&', orange), ('=', orange), ('{', blue), ('{', blue), ('}', blue), ('}', blue),
      ]);
      controller.text = r'li||article&&a@text##旧##新@js:var x\n';
      expect(tokens(), [('||', orange), ('&&', orange), ('@js:', orange),
        ('var', const Color(0xff039be5)), (r'\n', const Color(0xff607d8b))]);
      controller.value = const TextEditingValue(text: '拼音?', composing: TextRange(start: 0, end: 2));
      expect(tokens(), isEmpty);
      expect(span().children![1].style?.decoration, TextDecoration.underline);
      controller.text = '😀' * 511 + '||';
      expect(tokens(), [('||', orange)]);
      controller.text += '1';
      expect(span().children, isNull);
      expect(span().toPlainText(), controller.text);
    }
  });

  testWidgets('规则帮助盖住编辑器时工具栏使用原前景色，关闭后恢复操作', (tester) async {
    const colors = {'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8, 'background': 0xfff6f7fb};
    for (final rss in [false, true]) {
      await tester.pumpWidget(MaterialApp(key: ValueKey(rss), home: ReaderTheme(config: colors,
          child: Builder(builder: (context) => SourceFieldsPanel(
            original: const {}, rss: rss, colors: colors, showInitialHelp: true,
            save: (_) async => fail('关闭帮助不应保存'), debug: (_) async => fail('关闭帮助不应调试'),
            help: (_) => readerDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(title: Text('源规则帮助')),
            ),
          )))));
      await tester.pumpAndSettle();
      final buttons = find.byWidgetPredicate((w) => w is IconButton && ['保存', '调试'].contains(w.tooltip));
      expect(find.text('源规则帮助'), findsOneWidget);
      expect(buttons, findsNWidgets(2));
      for (final button in tester.widgetList<IconButton>(buttons)) {
        expect(button.onPressed, isNull);
        expect(button.disabledColor, Colors.white);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('源规则帮助'), findsNothing);
      for (final button in tester.widgetList<IconButton>(buttons)) {
        expect(button.onPressed, isNotNull);
        expect(button.disabledColor, isNull);
      }
    }
  });

  testWidgets('书源和订阅源浮动标签靠上，单行间距为 60dp，输入换行后后续字段跟随移动', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final rss in [false, true]) {
      await tester.pumpWidget(MaterialApp(key: ValueKey(rss), theme: ThemeData(useMaterial3: false),
        home: SourceFieldsPanel(
          original: {if (rss) 'sourceName': 'RSS' else 'bookSourceUrl': 'https://a.test'},
          rss: rss, save: (_) async {},
        )));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      final first = tester.widget<TextField>(fields.first);
      final label = find.descendant(of: fields.first, matching: find.text(first.decoration!.labelText!));
      final top = tester.getTopLeft(fields.first).dy;
      expect(first.strutStyle!.forceStrutHeight, isFalse);
      expect(tester.getTopLeft(label).dy, closeTo(top, 1));
      expect(tester.getTopLeft(fields.at(1)).dy, top + 60);
      await tester.enterText(fields.first, 'first\nsecond');
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(fields.at(1)).dy, greaterThan(top + 60));
      expect(tester.getTopLeft(label).dy, closeTo(top, 1));
    }
  });

  testWidgets('书源编辑菜单按工具栏右边缘对齐，自动补全勾选在右侧，末尾帮助可滚动触达', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const colors = {'text': 0xff212121, 'accent': 0xff105ffa, 'primary': 0xff2435c8, 'background': 0xfff6f7fb};
    var helped = false;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'), supportedLocales: const [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ReaderTheme(config: colors, child: SourceFieldsPanel(
      original: const {}, rss: false, colors: colors, save: (_) async {}, debug: (_) async {},
      search: (_) async {}, variable: (_) async {}, clearCookies: (_) async {}, scan: () async => null,
      login: (_) async {}, help: (_) async { helped = true; },
    ))));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('保存')).dx, 208);
    expect(tester.getCenter(find.byTooltip('调试')).dx, 256);
    expect(tester.getCenter(find.byIcon(Icons.more_vert)).dx, 298);
    final checks = find.byType(Checkbox);
    expect([for (var i = 0; i < 3; i++) tester.getCenter(checks.at(i)).dx], [162, 222, 282]);
    expect(tester.getCenter(find.byIcon(Icons.arrow_drop_down)).dx, 122);
    expect(tester.widget<Text>(find.text('基本')).style!.color, const Color(0xff212121));
    expect(tester.widget<Text>(find.text('搜索')).style!.color, const Color(0xff212121).withValues(alpha: .7));
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.decoration!.enabledBorder!.borderSide.color, const Color(0xff212121).withValues(alpha: .6));
    Future<void> open() async {
      await tester.tap(find.byTooltip('更多菜单'));
      await tester.pumpAndSettle();
    }
    await open();
    final menu = find.byType(PopupMenuItem<String>);
    expect(tester.getRect(menu.first), const Rect.fromLTWH(124, 28, 196, 48));
    expect(find.descendant(of: menu, matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data),
        ['搜索', '清除 Cookie', '自动补全', '拷贝源', '粘贴源', '设置源变量', '二维码导入', '二维码分享', '字符串分享', '帮助']);
    expect(tester.getCenter(find.byIcon(Icons.check_box_outline_blank)).dx, 288);
    await tester.tap(find.text('自动补全'));
    await tester.pumpAndSettle();
    await open();
    expect(tester.widget<Icon>(find.byIcon(Icons.check_box)).color, const Color(0xff105ffa));
    await tester.ensureVisible(find.text('帮助'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('帮助'));
    await tester.pumpAndSettle();
    expect(helped, isTrue);
  });

  testWidgets('小屏编辑器遵循原版名称、标签顺序、字段提示和主题色，开关可以横向滚动', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const accent = 0xffd50030;
    for (final locale in [const Locale('zh'), const Locale('en')]) {
      final labels = jsonDecode(File('assets/strings/$locale.json').readAsStringSync());
      for (final rss in [false, true]) {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey((locale, rss)),
          locale: locale,
          supportedLocales: [locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: AppLabels(labels: labels, child: SourceFieldsPanel(
            original: const {}, rss: rss, save: (_) async {}, debug: (_) async {},
            colors: const {'accent': accent, 'background': 0xfff6f7fb, 'text': 0xff212121},
          )),
        ));
        await tester.pumpAndSettle();
        expect(find.text(labels[rss ? 'rss_source_edit' : 'edit_book_source']), findsOneWidget);
        expect(tester.getCenter(find.byTooltip(labels['action_save'])).dx,
            lessThan(tester.getCenter(find.byTooltip(labels['debug_source'])).dx));
        final checks = find.byType(Checkbox);
        expect(checks, findsNWidgets(3));
        expect(tester.widget<Checkbox>(checks.first).activeColor, const Color(accent));
        expect(tester.widget<Checkbox>(checks.at(1)).value, !rss);
        final cookie = find.text(labels['auto_save_cookie']);
        await tester.ensureVisible(cookie);
        await tester.tap(cookie);
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(checks.last).value, isFalse);
        const order = ['source_name', 'source_url', 'source_icon', 'source_group', 'comment', 'sort_url'];
        const books = ['source_url', 'source_name', 'source_group', 'comment', 'login_url', 'login_ui'];
        final base = rss ? order : books;
        final fields = find.byType(TextField);
        for (final (i, name) in base.indexed) {
          final input = tester.widget<TextField>(fields.at(i));
          expect(input.decoration!.labelText, labels[name]);
          expect(input.decoration!.helperText, isNull);
        }
        if (rss) {
          await tester.tap(find.text('WEB_VIEW'));
          await tester.pumpAndSettle();
          expect(find.text(labels['enable_js']), findsOneWidget);
          expect(tester.getCenter(find.text(labels['load_with_base_url'])).dy,
              lessThan(tester.getCenter(fields.first).dy));
        } else {
          expect(find.text(locale.languageCode == 'zh' ? '文本' : 'Text'), findsOneWidget);
          await tester.tap(find.text(labels['source_tab_content']));
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(fields.at(3)).decoration!.labelText, labels['rule_web_js']);
        }
      }
    }
  });

  testWidgets('code preview is selectable and only an editable import can submit JSON', (tester) async {
    const source = '{"name":"雪😀"}';
    await tester.pumpWidget(const MaterialApp(home: CodeEditorPanel(code: source)));
    final field = find.byType(TextField);
    final input = tester.widget<TextField>(field);
    expect(input.readOnly, isTrue);
    expect(input.enableInteractiveSelection, isTrue);
    expect(find.byTooltip('保存'), findsNothing);
    final text = input.controller!.buildTextSpan(context: tester.element(field), withComposing: false);
    expect(text.toPlainText(), source);
    expect(text.children![1].toPlainText(), '"name":');
    expect(text.children![1].style!.color, const Color(0xff1565c0));
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: CodeEditorPanel(
          key: const ValueKey('edit'),
          code: source,
          save: (value) async {
            result = value;
          },
        ),
      ),
    );
    const changed = '{\n  "name": "风"\n}';
    await tester.enterText(field, changed);
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(result, changed);
  });

  testWidgets('variable editor keeps raw text, clears and discards without saving', (tester) async {
    await tester.binding.setSurfaceSize(const Size(288, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <(String, dynamic)>[];
    final config = {
      'card': 0xffffffff,
      'background': 0xffeeeeee,
      'primary': 0xff000000,
      'text': 0xff111111,
      'accent': 0xff444444,
      'secondary': 0xff888888,
      'title': '设置变量',
      'variable': '旧值',
      'comment': '说明\nsource.getVariable()',
      'labels': {'save': '保存', 'comment': '变量说明'},
    };
    Future<void> submit(String method, dynamic data) async {
      calls.add((method, data));
    }

    for (final value in [' 变更\n雪😀 ', '', null]) {
      calls.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: ReaderForm.variable(config: config, submit: submit, key: ValueKey(value)),
        ),
      );
      for (var i = 0; i < 100 && find.byTooltip('保存').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text('旧值'), findsOneWidget);
      expect(tester.getTopLeft(find.text('变量说明')).dy - tester.getBottomLeft(find.byType(TextFormField)).dy, 11);
      expect(tester.widget<SelectableText>(find.byType(SelectableText)).data, '说明\nsource.getVariable()');
      if (value == '') {
        tester.widget<EditableText>(find.byType(EditableText).first).controller.clear();
        await tester.pump();
      } else {
        await tester.enterText(find.byType(TextFormField), value ?? '丢弃');
      }
      if (value == null) {
        await tester.tapAt(const Offset(8, 8));
      } else {
        await tester.tap(find.byTooltip('保存'));
      }
      await tester.pumpAndSettle();
      expect(calls.single.$1, value == null ? 'cancel' : 'save');
      expect(calls.single.$2, value);
    }
  });

  testWidgets('speech fields preserve raw snippets, distinguish headers and JS and submit multiline changes', (
    tester,
  ) async {
    Map? draft;
    await tester.pumpWidget(
      MaterialApp(
        home: SourceFieldsPanel(
          original: const {'name': 'var', 'jsLib': 'var a', 'header': '{"key":"var"}'},
          rss: false,
          speech: true,
          save: (row) async {
            draft = row;
          },
        ),
      ),
    );
    for (final entry in {'name': false, 'header': true, 'jsLib': true}.entries) {
      final node = find.byKey(ValueKey((0, entry.key)));
      final field = tester.widget<TextField>(node);
      expect(field.maxLines, isNull);
      final span = field.controller!.buildTextSpan(context: tester.element(node), withComposing: false);
      expect(span.children?.isNotEmpty ?? false, entry.value);
    }
    await tester.enterText(find.byKey(const ValueKey((0, 'jsLib'))), 'a\nb\nc');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(draft!['jsLib'], 'a\nb\nc');
  });

  for (final rss in [false, true]) {
    testWidgets('edits and switches stay on their own tabs rss=$rss', (tester) async {
      Map? saved, debug;
      final row = rss
          ? {'sourceName': '源', 'sourceUrl': 'https://example.org', 'ruleTitle': 'title', 'enableJs': 1}
          : {
              'bookSourceName': '源',
              'bookSourceUrl': 'https://example.org',
              'ruleSearch': '{"name":"title","hidden":"keep"}',
              'ruleExplore': '{"name":"other"}',
            };
      await tester.pumpWidget(
        MaterialApp(
          home: SourceFieldsPanel(
            original: row,
            rss: rss,
            save: (draft) async {
              saved = draft;
            },
            debug: (draft) async {
              debug = draft;
            },
          ),
        ),
      );
      expect(find.byType(DropdownButton<int>), rss ? findsNothing : findsOneWidget);
      await tester.tap(find.text('CookieJar'));
      await tester.tap(find.text(rss ? '列表' : '搜索'));
      await tester.pumpAndSettle();
      final input = find.byKey(ValueKey((1, rss ? 'ruleTitle' : 'name')));
      expect(tester.widget<TextField>(input).controller!.text, 'title');
      await tester.enterText(input, 'h1@text');
      await tester.tap(find.text(rss ? 'WEB_VIEW' : '发现').last);
      await tester.pumpAndSettle();
      if (rss) {
        await tester.tap(find.text('启用 JavaScript'));
      } else {
        expect(tester.widget<TextField>(find.byKey(const ValueKey((2, 'name')))).controller!.text, 'other');
      }
      await tester.tap(find.byTooltip('调试'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(saved, debug);
      expect(saved!['enabledCookieJar'], false);
      if (rss) {
        expect(saved!['enableJs'], false);
        expect(saved!['ruleTitle'], 'h1@text');
      } else {
        expect(saved!['ruleSearch'], {'name': 'h1@text', 'hidden': 'keep'});
        expect(saved!['ruleExplore']['name'], 'other');
      }
    });
  }

  testWidgets('auxiliary key replaces the selected UTF-16 range', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        home: SourceFieldsPanel(
          original: const {'sourceName': '@js:var 😃'},
          rss: true,
          keys: Future.value([
            {'key': '雪', 'value': '雪'},
          ]),
          save: (_) async {},
        ),
      ),
    );
    final node = find.byType(TextField).first;
    await tester.tap(node);
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(node).controller!;
    input.selection = const TextSelection(baseOffset: 8, extentOffset: 10);
    await tester.tap(find.text('雪'));
    await tester.pump();
    expect(input.text, '@js:var 雪');
  });

  test('source indentation is added only inside existing text', () {
    String enter(String text, int at) {
      final old = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: at),
      );
      final next = TextEditingValue(
        text: text.replaceRange(at, at, '\n'),
        selection: TextSelection.collapsed(offset: at + 1),
      );
      return const SourceIndent().formatEditUpdate(old, next).text;
    }

    expect(enter('a\n  if(x){z', 10), 'a\n  if(x){\n  \tz');
    expect(enter('a\n// test!', 9), 'a\n// test\n//!');
    expect(enter('abc(', 4), 'abc(\n');
    expect(enter('(a)', 2), '(a\n\t)');
  });
}
