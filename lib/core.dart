import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

@Native<Pointer<Utf8> Function(Pointer<Utf8>)>(symbol: 'funread_records')
external Pointer<Utf8> _records(Pointer<Utf8> input);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'funread_free')
external void _free(Pointer<Utf8> output);

Map<String, dynamic> recordPage(String json) {
  final input = json.toNativeUtf8();
  try {
    final output = _records(input);
    if (output == nullptr) {
      throw const FormatException('Invalid reading records');
    }
    try {
      return jsonDecode(output.toDartString()) as Map<String, dynamic>;
    } finally {
      _free(output);
    }
  } finally {
    malloc.free(input);
  }
}
