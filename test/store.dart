import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

@Native<Int64 Function(Int64, Pointer<Utf8>)>(
  assetId: 'package:funread_app_flutter/api.dart',
  symbol: 'funread_test_store',
)
external int _fixture(int handle, Pointer<Utf8> input);

int testStore(String table, List<List<Object?>> rows, {Map<String, List<List<Object?>>> related = const {}}) {
  final input = jsonEncode([[table, rows], for (final e in related.entries) [e.key, e.value]]).toNativeUtf8();
  try {
    final store = _fixture(0, input);
    if (store == 0) throw const FormatException('Invalid database fixture');
    addTearDown(() { _fixture(store, nullptr); });
    return store;
  } finally {
    malloc.free(input);
  }
}

List<Object?> rssRow(String key, String name, String group, int order) => [
  key, name, '', group, null, true, ...List.filled(10, null), false, 0,
  ...List.filled(12, null), true, true, null, 0, order,
];

Future<void> waitForRows(WidgetTester tester, String name, int count) async {
  final rows = find.text(name);
  for (var i = 0; i < 100 && rows.evaluate().length != count; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(rows, findsNWidgets(count));
  await tester.pumpAndSettle();
}
