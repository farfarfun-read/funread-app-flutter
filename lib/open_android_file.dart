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

typedef AndroidTextAction = ({String label, String package, String name});

// TextActionMenu keeps PackageManager order and duplicate labels. The Flutter
// engine's process-text channel maps activity class names to labels and loses
// the resolver order as well as same-class activities from different packages.
List<AndroidTextAction>? androidTextActions() => _textComponents(tts: false);

// flutter_tts exposes package names. Android's engine picker displays the
// localized service label and stores the package as its stable value.
Map<String, String> androidSpeechLabels() => {
  for (final service in _textComponents(tts: true) ?? const <AndroidTextAction>[]) service.package: service.label,
};

List<AndroidTextAction>? _textComponents({required bool tts}) {
  if (!Platform.isAndroid) return null;
  try {
    return using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final manager = type('android/content/Context')
          .instanceMethodId('getPackageManager', '()Landroid/content/pm/PackageManager;')(
              context, JObject.type, [])..releasedBy(arena);
      final intents = type('android/content/Intent');
      final intent = intents.constructorId('(Ljava/lang/String;)V')(
          intents, [string(tts ? 'android.intent.action.TTS_SERVICE' : 'android.intent.action.PROCESS_TEXT')])..releasedBy(arena);
      if (!tts) {
        intents.instanceMethodId('setType', '(Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [string('text/plain')]).release();
      }
      final matches = type('android/content/pm/PackageManager')
          .instanceMethodId(tts ? 'queryIntentServices' : 'queryIntentActivities', '(Landroid/content/Intent;I)Ljava/util/List;')(
              manager, JObject.type, [intent, JValueInt(0)])..releasedBy(arena);
      final list = type('java/util/List');
      final count = list.instanceMethodId('size', '()I')(matches, jint.type, []);
      final get = list.instanceMethodId('get', '(I)Ljava/lang/Object;');
      final resolve = type('android/content/pm/ResolveInfo');
      final info = tts ? resolve.instanceFieldId('serviceInfo', 'Landroid/content/pm/ServiceInfo;')
          : resolve.instanceFieldId('activityInfo', 'Landroid/content/pm/ActivityInfo;');
      final item = type('android/content/pm/PackageItemInfo');
      final package = item.instanceFieldId('packageName', 'Ljava/lang/String;');
      final name = item.instanceFieldId('name', 'Ljava/lang/String;');
      final label = resolve.instanceMethodId('loadLabel', '(Landroid/content/pm/PackageManager;)Ljava/lang/CharSequence;');
      final toString = type('java/lang/Object').instanceMethodId('toString', '()Ljava/lang/String;');
      final actions = <AndroidTextAction>[];
      for (var i = 0; i < count; i++) {
        final match = get(matches, JObject.type, [JValueInt(i)])..releasedBy(arena);
        final component = info.get(match, JObject.type)..releasedBy(arena);
        final title = label(match, JObject.type, [manager])..releasedBy(arena);
        actions.add((
          label: toString(title, JString.type, []).toDartString(releaseOriginal: true),
          package: package.get(component, JString.type).toDartString(releaseOriginal: true),
          name: name.get(component, JString.type).toDartString(releaseOriginal: true),
        ));
      }
      return actions;
    });
  } on JThrowable catch (error) {
    error.release();
    return null;
  }
}

Future<void> processAndroidText(AndroidTextAction action, String text) => _view((action, text));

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
        (AndroidTextAction _, String _) => 'android.intent.action.PROCESS_TEXT',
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
      } else if (target case (AndroidTextAction component, String selected)) {
        intents.instanceMethodId('setType', '(Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [string('text/plain')]).release();
        intents.instanceMethodId('setClassName', '(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [string(component.package), string(component.name)]).release();
        intents.instanceMethodId('putExtra', '(Ljava/lang/String;Z)Landroid/content/Intent;')(
            intent, JObject.type, [string('android.intent.extra.PROCESS_TEXT_READONLY'), false]).release();
        intents.instanceMethodId('putExtra', '(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;')(
            intent, JObject.type, [string('android.intent.extra.PROCESS_TEXT'), string(selected)]).release();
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
    if (target is (AndroidTextAction, String)) throw const FormatException('执行文本菜单操作出错');
    if (target is String) throw FormatException(missing ? '没有可用的搜索应用' : '无法搜索所选文字');
    if (target is Uri) throw FormatException(missing ? '没有可用的外部浏览器' : '无法打开此网页');
    throw FileSystemException(missing ? '没有可打开此文件的应用' : '无法打开此文件');
  }
}
