import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';
import 'package:mime/mime.dart';

// FileManageActivity.openFileUri grants the viewer read access to this URI only.
Future<void> openAndroidFile(File file) async {
  try {
    using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);

      final context = androidApplicationContext..releasedBy(arena);
      final app = type('android/content/Context');
      final package = app.instanceMethodId('getPackageName', '()Ljava/lang/String;')(
          context, JString.type, []).toDartString(releaseOriginal: true);
      final files = type('java/io/File');
      final path = files.constructorId('(Ljava/lang/String;)V')(files, [string(file.path)])..releasedBy(arena);
      final provider = type('androidx/core/content/FileProvider');
      final uri = provider.staticMethodId('getUriForFile',
          '(Landroid/content/Context;Ljava/lang/String;Ljava/io/File;)Landroid/net/Uri;')(
          provider, JObject.type, [context, string('$package.files'), path])..releasedBy(arena);
      final intents = type('android/content/Intent');
      final intent = intents.constructorId('(Ljava/lang/String;)V')(
          intents, [string('android.intent.action.VIEW')])..releasedBy(arena);
      intents.instanceMethodId('setDataAndType', '(Landroid/net/Uri;Ljava/lang/String;)Landroid/content/Intent;')(
          intent, JObject.type, [uri, string(lookupMimeType(file.path) ?? '*/*')]).release();
      // FLAG_ACTIVITY_NEW_TASK | FLAG_GRANT_READ_URI_PERMISSION
      intents.instanceMethodId('addFlags', '(I)Landroid/content/Intent;')(
          intent, JObject.type, [JValueInt(0x10000001)]).release();
      app.instanceMethodId('startActivity', '(Landroid/content/Intent;)V')(context, jvoid.type, [intent]);
    });
  } on JThrowable catch (error) {
    final missing = error.message.contains('ActivityNotFoundException');
    error.release();
    throw FileSystemException(missing ? '没有可打开此文件的应用' : '无法打开此文件');
  }
}
