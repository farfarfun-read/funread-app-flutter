import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

class Transfers {
  Transfers(this.notify);
  final Future<void> Function(String?) notify;
  final _tasks = <Object, (String, void Function()?)>{};
  Future<void> _pending = Future.value();

  Future<void> expire(Future<bool> Function() running) {
    final result = _pending.then((_) async {
      if (_tasks.isEmpty || await running()) return;
      final expired = _tasks.values.toList();
      _tasks.clear();
      for (final task in expired) {
        task.$2?.call();
      }
    });
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> set(Object owner, String? label, {void Function()? onTimeout}) {
    final result = _pending.then((_) async {
      if (label == null && !_tasks.containsKey(owner)) return;
      final next = {..._tasks};
      if (label == null) {
        next.remove(owner);
      } else {
        next[owner] = (label, onTimeout);
      }
      try {
        await notify(next.isEmpty ? null : next.values.map((task) => task.$1).toSet().join('、'));
      } finally {
        if (label == null) _tasks.remove(owner);
      }
      if (label != null) _tasks[owner] = (label, onTimeout);
    });
    _pending = result.catchError((Object _) {});
    return result;
  }
}

Future<void> setTransfer(Object owner, String? label, {void Function()? onTimeout}) =>
    Platform.isAndroid ? _transfers.set(owner, label, onTimeout: onTimeout) : Future.value();

@pragma('vm:entry-point')
void _transferTask() => FlutterForegroundTask.setTaskHandler(_TransferHandler());

class _TransferHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    if (isTimeout) FlutterForegroundTask.sendDataToMain('dataSyncTimeout');
  }
}

void _onTransferEvent(Object event) {
  if (event == 'dataSyncTimeout') {
    unawaited(_transfers.expire(() => FlutterForegroundTask.isRunningService));
  }
}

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
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback(_onTransferEvent);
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
      callback: _transferTask,
      serviceTypes: [ForegroundServiceTypes.dataSync],
      notificationTitle: '趣读 · 传输中',
      notificationText: text,
    );
  }
  if (result is ServiceRequestFailure) throw result.error;
});
