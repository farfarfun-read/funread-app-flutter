import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/search_scope.dart';

void main() {
  testWidgets('scope retains group order and source URL when filtering duplicate names', (tester) async {
    const channel = MethodChannel('funread/searchScope');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'config') {
        return {'background': 0xffffffff, 'text': 0xff111111, 'primary': 0xff112233,
          'secondary': 0xff555555, 'accent': 0xff0055aa, 'foreground': 0xffffffff, 'filter': pixel,
          'labels': {for (final key in ['group', 'source', 'filter', 'title', 'ok', 'all', 'cancel']) key: key}};
      }
      if (call.method == 'groups') return ['雪', 'Rain'];
      calls.add(call);
      return null;
    });
    Future<void> rows(String query, List<String> urls) async {
      await messenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(
        MethodCall('sources', {'query': query, 'items': [
          for (final url in urls) {'url': url, 'name': 'Duplicate', 'key': 'Duplicate::$url'},
        ]})), null);
      await tester.pump();
    }
    await tester.pumpWidget(const MaterialApp(home: SearchScopePanel()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rain'));
    await tester.tap(find.text('雪'));
    await tester.tap(find.text('source'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, '');
    await rows('', ['a', 'b']);
    await tester.tap(find.text('Duplicate').last);
    await tester.tap(find.byTooltip('filter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a');
    expect(calls.last.arguments, 'a');
    await rows('a', ['a']);
    await rows('', ['a', 'b']);
    expect(find.text('Duplicate'), findsOneWidget);
    await tester.tap(find.text('ok'));
    expect(calls.last.arguments, {'source': 'Duplicate::b'});
    await tester.tap(find.text('group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ok'));
    expect(calls.last.arguments, {'groups': ['Rain', '雪']});
    await tester.tap(find.text('all'));
    expect(calls.last.arguments, {'source': ''});
    await tester.tap(find.text('cancel'));
    expect(calls.last.method, 'cancel');
  });
}
