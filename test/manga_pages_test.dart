import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/manga_status.dart';

void main() {
  const channel = MethodChannel('funread/mangaStatus');
  const codec = StandardMethodCodec();
  const volumes = [
    {'id': 1, 'message': '第一卷', 'volume': true},
    {'id': 2, 'message': '第二卷', 'volume': true},
    {'id': 3, 'message': '第三卷', 'volume': true},
  ];

  for (final horizontal in [true, false]) {
    testWidgets('comic centers chapter, prepends without moving, seeks and retries ($horizontal)', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final state = <String, Object>{
        'revision': 1, 'loading': false, 'hidden': true, 'current': 2, 'jump': 1,
        'horizontal': horizontal, 'snap': horizontal, 'instant': true, 'disableScale': true,
        'tail': 'end', 'filter': -1, 'mode': 0, 'millis': 0, 'matrix': List.filled(20, 0.0),
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'config') {
          return {'rows': volumes.sublist(1), 'state': state, 'background': 0xff141414};
        }
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> send(String method, Object argument) async {
        await messenger.handlePlatformMessage(channel.name,
          codec.encodeMethodCall(MethodCall(method, argument)), (_) {});
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const MaterialApp(home: MangaStatusPanel()));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('第二卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 2, 'jump': 1});
      await send('rows', volumes);
      expect(tester.getCenter(find.text('第二卷')), const Offset(400, 300));
      await send('scroll', -1);
      expect(tester.getCenter(find.text('第一卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 1, 'jump': 1});
      await send('state', {...state, 'revision': 2, 'jump': 2, 'current': 3});
      expect(tester.getCenter(find.text('第三卷')), const Offset(400, 300));
      expect(calls.last.arguments, {'id': 3, 'jump': 2});
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'tap');
      await send('rows', [{'id': 3, 'last': true}]);
      expect(find.text('重新加载'), findsOneWidget);
      final first = calls.last.arguments['token'];
      await tester.tap(find.text('重新加载'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'image');
      expect(calls.last.arguments['token'], isNot(first));
      expect(calls.last.arguments['id'], 3);
    });
  }
}
