import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/manga_status.dart';

void main() {
  const channel = MethodChannel('funread/mangaStatus');
  for (final ink in [false, true]) {
    testWidgets('comic loading, retry and footer follow the latest update (ink=$ink)', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final retries = <Object?>[];
      var loads = 0;
      final events = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          loads++;
          return {
            'primary': 0xff222222, 'divider': 0xff888888,
            'menuStyle': {
              'content': 'Content', 'more': 'More', 'options': ['gray_manga'], 'icons': <String, Object>{},
            },
            'state': {'revision': 0, 'loading': true},
            'ink': ink, 'labels': {'loading': '载入中', 'page': '', 'chapter': '章', 'progress': '进度',
              'gray_manga': 'Gray', 'previous': 'Prior', 'next': 'Next'},
            'accent': 0xff008855, 'text': 0xff101010, 'background': 0xffeeeeee,
          };
        }
        if (call.method == 'retry') retries.add(call.arguments);
        events.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> update(int revision, Map<String, Object> state) async {
        await messenger.handlePlatformMessage(channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('state', {'revision': revision, ...state})), (_) {});
        await tester.pump();
      }

      await tester.pumpWidget(const MaterialApp(home: MangaStatusPanel()));
      await tester.pump();
      expect(find.text('载入中'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), ink ? findsNothing : findsOneWidget);
      await update(1, {'loading': true, 'message': '目录为空', 'retry': false});
      expect(find.text('目录为空'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      await update(2, {'loading': true, 'message': '断网', 'retry': true});
      await tester.tap(find.text('重新加载'));
      expect(retries, [2]);
      await update(3, {'loading': true});
      expect(find.text('断网'), findsNothing);
      await update(4, {'loading': false, 'footer': {
        'saved': '{"footerOrientation":1,"hideChapter":true,"hideProgressRatio":true}',
        'name': '第一话', 'numbers': [1, 4, 0, 2], 'ratio': '25.0%',
      }, 'clock': '12:01'});
      await update(2, {'loading': true, 'message': '断网', 'retry': true});
      expect(find.text('第一话 2/4 '), findsWidgets);
      expect(find.text('12:01'), findsWidgets);
      expect(find.text('断网'), findsNothing);
      expect(tester.widget<Text>(find.text('第一话 2/4 ').first).style!.fontSize, 8);
      await tester.pumpAndSettle();
      expect(loads, 1);
      expect(find.text('Prior'), findsNothing);
      await update(5, {'loading': false, 'footer': {'saved': '{"hideFooter":true}'}, 'menu': true, 'flags': 1,
        'controls': {
          'manga': true, 'title': 'Offline comic', 'revision': 1, 'closing': false, 'animate': false,
          'actions': ['gray_manga'], 'count': 4, 'position': 1, 'previous': true, 'next': true,
        }});
      expect(find.text('Offline comic'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 1);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Gray'), findsOneWidget);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      expect(events.last, 'opened');
      await messenger.handlePlatformMessage(channel.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('dismissPicker')), (_) {});
      await tester.pumpAndSettle();
      expect(find.text('Gray'), findsNothing);
      expect(find.text('Prior'), findsOneWidget);
      expect(events.last, 'closed');
      await tester.tap(find.text('Prior'));
      await tester.pump();
      expect(events.last, 'previous');
      await update(6, {'loading': false, 'menu': false});
      expect(loads, 1);
      expect(find.text('Prior'), findsNothing);
      expect(find.text('第一话 2/4 '), findsNothing);
      expect(find.text('12:01'), findsNothing);
    });
  }
}
