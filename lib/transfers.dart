import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

class Transfers {
  Transfers(this.notify);
  final Future<void> Function(String?) notify;
  final _tasks = <Object, String>{};
  Future<void> _pending = Future.value();

  Future<void> set(Object owner, String? label) {
    final result = _pending.then((_) async {
      if (label == null && !_tasks.containsKey(owner)) return;
      final next = {..._tasks};
      if (label == null) {
        next.remove(owner);
      } else {
        next[owner] = label;
      }
      try {
        await notify(next.isEmpty ? null : next.values.toSet().join('、'));
      } finally {
        if (label == null) _tasks.remove(owner);
      }
      if (label != null) _tasks[owner] = label;
    });
    _pending = result.catchError((Object _) {});
    return result;
  }
}

Future<void> setTransfer(Object owner, String? label) =>
    Platform.isAndroid ? _transfers.set(owner, label) : Future.value();

final _transfers = Transfers((text) async {
  final running = await FlutterForegroundTask.isRunningService;
  ServiceRequestResult result;
  if (text == null) {
    if (!running) return;
    result = await FlutterForegroundTask.stopService();
  } else if (running) {
    result = await FlutterForegroundTask.updateService(notificationText: text);
  } else {
    if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted &&
        await FlutterForegroundTask.requestNotificationPermission() != NotificationPermission.granted) {
      throw const FormatException('请允许通知后再开启后台传输');
    }
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(channelId: 'transfers', channelName: '数据传输'),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowAutoRestart: false,
        stopWithTask: true,
      ),
    );
    result = await FlutterForegroundTask.startService(
      serviceId: 1122,
      serviceTypes: [ForegroundServiceTypes.dataSync],
      notificationTitle: '趣读 · 传输中',
      notificationText: text,
    );
  }
  if (result is ServiceRequestFailure) throw result.error;
});
