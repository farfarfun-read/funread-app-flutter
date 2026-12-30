import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/screen_awake.dart';
import 'package:funread_app_flutter/transfer_locks.dart';
import 'package:funread_app_flutter/transfers.dart';

void main() {
  test('校验页和阅读器共享一个亮屏标志，仅最后离开的页面会关闭', () async {
    final events = <bool>[];
    final display = ScreenAwake((enable) async => events.add(enable));
    final reader = Object(), checks = Object();
    await Future.wait([
      display.set(reader, true), display.set(checks, true), display.set(reader, false),
      display.set(checks, true), display.set(reader, false), display.set(checks, false),
    ]);
    expect(events, [true, false]);
  });

  test('取消校验不影响并行下载和 Web，超时后迟到的进度不会重启已结束的服务', () async {
    final events = <(String?, String?)>[];
    final tasks = Transfers((text, action) async => events.add((text, action?.id)));
    final check = TransferAction('校验', '取消', () => tasks.set(3, null));
    await tasks.set(1, 'web', webToken: 'web', wakeLock: true);
    await tasks.set(2, 'download');
    await tasks.set(3, '0/2', action: check);
    expect(tasks.serviceState, {'token': 'web', 'locks': 'cpuAndWifi', 'action': check.id});
    expect(events.last, ('web、download、0/2', check.id));
    tasks.dispatch(check.id, cancel: true);
    await tasks.set(3, '1/2', action: check, update: true);
    expect(tasks.serviceState, {'token': 'web', 'locks': 'cpuAndWifi'});
    expect(events.last, ('web、download', null));
    await tasks.set(1, null);
    expect(tasks.serviceState['locks'], 'cpu');
    await tasks.set(3, '0/1', action: check);
    final latest = events.length;
    await Future.wait([tasks.expire(() async => false), tasks.set(3, '1/1', action: check, update: true)]);
    expect(events, hasLength(latest));
    expect(tasks.serviceState, {'token': '', 'locks': 'none'});
  });

  test('进度刷新先于定时探测发现后台服务已退出，不自动重启服务', () async {
    var posted = 0, expired = 0;
    final tasks = Transfers((_, _) async { posted++; }, running: () async => false);
    await tasks.set(1, '校验', onTimeout: () => expired++);
    await tasks.set(1, '校验 1/2', update: true);
    await tasks.expire(() async => false);
    expect(posted, 1);
    expect(expired, 1);
    expect(tasks.serviceState['locks'], 'none');
  });

  test('Web 唤醒锁按会话启用，切换或退出只释放没有下载使用的锁', () async {
    final events = <String>[];
    final locks = TransferLocks(acquire: (wifi) {
      final name = wifi ? 'wifi' : 'cpu';
      events.add('+$name');
      return () => events.add('-$name');
    });
    final tasks = Transfers((text, _) async {
      if (text == 'download、denied') throw const FormatException();
    }, onChange: (state) => locks.set(TransferLock.values.byName(state['locks']!)));
    await tasks.set(1, 'web', webToken: 'web1');
    expect(tasks.serviceState, {'token': 'web1', 'locks': 'none'});
    await tasks.set(2, 'download');
    expect(events, ['+cpu']);
    await tasks.set(1, null);
    await expectLater(tasks.set(1, 'denied', webToken: 'denied', wakeLock: true), throwsFormatException);
    expect(tasks.serviceState, {'token': '', 'locks': 'cpu'});
    await tasks.set(1, 'web', webToken: 'web2', wakeLock: true);
    await tasks.set(2, null);
    expect(tasks.serviceState, {'token': 'web2', 'locks': 'cpuAndWifi'});
    await tasks.set(3, 'download');
    await tasks.set(1, null);
    expect(events, ['+cpu', '+wifi', '-wifi']);
    await tasks.set(3, null);
    expect(events, ['+cpu', '+wifi', '-wifi', '-cpu']);
    expect(tasks.serviceState, {'token': '', 'locks': 'none'});
  });

  test('Wi-Fi 锁失败只回滚本次新增的 CPU 锁，释放失败仍会释放剩余锁', () {
    var cpu = 0, reject = true;
    final locks = TransferLocks(acquire: (wifi) {
      if (wifi) {
        if (reject) throw const FormatException();
        return () => throw const FormatException();
      }
      cpu++;
      return () { cpu--; };
    });
    expect(() => locks.set(TransferLock.cpuAndWifi), throwsFormatException);
    expect(cpu, 0);
    locks.set(TransferLock.cpu);
    expect(() => locks.set(TransferLock.cpuAndWifi), throwsFormatException);
    expect(cpu, 1);
    reject = false;
    locks.set(TransferLock.cpuAndWifi);
    expect(() => locks.set(TransferLock.none), throwsFormatException);
    expect(cpu, 0);
    locks.set(TransferLock.none);
    expect(cpu, 0);
  });

  test('结束 Web 时通知更新失败仍移除会话，下载保留自己的 CPU 锁', () async {
    final states = <Map<String, String>>[];
    var reject = false;
    final tasks = Transfers((label, _) async {
      if (reject) throw const FormatException('通知失败');
    }, onChange: states.add);
    await tasks.set(1, 'download');
    await tasks.set(2, 'web', webToken: 'token', wakeLock: true);
    reject = true;
    await expectLater(tasks.set(2, null), throwsFormatException);
    expect(states.last, {'token': '', 'locks': 'cpu'});
    await expectLater(tasks.set(1, null), throwsFormatException);
    expect(states.last, {'token': '', 'locks': 'none'});
  });

  test('timeout cancels active owners once and ignores a late event after restart', () async {
    final expired = <int>[];
    final tasks = Transfers((_, _) async {});
    for (final id in [1, 2, 3]) {
      await tasks.set(id, 'job', onTimeout: () => expired.add(id));
    }
    await tasks.set(2, null);
    await tasks.expire(() async => false);
    await tasks.expire(() async => false);
    expect(expired, [1, 3]);
    await tasks.set(4, 'job', onTimeout: () => expired.add(4));
    await tasks.expire(() async => true);
    expect(expired, [1, 3]);
    await tasks.expire(() async => false);
    expect(expired.last, 4);
  });

  test('concurrent downloads and web share one notification until the last stop', () async {
    final events = <String?>[];
    final tasks = Transfers((text, _) async {
      if (text == 'denied') throw const FormatException();
      events.add(text);
    });
    await expectLater(tasks.set(1, 'denied'), throwsFormatException);
    await Future.wait([
      tasks.set(1, 'web'), tasks.set(2, 'download'), tasks.set(3, 'download'),
      tasks.set(2, null), tasks.set(1, null), tasks.set(3, null), tasks.set(3, null),
    ]);
    expect(events, ['web', 'web、download', 'web、download', 'web、download', 'download', null]);
  });
}
