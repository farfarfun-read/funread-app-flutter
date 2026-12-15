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
    final text = 'line 😀\n' * 120;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'primary': 0xff000000, 'accent': 0xff003366, 'text': 0xff111111};
      }
      if (call.method == 'ready') return {'revision': 1, 'offset': text.length ~/ 2, 'text': text};
      expect(call.method, 'edit');
      changes.add(call.arguments);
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
    expect(tester.getTopLeft(field).dy, bounds.top + 16);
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
    await reload(2, '重置');
    await reload(1, 'old');
    expect(editor.controller!.text, '重置');
    expect(changes, hasLength(1));
    await tester.enterText(field, '');
    expect(changes.last, {'revision': 2, 'text': ''});
  });
}
