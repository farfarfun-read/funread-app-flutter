import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'api.dart' show stopWebListeners;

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

String? _webToken;

void watchWebTransfer(String token, bool enabled) {
  if (!Platform.isAndroid || (!enabled && token != _webToken)) return;
  _webToken = enabled ? token : null;
  FlutterForegroundTask.sendDataToTask(_webToken ?? '');
}

@pragma('vm:entry-point')
void _transferTask() => FlutterForegroundTask.setTaskHandler(_TransferHandler());

class _TransferHandler extends TaskHandler {
  String _token = '';

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    debugPrint('Transfer worker ready');
    FlutterForegroundTask.sendDataToMain('transferReady');
  }

  @override
  void onReceiveData(Object data) {
    if (data is String) _token = data;
    debugPrint('Transfer worker has listener: ${_token.isNotEmpty}');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    debugPrint('Transfer worker stopped, timeout: $isTimeout');
    if (!isTimeout) return;
    try {
      // Android may freeze the UI isolate before it can dispatch the stop request.
      if (_token.isNotEmpty) {
        final stopped = stopWebListeners(_token);
        debugPrint('Transfer worker closed listener: $stopped');
      }
    } finally {
      FlutterForegroundTask.sendDataToMain('dataSyncTimeout');
    }
  }
}

void _onTransferEvent(Object event) {
  if (event == 'transferReady' && _webToken != null) FlutterForegroundTask.sendDataToTask(_webToken!);
  final timer = _watch;
  if (event == 'dataSyncTimeout' && timer != null && timer.isActive) _checkService(timer);
}

// The system can stop dataSync without delivering the background isolate's final message.
Timer? _watch;

void _checkService(Timer timer) {
  unawaited(_transfers.expire(() async {
    if (await FlutterForegroundTask.isRunningService) return true;
    debugPrint('Transfer service stopped');
    timer.cancel();
    return false;
  }));
}

final _transfers = Transfers((text) async {
  final running = await FlutterForegroundTask.isRunningService;
  ServiceRequestResult result;
  if (text == null) {
    _watch?.cancel();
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
        // Use the manifest flag. The plugin override also stops on Activity.onPause (HOME).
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
  if (text != null && _watch?.isActive != true) {
    _watch = Timer.periodic(const Duration(seconds: 4), _checkService);
  }
});
