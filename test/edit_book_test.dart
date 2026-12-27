import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/edit_book.dart';

void main() {
  testWidgets('cover callbacks keep pending metadata until the toolbar requests save', (tester) async {
    final calls = <String>[];
    final cover = Completer<String?>();
    Map? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: EditBookScreen(
          book: const {'name': '雪', 'author': '林', 'intro': '原简介', 'coverUrl': 'original', 'type': 8},
          cover: (path, _, _) => SizedBox(key: ValueKey(path)),
          pick: (local) async {
            calls.add(local ? 'choose' : 'change');
            return local ? await cover.future : null;
          },
          save: (draft) async {
            calls.add('save');
            saved = draft;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('original'))), const Size(90, 126));
    final fields = find.byType(TextField);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(fields.first);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.widget<TextField>(fields.first).textInputAction, TextInputAction.next);
    await tester.enterText(fields.first, '雪国');
    await tester.enterText(fields.at(2), 'manual');
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('manual')), findsOneWidget);
    await tester.tap(find.text('换源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地'));
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(2)).readOnly, isTrue);
    expect(tester.widget<IconButton>(find.byType(IconButton).last).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(saved, isNull);
    cover.complete('local');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.at(2)).readOnly, isFalse);
    expect(find.text('雪国'), findsOneWidget);
    expect(find.text('local'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音频').last);
    await tester.pumpAndSettle();
    await tester.enterText(fields.last, '多行\n😀');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(calls, ['change', 'choose', 'save']);
    expect(saved, {'name': '雪国', 'author': '林', 'type': 1, 'intro': '多行\n😀', 'cover': 'local'});
  });
}
