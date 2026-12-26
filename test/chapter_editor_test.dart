import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/chapter_editor.dart';

void main() {
  testWidgets('chapter editor restores the current line and rejects stale reloads', (tester) async {
    const channel = MethodChannel('funread/chapterEditor');
    final messenger = tester.binding.defaultBinaryMessenger;
    final changes = <Map>[];
    final actions = <String>[];
    final text = 'line 😀\n' * 120;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'chapterTitle': '旧标题', 'labels': {'save': '保存', 'more': '更多', 'copy': '复制全文', 'reset': '重置'},
          'saveIcon': base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
          'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff003366, 'text': 0xff111111};
      }
      if (call.method == 'ready') return {'revision': 1, 'offset': text.length ~/ 2, 'text': text};
      if (call.method == 'edit') {
        changes.add(call.arguments);
      } else {
        actions.add(call.method);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ChapterEditorPanel()));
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
    await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('title', '新标题😀')), (_) {});
    await tester.pumpAndSettle();
    expect(find.text('新标题😀'), findsOneWidget);
    for (final option in ['复制全文', '重置', null]) {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('重置'), findsOneWidget);
      if (option == null) {
        await messenger.handlePlatformMessage(channel.name,
            channel.codec.encodeMethodCall(const MethodCall('dismissPicker')), (_) {});
      } else {
        await tester.tap(find.text(option));
      }
      await tester.pumpAndSettle();
      expect(find.text('复制全文'), findsNothing);
    }
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(actions, ['title', 'openMenu', 'closeMenu', 'copy', 'openMenu', 'closeMenu', 'reset',
      'openMenu', 'closeMenu', 'save']);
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
    expect(changes.single, {'revision': 1, 'text': '书😀\n第二段'});
    Future<void> reload(int revision, String value) async {
      final data = {'revision': revision, 'text': value, 'offset': 0};
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(MethodCall('content', data)), (_) {});
      await tester.pumpAndSettle();
    }
    for (final loading in [true, false]) {
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('loading', loading)), (_) {});
      await tester.pump();
      expect(tester.widget<TextField>(field).readOnly, loading);
      expect(find.byType(CircularProgressIndicator), loading ? findsOneWidget : findsNothing);
    }
    await reload(2, '重置');
    await reload(1, 'old');
    expect(editor.controller!.text, '重置');
    expect(changes, hasLength(1));
    await tester.enterText(field, '');
    expect(changes.last, {'revision': 2, 'text': ''});
  });
}
