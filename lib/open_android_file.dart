import 'dart:io';

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';
import 'package:mime/mime.dart';

// FileManageActivity.openFileUri grants the viewer read access to this URI only.
Future<void> openAndroidFile(File file) => _view(file);

enum _Settings { tts }

Future<void> openAndroidSpeechSettings() => _view(_Settings.tts);

Future<void> openAndroidPage(Uri page) {
  if (!{'http', 'https'}.contains(page.scheme) || page.host.isEmpty || page.userInfo.isNotEmpty) {
    throw const FormatException('只允许 HTTP 或 HTTPS 网页地址');
  }
  return _view(page);
}

Future<void> searchAndroidText(String text) {
  final uri = Uri.tryParse(text);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return openAndroidPage(uri);
  if (text.trim().isEmpty) throw const FormatException('没有选择文字');
  return _view(text);
}

Future<void> _view(Object target) async {
  try {
    using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);

      final context = androidApplicationContext..releasedBy(arena);
      final app = type('android/content/Context');
      final intents = type('android/content/Intent');
      final action = switch (target) {
        _Settings.tts => 'com.android.settings.TTS_SETTINGS',
        String() => 'android.intent.action.WEB_SEARCH',
        _ => 'android.intent.action.VIEW',
      };
      final intent = intents.constructorId('(Ljava/lang/String;)V')(intents, [string(action)])..releasedBy(arena);
      if (target is File) {
        final package = app.instanceMethodId('getPackageName', '()Ljava/lang/String;')(
            context, JString.type, []).toDartString(releaseOriginal: true);
        final files = type('java/io/File');
        final path = files.constructorId('(Ljava/lang/String;)V')(files, [string(target.path)])..releasedBy(arena);
        final provider = type('androidx/core/content/FileProvider');
        final uri = provider.staticMethodId('getUriForFile',
            '(Landroid/content/Context;Ljava/lang/String;Ljava/io/File;)Landroid/net/Uri;')(
            provider, JObject.type, [context, string('$package.files'), path])..releasedBy(arena);
        intents.instanceMethodId('setDataAndType', '(Landroid/net/Uri;Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [uri, string(lookupMimeType(target.path) ?? '*/*')]).release();
      } else if (target is String) {
        intents.instanceMethodId('putExtra', '(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [string('query'), string(target)]).release();
      } else if (target is Uri) {
        final uris = type('android/net/Uri');
        final uri = uris.staticMethodId('parse', '(Ljava/lang/String;)Landroid/net/Uri;')(
            uris, JObject.type, [string(target.toString())])..releasedBy(arena);
        intents.instanceMethodId('setData', '(Landroid/net/Uri;)Landroid/content/Intent;')(
            intent, JObject.type, [uri]).release();
      }
      // FLAG_ACTIVITY_NEW_TASK, grant read permission only for our FileProvider.
      intents.instanceMethodId('addFlags', '(I)Landroid/content/Intent;')(
          intent, JObject.type, [JValueInt(target is File ? 0x10000001 : 0x10000000)]).release();
      app.instanceMethodId('startActivity', '(Landroid/content/Intent;)V')(context, jvoid.type, [intent]);
    });
  } on JThrowable catch (error) {
    final missing = error.message.contains('ActivityNotFoundException');
    error.release();
    if (target == _Settings.tts) throw const FormatException('无法打开系统 TTS 设置');
    if (target is String) throw FormatException(missing ? '没有可用的搜索应用' : '无法搜索所选文字');
    if (target is Uri) throw FormatException(missing ? '没有可用的外部浏览器' : '无法打开此网页');
    throw FileSystemException(missing ? '没有可打开此文件的应用' : '无法打开此文件');
  }
}
