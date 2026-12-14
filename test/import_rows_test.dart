import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/import_rows.dart';

void main() {
  testWidgets('import preview distinguishes duplicate names, edits and bulk selection', (tester) async {
    const channel = MethodChannel('funread/importRows');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff001122, 'background': 0xffffffff, 'accent': 0xff003366, 'text': 0xff101010,
          'secondary': 0xff666666, 'extent': 52.0, 'labels': {'open': 'Open'},
        };
      }
      if (call.method == 'ready') return [['Same', '已有', false], ['Same', '更新', true]];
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
    expect(calls, ['toggle 1', 'open 0', 'toggle 0']);
    Future<void> send(String method, List data) async {
      await messenger.handlePlatformMessage(channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method, data)), (_) {});
      await tester.pumpAndSettle();
    }
    await send('row', [1, ['Edited', '更新', false]]);
    expect(find.text('Edited'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).every((c) => !c.value!), isTrue);
    await send('rows', [['Same', '已有', true], ['Edited', '更新', true], ['书' * 100, '新增', true]]);
    expect(find.text('新增'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).every((c) => c.value!), isTrue);
  });
}
