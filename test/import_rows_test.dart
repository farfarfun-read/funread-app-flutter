import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/import_rows.dart';

void main() {
  testWidgets('preview preserves duplicate labels, per-row edits, menus and selection', (tester) async {
    const channel = MethodChannel('funread/importRows');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    final state = {
      'book': true, 'name': false, 'keepGroup': true, 'enabled': false, 'group': 'Group',
      'busy': false,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff001122, 'background': 0xffffffff, 'accent': 0xff003366, 'text': 0xff101010,
          'secondary': 0xff666666, 'labels': {
            'open': 'Open', 'cancel': 'Cancel', 'ok': 'Save', 'title': 'Import', 'more': 'More',
            'all': r'All (%1$d/%2$d)', 'clearAll': r'Clear (%1$d/%2$d)',
            'new': 'New', 'updated': 'Updated', 'name': 'Keep name', 'keepGroup': 'Keep group',
            'enabled': 'Keep status',
          },
        };
      }
      if (call.method == 'ready') {
        return {...state, 'revision': 1, 'rows': [['Same', '已有', false], ['Same', '更新', true]]};
      }
      calls.add('${call.method} ${call.arguments}');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ImportRowsPanel()));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Same').first).dx, 40);
    await tester.tap(find.text('Same').last);
    await tester.tap(find.text('Open').first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('All (1/2)'), findsOneWidget);
    expect(calls, [
      'selection {checked: false, indices: [1]}', 'open 0',
      'selection {checked: true, indices: [0]}',
    ]);
    Future<void> send(int revision, Map data) async {
      await messenger.handlePlatformMessage(channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall('changed', {...state, ...data, 'revision': revision})), (_) {});
      await tester.pump();
    }
    await send(3, {'index': 1, 'row': ['Edited', '更新', false]});
    await send(2, {'index': 1, 'row': ['Late', '更新', true]});
    expect(find.text('Edited'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [true, false]);
    await tester.tap(find.text('Same'));
    await tester.pump();
    await tester.tap(find.text('All (0/2)'));
    await tester.pump();
    expect(find.text('Clear (2/2)'), findsOneWidget);
    expect(calls.last, 'selection {checked: true, indices: [0, 1]}');
    await send(4, {'rows': [['Same', '已有', true], ['Edited', '更新', true], ['书' * 100, '新增', true]]});
    expect(find.text('新增'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).every((c) => c.value!), isTrue);
    await tester.tap(find.text('Group'));
    expect(calls.last, 'group null');
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Keep group'), findsOneWidget);
    await tester.tap(find.text('Updated'));
    await tester.pumpAndSettle();
    expect(calls.sublist(calls.length - 3), ['menu true', 'selection {checked: false, indices: [1]}', 'menu false']);
    expect(find.text('All (2/3)'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    expect(find.text('All (1/3)'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [true, false, false]);
    await tester.tap(find.text('Save'));
    expect(calls.last, 'ok null');
    await send(5, {'busy': true, 'rows': [['Edited', '更新', true]]});
    await tester.tap(find.text('Save'));
    expect(calls.where((c) => c == 'ok null'), hasLength(1));
    await send(6, {'rows': [['Edited', '更新', true]], 'error': 'conflict'});
    expect(find.text('conflict'), findsOneWidget);
    expect(find.text('Edited'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(calls.last, 'cancel null');
  });
}
