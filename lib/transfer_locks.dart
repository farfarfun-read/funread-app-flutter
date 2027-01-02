import 'dart:io';

import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';

enum TransferLock { none, cpu, cpuAndWifi }

typedef ReleaseLock = void Function();

/// Each instance belongs to one Flutter engine. The engine that acquires a
/// native lock also releases it, including on Android dataSync timeouts.
class TransferLocks {
  TransferLocks({this.acquire = _androidLock});
  TransferLocks.forService(String name) : acquire = ((wifi) => _androidLock(wifi, tag: 'funread:$name'));
  final ReleaseLock Function(bool wifi) acquire;
  ReleaseLock? _cpu, _wifi;

  void set(TransferLock mode) {
    final hadCpu = _cpu != null;
    if (mode != TransferLock.none) _cpu ??= acquire(false);
    if (mode == TransferLock.cpuAndWifi) {
      try {
        _wifi ??= acquire(true);
      } catch (_) {
        // A concurrent download may already own the CPU lock.
        if (!hadCpu) set(TransferLock.none);
        rethrow;
      }
      return;
    }
    final wifi = _wifi;
    _wifi = null;
    try {
      wifi?.call();
    } finally {
      if (mode == TransferLock.none) {
        final cpu = _cpu;
        _cpu = null;
        cpu?.call();
      }
    }
  }
}

ReleaseLock _androidLock(bool wifi, {String tag = 'funread:Transfer'}) {
  if (!Platform.isAndroid) return () {};
  try {
    return using((arena) {
      JClass type(String name) => JClass.forName(name)..releasedBy(arena);
      JString string(String value) => value.toJString()..releasedBy(arena);
      final context = androidApplicationContext..releasedBy(arena);
      final manager = type('android/content/Context')
          .instanceMethodId('getSystemService', '(Ljava/lang/String;)Ljava/lang/Object;')(
              context, JObject.type, [string(wifi ? 'wifi' : 'power')])..releasedBy(arena);
      const powerManager = 'android/os/PowerManager', wifiManager = 'android/net/wifi/WifiManager';
      const partialWakeLock = 1, wifiModeFullHighPerf = 3;
      final lockType = wifi ? r'android/net/wifi/WifiManager$WifiLock' : r'android/os/PowerManager$WakeLock';
      final methods = type(lockType);
      final release = methods.instanceMethodId('release', '()V');
      final lock = type(wifi ? wifiManager : powerManager)
          .instanceMethodId(wifi ? 'createWifiLock' : 'newWakeLock', '(ILjava/lang/String;)L$lockType;')(
              manager, JObject.type, [JValueInt(wifi ? wifiModeFullHighPerf : partialWakeLock), string(tag)]);
      try {
        methods.instanceMethodId('setReferenceCounted', '(Z)V')(lock, jvoid.type, [false]);
        methods.instanceMethodId('acquire', '()V')(lock, jvoid.type, []);
      } catch (_) {
        lock.release();
        rethrow;
      }
      return () {
        try {
          release(lock, jvoid.type, []);
        } on JThrowable catch (error) {
          error.release();
          throw const FormatException('无法释放传输唤醒锁');
        } finally {
          lock.release();
        }
      };
    });
  } on JNullError {
    if (wifi) return () {}; // Some devices do not provide a Wi-Fi service.
    throw const FormatException('设备缺少电源管理服务');
  } on JThrowable catch (error) {
    error.release();
    throw const FormatException('无法启用传输唤醒锁');
  }
}
