import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/image_config.dart';

void main() {
  testWidgets('welcome image actions and switches address the right theme', (tester) async {
    const channel = MethodChannel('funread/imageConfig');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {
          'primary': 0xff333333, 'text': 0xff111111, 'secondary': 0xff888888,
          'accent': 0xff0000ff, 'background': 0xffffffff, 'divider': 0xffdddddd,
          'labels': {'delete': '删除', 'select': '选择图片'},
          'rows': [
            {'title': '白天'},
            {'key': 'welcomeImagePath', 'title': '背景图', 'description': 'day.png', 'selected': true},
            {'key': 'welcomeShowText', 'title': '文字', 'description': '说明', 'checked': true, 'enabled': true},
            {'title': '夜间'},
            {'key': 'welcomeImagePathDark', 'title': '背景图', 'description': '选择图片', 'selected': false},
            {'key': 'welcomeShowTextDark', 'title': '文字', 'description': '说明', 'checked': true, 'enabled': false},
          ],
        };
      }
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ImageConfigPanel()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文字').last);
    expect(calls, isEmpty);
    await tester.tap(find.text('文字').first);
    expect(calls.single.arguments, {'key': 'welcomeShowText', 'value': false});
    await tester.tap(find.text('背景图').last);
    expect(calls.last.arguments, {'key': 'welcomeImagePathDark'});
    await tester.tap(find.text('day.png'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {'key': 'welcomeImagePath'});
    expect(calls.map((c) => c.method), ['toggle', 'select', 'delete']);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('rows', [
        {'key': 'welcomeImagePathDark', 'title': '背景图', 'description': 'dark.png', 'selected': true},
      ])), null);
    await tester.pumpAndSettle();
    expect(find.text('dark.png'), findsOneWidget);
    await messenger.handlePlatformMessage(channel.name,
      channel.codec.encodeMethodCall(const MethodCall('rows', [
        {'key': 'coverRule', 'title': '封面规则', 'description': '编辑规则'},
        {'key': 'coverShowName', 'title': '显示书名', 'description': '说明', 'checked': false, 'enabled': true},
        {'key': 'coverShowAuthor', 'title': '显示作者', 'description': '说明', 'checked': true, 'enabled': false},
      ])), null);
    await tester.pumpAndSettle();
    final author = tester.widget<Switch>(find.byType(Switch).last);
    expect(author.value, isTrue);
    expect(author.onChanged, isNull);
    await tester.tap(find.text('封面规则'));
    expect(calls.last.method, 'coverRule');
    expect(calls.last.arguments, {'key': 'coverRule'});
  });
}
