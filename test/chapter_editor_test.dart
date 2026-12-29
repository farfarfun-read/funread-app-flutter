import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapter_editor.dart';

void main() {
  testWidgets('编辑内容返回时只保存有改动的正文，预览返回不写入', (tester) async {
    final writes = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      Row(children: [
        for (final editing in [false, true]) TextButton(
          onPressed: () => showDialog<bool>(context: context, builder: (_) => Dialog(child: ChapterEditorPanel(
            title: '第一章', body: '渡口', offset: 0, edited: false, saveOnExit: editing,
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

  testWidgets('chapter editor restores the current line and keeps drafts when saving fails', (tester) async {
    final text = 'line 😀\n' * 120;
    final saved = <(String, String?)>[];
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(home: ChapterEditorPanel(
      title: '旧标题',
      body: text,
      offset: text.length ~/ 2,
      edited: true,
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
    expect(tester.getTopLeft(field).dy, bounds.top + kToolbarHeight + 16);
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
