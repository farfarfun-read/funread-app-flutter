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
        key: ValueKey(revision), channel: channel, more: '更多', handles: const [
          (edge: 0, label: '开始', bounds: Rect.fromLTWH(99951, 456, 48, 48), lineTop: 0.0),
          (edge: 1, label: '结束', bounds: Rect.fromLTWH(200, 502, 48, 48), lineTop: 470.0),
        ], data: {
          'items': ['替换', '复制', '书签', '朗读', '词典', '搜索', '浏览器', '分享', '分享'],
          'card': 0xffffffff, 'color': 0xff000000, 'image': <int>[],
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
    final expandedBounds = tester.getRect(card.first);
    expect(tester.getTopLeft(find.byIcon(Icons.arrow_back)).dx, expandedBounds.left + 5);
    for (final label in ['搜索', '浏览器', '分享']) {
      expect(tester.getTopLeft(find.text(label).first).dx, expandedBounds.left + 10);
    }
    expect(tester.getTopLeft(find.text('浏览器')).dy - tester.getTopLeft(find.text('搜索')).dy, 32);
    await tester.tap(find.text('分享').last);
    await tester.pumpAndSettle();
    expect(calls, contains(equals([1, 'choose', 8])));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('朗读'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: ReaderActions(
      channel: channel, more: '更多', data: {
        'items': ['保存'], 'image': [0, 0], 'revision': 3,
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
    expect(tester.getRect(card.first).top, closeTo(550 / tester.view.devicePixelRatio, .01));
    expect(tester.getRect(card.first).left, closeTo(200 / tester.view.devicePixelRatio, .01));
    expect(find.byTooltip('更多'), findsNothing);
    expect(find.text('朗读'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
  });
}
