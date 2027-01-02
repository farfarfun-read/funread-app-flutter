import 'dart:io';
import 'dart:ui' show PlatformDispatcher, isRunningOnPlatformThread;

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';

import 'diagnostics.dart';

// Android consumes the first navigation key when leaving touch mode without a focused view.
void focusReaderWindow(bool focused) {
  if (!focused || !Platform.isAndroid || !isRunningOnPlatformThread) return;
  final engine = PlatformDispatcher.instance.engineId;
  if (engine == null) return;
  try {
    using((arena) {
      final activity = androidActivity(engine);
      if (activity == null) return;
      activity.releasedBy(arena);
      final host = JClass.forName('android/app/Activity')..releasedBy(arena);
      final content = host.instanceMethodId('findViewById', '(I)Landroid/view/View;')
          .callNullable(activity, JObject.type, [JValueInt(0x01020002)]); // android.R.id.content
      if (content == null) return;
      content.releasedBy(arena);
      final view = JClass.forName('android/view/View')..releasedBy(arena);
      if (!view.instanceMethodId('hasFocus', '()Z')(content, jboolean.type, [])) {
        view.instanceMethodId('requestFocus', '()Z')(content, jboolean.type, []);
      }
    });
  } on JThrowable catch (error, stack) {
    diagnostics.record('阅读按键', error, stack);
    error.release();
  }
}

enum ReaderAlias {
  defaultIcon('DEFAULT', true),
  lightIcon('Launcher1', false),
  processText('ProcessText', true);

  const ReaderAlias(this.name, this.defaultEnabled);
  final String name;
  final bool defaultEnabled;
}

// The PROCESS_TEXT alias shares an activity with both launchers. Never disable
// the activity or enumerate all aliases when switching a launcher icon.
class AndroidComponents {
  const AndroidComponents();

  int get sdkVersion => using((arena) {
    final version = JClass.forName(r'android/os/Build$VERSION')..releasedBy(arena);
    return version.staticFieldId('SDK_INT', 'I').get(version, jint.type);
  });

  bool get supportsIcons => sdkVersion >= 26;

  bool enabled(ReaderAlias alias) => _component(alias);

  void setEnabled(ReaderAlias alias, bool enable) => _component(alias, enable);

  void selectIcon(bool light) {
    final next = light ? ReaderAlias.lightIcon : ReaderAlias.defaultIcon;
    final old = light ? ReaderAlias.defaultIcon : ReaderAlias.lightIcon;
    final wasEnabled = enabled(next);
    if (!wasEnabled) setEnabled(next, true);
    try {
      setEnabled(old, false);
    } catch (_) {
      // A failure must never leave the app without a launcher.
      if (!wasEnabled && enabled(old)) setEnabled(next, false);
      rethrow;
    }
  }

  bool _component(ReaderAlias alias, [bool? enable]) {
    try {
      return using((arena) {
        JClass type(String name) => JClass.forName(name)..releasedBy(arena);
        final context = androidApplicationContext..releasedBy(arena);
        final manager = type('android/content/Context')
            .instanceMethodId('getPackageManager', '()Landroid/content/pm/PackageManager;')(
                context, JObject.type, [])..releasedBy(arena);
        final components = type('android/content/ComponentName');
        // Context supplies the installed package including any .debug suffix.
        // The alias class name always uses the manifest namespace.
        final name = 'com.farfarfun.funread.flutter.${alias.name}'.toJString()..releasedBy(arena);
        final component = components.constructorId('(Landroid/content/Context;Ljava/lang/String;)V')(
            components, [context, name])..releasedBy(arena);
        final pm = type('android/content/pm/PackageManager');
        const active = 1, disabled = 2, dontKillApp = 1;
        if (enable == null) {
          final state = pm.instanceMethodId('getComponentEnabledSetting', '(Landroid/content/ComponentName;)I')(
              manager, jint.type, [component]);
          return state == 0 ? alias.defaultEnabled : state == active;
        }
        pm.instanceMethodId('setComponentEnabledSetting', '(Landroid/content/ComponentName;II)V')(
            manager, jvoid.type, [component, JValueInt(enable ? active : disabled), JValueInt(dontKillApp)]);
        return enable;
      });
    } on JThrowable catch (error) {
      error.release();
      throw const FormatException('无法访问应用的系统入口设置');
    }
  }
}
