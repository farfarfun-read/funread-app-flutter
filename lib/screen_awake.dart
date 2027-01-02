import 'dart:io';

import 'package:wakelock_plus/wakelock_plus.dart';

// Android exposes a single keep-screen-on flag for the whole Flutter activity.
// During navigation one page can start before the previous page has stopped.
class ScreenAwake {
  ScreenAwake(this.toggle);
  static final device = ScreenAwake((enable) async {
    if (Platform.isAndroid) await WakelockPlus.toggle(enable: enable);
  });
  final Future<void> Function(bool) toggle;
  final _owners = Set<Object>.identity();
  Future<void> _pending = Future.value();

  Future<void> set(Object owner, bool enable) {
    final wasOn = _owners.isNotEmpty;
    if (enable) {
      _owners.add(owner);
    } else {
      _owners.remove(owner);
    }
    if (wasOn == _owners.isNotEmpty) return Future.value();
    final result = _pending.then((_) => toggle(enable));
    _pending = result.catchError((Object _) {});
    return result;
  }
}
