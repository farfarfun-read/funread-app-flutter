import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

@Native<Int64 Function(Int64, Pointer<Utf8>)>(
  assetId: 'package:funread_app_flutter/api.dart',
  symbol: 'funread_test_store',
)
external int _fixture(int handle, Pointer<Utf8> input);

int testStore(String table, List<List<Object?>> rows) {
  final input = jsonEncode([table, rows]).toNativeUtf8();
  try {
    final store = _fixture(0, input);
    if (store == 0) throw const FormatException('Invalid database fixture');
    addTearDown(() { _fixture(store, nullptr); });
    return store;
  } finally {
    malloc.free(input);
  }
}
