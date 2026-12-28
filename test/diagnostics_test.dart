import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/diagnostics.dart';
import 'package:funread_app_flutter/logs.dart';

void main() {
  test('diagnostics keep bounded app frames without credentials or paths across restarts', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final log = Diagnostics()..attach(root);
    final stack = StackTrace.fromString('package:funread_app_flutter/main.dart:10:2\n/private/secret');
    for (var n = 0; n < 21; n++) {
      log.record('Dart', const FormatException('secret'), stack, crash: true);
    }
    log.record('书库', StateError('secret'), stack);
    final restored = Diagnostics()..attach(root);
    expect(restored.events, isEmpty);
    expect(restored.crashes, hasLength(20));
    expect(restored.crashes.first, contains('main.dart:10:2'));
    expect(restored.crashes.join(), isNot(contains('secret')));
    restored.clear(true);
    expect((Diagnostics()..attach(root)).crashes, isEmpty);
  });

  testWidgets('app log can inspect and clear transient events', (tester) async {
    final log = Diagnostics()..record('书库', StateError('secret'), null);
    await tester.pumpWidget(MaterialApp(home: DiagnosticLog(log: log, crash: false)));
    await tester.tap(find.textContaining('书库'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(find.text('空'), findsOneWidget);
  });
}
