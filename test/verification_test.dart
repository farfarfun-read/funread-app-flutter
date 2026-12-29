import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/photo.dart';
import 'package:funread_app_flutter/verification.dart';

void main() {
  testWidgets('preview keeps the code private until confirmation and cancel discards the draft', (tester) async {
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final results = <String?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async => results.add(await showDialog<String>(
        context: context,
        builder: (_) => VerificationPanel(origin: 'https://example.org', image: pixel),
      )),
      child: const Text('登录'),
    )))));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    const draft = ' 01 😀 雪 ';
    await tap('登录');
    expect(find.text('https://example.org'), findsOneWidget);
    await tester.enterText(find.byType(TextField), draft);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PhotoPanel)), const Size(800, 600));
    expect(find.byType(AppBar), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tap('确定');
    expect(results, [draft]);
    await tap('登录');
    await tester.enterText(find.byType(TextField), draft);
    await tap('取消');
    expect(results, [draft, null]);
  });
}
