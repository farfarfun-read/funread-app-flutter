import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/dict.dart';

void main() {
  for (final count in [0, 4, 5]) {
    testWidgets('lookup with $count enabled dictionaries', (tester) async {
      const channel = MethodChannel('funread/dict');
      final messenger = tester.binding.defaultBinaryMessenger;
      final searches = <int>[];
      Map? link;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'config':
            return {
              'background': 0xffffffff, 'primary': 0xff111111,
              'accent': 0xff2244ff, 'text': 0xff111111, 'secondary': 0xff555555,
            };
          case 'rules':
            return List.generate(count, (i) => 'Dict $i');
          case 'search':
            searches.add(call.arguments['index'] as int);
            expect(call.arguments['request'], searches.length);
          case 'link':
            link = call.arguments as Map;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const MaterialApp(home: DictPanel()));
      await tester.pump();
      if (count == 0) {
        expect(searches, isEmpty);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        return;
      }
      expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, count > 4);
      expect(tester.widget<TabBar>(find.byType(TabBar)).labelColor, const Color(0xff111111));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(searches, [0]);
      await tester.tap(find.text('Dict 0'));
      await tester.tap(find.text('Dict 1'));
      await tester.pump();
      expect(searches, [0, 1]);
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('result', {
          'request': 2, 'parts': [
            {'text': 'More', 'link': 2, 'underline': true},
            {'text': ' snow 雪', 'bold': true},
          ],
        })), null);
      await messenger.handlePlatformMessage(channel.name,
        channel.codec.encodeMethodCall(const MethodCall('result', {
          'request': 1, 'parts': [{'text': 'Old response'}],
        })), null);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final text = find.text('More snow 雪');
      final result = tester.widget<Text>(text).textSpan! as TextSpan;
      expect(result.children!.last.style!.fontWeight, FontWeight.bold);
      await tester.tapAt(tester.getTopLeft(text) + const Offset(9, 10));
      expect(link, {'index': 2, 'request': 2});
    });
  }
}
