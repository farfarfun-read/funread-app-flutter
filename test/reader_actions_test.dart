import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/reader_actions.dart';

void main() {
  testWidgets('selection wraps, clamps, toggles extra actions and retains the original index', (tester) async {
    const channel = MethodChannel('funread/readerMenu');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <List>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments as List);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> show(int revision, bool expanded) async {
      await tester.pumpWidget(MaterialApp(home: ReaderActions(
        key: ValueKey(revision), channel: channel, more: '更多', data: {
          'items': ['替换', '复制', '书签', '朗读', '词典', '搜索', '浏览器', '分享', '分享'],
          'card': 0xffffffff, 'color': 0xff000000, 'above': true, 'x': 99999, 'y': 0,
          'revision': revision, 'expanded': expanded,
        })));
      await tester.pumpAndSettle();
    }
    await show(1, false);
    final card = find.descendant(of: find.byType(ReaderActions), matching: find.byType(Material));
    final bounds = tester.getRect(card.first);
    expect(bounds.top, 0);
    expect(bounds.right, closeTo(tester.view.physicalSize.width / tester.view.devicePixelRatio, 1));
    expect(find.text('搜索'), findsNothing);
    await tester.longPress(find.text('朗读'));
    await tester.pumpAndSettle();
    expect(calls, contains(equals([1, 'hold'])));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('朗读'), findsNothing);
    await tester.tap(find.text('分享').last);
    await tester.pumpAndSettle();
    expect(calls, contains(equals([1, 'choose', 8])));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('朗读'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: ReaderActions(
      channel: channel, more: '更多', data: {
        'items': ['保存'], 'image': true, 'x': 0, 'y': 0, 'revision': 3,
        'card': 0xffffffff, 'color': 0xff000000,
      })));
    final imageCard = tester.getRect(card.first);
    expect(imageCard.contains(const Offset(200, 300)), isFalse);
    expect(imageCard.contains(tester.getCenter(find.text('保存'))), isTrue);
    await tester.tap(find.text('保存'));
    expect(calls.last, [3, 'choose', 0]);
    await tester.tapAt(const Offset(200, 300));
    expect(calls.last, [3, 'dismiss']);
    await show(2, true);
    expect(find.byTooltip('更多'), findsNothing);
    expect(find.text('朗读'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
  });
}
