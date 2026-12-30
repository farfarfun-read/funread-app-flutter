import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';

// Read the same three resources shipped with the Android web editor. The
// Flutter asset bundle lives under a different prefix inside the APK.
enum SourceGuide {
  ruleHelp,
  jsHelp,
  regexHelp;

  Future<String> load() => Isolate.run(() {
    try {
      return using((arena) {
        JClass type(String name) => JClass.forName(name)..releasedBy(arena);
        final context = androidApplicationContext..releasedBy(arena);
        final assets = type('android/content/Context').instanceMethodId(
          'getAssets', '()Landroid/content/res/AssetManager;',
        )(context, JObject.type, [])..releasedBy(arena);
        final path = 'web/help/md/$name.md'.toJString()..releasedBy(arena);
        final input = type('android/content/res/AssetManager').instanceMethodId(
          'open', '(Ljava/lang/String;)Ljava/io/InputStream;',
        )(assets, JObject.type, [path])..releasedBy(arena);
        final stream = type('java/io/InputStream');
        try {
          final read = stream.instanceMethodId('read', '([B)I');
          final buffer = JByteArray(8192)..releasedBy(arena);
          final bytes = BytesBuilder(copy: false);
          while (true) {
            final count = read(input, jint.type, [buffer]);
            if (count < 0) break;
            bytes.add(Uint8List.sublistView(buffer.getRange(0, count)));
          }
          return utf8.decode(bytes.takeBytes());
        } finally {
          stream.instanceMethodId('close', '()V')(input, jvoid.type, []);
        }
      });
    } on JThrowable catch (error) {
      error.release();
      throw const FormatException('读取帮助失败');
    }
  });
}
