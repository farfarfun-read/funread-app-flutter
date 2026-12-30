import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapter_editor.dart';
import 'package:funread_app_flutter/reading_settings.dart';

void main() {
  testWidgets('编辑标题时显示原名，工具栏和拷贝使用净化后的名称，保存不覆写未改动正文', (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final saved = <(String, String?)>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<bool>(context: context, builder: (_) => Dialog(child: ChapterEditorPanel(
        title: '书', displayTitle: '書', formatTitle: (value) async => value.replaceAll('书', '書'),
        body: ReadingText('　　山海', [], [[0, 2]]), offset: 0, edited: false, saveOnExit: true,
        reset: () async => throw StateError('unexpected reset'),
        save: (name, body) async => saved.add((name, body)),
      ))), child: const Text('打开')),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('書'));
    await tester.pumpAndSettle();
    expect(find.text('书'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '新书');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('新書'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拷贝所有'));
    await tester.pumpAndSettle();
    expect(copied, '新書\n　　山海');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(saved.single, ('新书', null));
  });

  testWidgets('编辑内容返回时只保存有改动的正文，预览返回不写入', (tester) async {
    final writes = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      Row(children: [
        for (final editing in [false, true]) TextButton(
          onPressed: () => showDialog<bool>(context: context, builder: (_) => Dialog(child: ChapterEditorPanel(
            title: '第一章', body: ReadingText('渡口', [], []), offset: 0, edited: false, saveOnExit: editing,
            reset: () async => throw StateError('unexpected reset'),
            save: (_, text) async => writes.add(text),
          ))),
          child: Text(editing ? '编辑' : '预览'),
        ),
      ]),
    ))));
    for (final action in ['编辑', '预览', '编辑']) {
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      if (action == '预览' || writes.isEmpty) await tester.enterText(find.byType(TextField), '山海');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ChapterEditorPanel), findsNothing);
      expect(writes, ['山海']);
    }
  });

  testWidgets('未修改的章节也能重置，正文刷新后仍可编辑，直接退出不生成正文修改', (tester) async {
    bool? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        changed = await showDialog<bool>(context: context, builder: (_) => Dialog(child: ChapterEditorPanel(
          title: '第一章', body: ReadingText('旧缓存', [], []), offset: 0, edited: false, saveOnExit: true,
          reset: () async => ReadingText('从原文恢复', [], []),
          save: (_, _) async => fail('未修改正文'),
        )));
      }, child: const Text('编辑')),
    ))));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(find.text('从原文恢复'), findsOneWidget);
    expect(find.byTooltip('保存'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(changed, isTrue);
  });

  testWidgets('重置失败保留草稿，重试后保存新内容时仅去掉显示缩进', (tester) async {
    final writes = <String?>[];
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<bool>(context: context, builder: (_) => Dialog(child: ChapterEditorPanel(
        title: '旧标题', body: ReadingText('本地修改', [], []), offset: 0, edited: true, saveOnExit: true,
        reset: () async {
          if (attempts++ == 0) throw const FormatException('原文件丢失');
          return ReadingText('　　山😀\r\n  渡口\n　　江水', [], [[0, 2], [10, 14]]);
        },
        save: (_, body) async => writes.add(body),
      ))), child: const Text('编辑')),
    ))));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, '新草稿');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复'));
      await tester.pumpAndSettle();
      if (i == 0) {
        expect(find.textContaining('原文件丢失'), findsOneWidget);
        expect(find.text('新草稿'), findsOneWidget);
      }
    }
    expect(writes, isEmpty);
    await tester.enterText(field, '　　山间😀\r\n  渡口\n　　江水');
    await tester.enterText(field, '　　山间😀\r\n  渡口\n　　江水\n　　新增');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(writes.single, '山间😀\r\n  渡口\n江水\n　　新增');
  });

  testWidgets('chapter editor restores the current line and keeps drafts when saving fails', (tester) async {
    final text = 'line 😀\n' * 120;
    final saved = <(String, String?)>[];
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(home: ChapterEditorPanel(
      title: '旧标题',
      body: ReadingText(text, [], []),
      offset: text.length ~/ 2,
      edited: true,
      reset: () async => throw StateError('unexpected reset'),
      save: (name, body) async {
        saved.add((name, body));
        await pending.future;
      },
    )));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final editor = tester.widget<TextField>(field);
    final bounds = tester.getRect(find.byType(ChapterEditorPanel));
    final editableBounds = tester.getRect(find.byType(EditableText));
    expect(tester.getTopLeft(field).dx, bounds.left + 4);
    expect(tester.getTopLeft(field).dy, bounds.top + kToolbarHeight + 12);
    expect(tester.getBottomRight(field).dy, bounds.bottom - 9);
    expect(editableBounds.left, bounds.left + 12);
    expect(editableBounds.right - editor.cursorWidth - 1, bounds.right - 12);
    expect(editor.style!.height, ui.kTextHeightNone);
    expect(editor.strutStyle, StrutStyle.disabled);
    expect(editor.controller!.text, text);
    final painter = TextPainter(text: TextSpan(text: text, style: editor.style),
      textDirection: TextDirection.ltr)..layout(maxWidth: editableBounds.width - 3);
    final top = painter.getOffsetForCaret(TextPosition(offset: text.length ~/ 2), Rect.zero).dy;
    painter.dispose();
    expect(top, greaterThan(0));
    expect(editor.scrollController!.offset, top);
    await tester.tap(find.text('旧标题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '新标题😀');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('新标题😀'), findsOneWidget);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    await tester.tap(field);
    await tester.pumpAndSettle();
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);
    final targets = find.semantics.byAction(ui.SemanticsAction.setText).evaluate();
    expect(targets, hasLength(1), reason: tester.getSemantics(field).toStringDeep());
    final node = targets.single;
    expect(node.value, text);
    node.owner!.performAction(node.id, ui.SemanticsAction.setText, '书😀\n第二段');
    await tester.pump();
    expect(editor.controller!.text, '书😀\n第二段');
    await tester.tap(find.byTooltip('保存'));
    await tester.pump();
    expect(saved.single, ('新标题😀', '书😀\n第二段'));
    expect(tester.widget<TextField>(field).readOnly, isTrue);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(const FormatException('章节已更新'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).readOnly, isFalse);
    expect(editor.controller!.text, '书😀\n第二段');
  });
}
