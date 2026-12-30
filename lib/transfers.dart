import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'api.dart' show stopWebListeners;
import 'diagnostics.dart';
import 'transfer_locks.dart';

class Transfers {
  Transfers(this.notify, {this.onChange});
  final Future<void> Function(String?) notify;
  final void Function(Map<String, String>)? onChange;
  final _tasks = <Object, ({String label, void Function()? timeout, String? webToken, bool wakeLock})>{};
  Future<void> _pending = Future.value();

  Map<String, String> get serviceState {
    final web = _tasks.values.where((t) => t.webToken != null).firstOrNull;
    final locks = web?.wakeLock == true ? TransferLock.cpuAndWifi :
        _tasks.values.any((t) => t.webToken == null) ? TransferLock.cpu : TransferLock.none;
    return {'token': web?.webToken ?? '', 'locks': locks.name};
  }

  Future<void> expire(Future<bool> Function() running) {
    final result = _pending.then((_) async {
      if (_tasks.isEmpty || await running()) return;
      final expired = _tasks.values.toList();
      _tasks.clear();
      for (final task in expired) {
        task.timeout?.call();
      }
    });
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> set(Object owner, String? label, {void Function()? onTimeout, String? webToken, bool wakeLock = false}) {
    final result = _pending.then((_) async {
      if (label == null && !_tasks.containsKey(owner)) return;
      final next = {..._tasks};
      if (label == null) {
        next.remove(owner);
      } else {
        next[owner] = (label: label, timeout: onTimeout, webToken: webToken, wakeLock: wakeLock);
      }
      try {
        await notify(next.isEmpty ? null : next.values.map((task) => task.label).toSet().join('、'));
        if (label != null) _tasks[owner] = next[owner]!;
      } finally {
        if (label == null) _tasks.remove(owner);
        if (label == null || _tasks.isNotEmpty) onChange?.call(serviceState);
      }
    });
    _pending = result.catchError((Object _) {});
    return result;
  }
}

Future<void> setTransfer(Object owner, String? label, {void Function()? onTimeout, String? webToken, bool wakeLock = false}) =>
    Platform.isAndroid ? _transfers.set(owner, label, onTimeout: onTimeout, webToken: webToken, wakeLock: wakeLock)
        : Future.value();

@pragma('vm:entry-point')
void _transferTask() => FlutterForegroundTask.setTaskHandler(_TransferHandler());

class _TransferHandler extends TaskHandler {
  String _token = '';
  final _locks = TransferLocks();

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    FlutterForegroundTask.sendDataToMain('transferReady');
  }

  @override
  void onReceiveData(Object data) {
    if (data case {'token': final String token, 'locks': final String mode}) {
      _token = token;
      try {
        _locks.set(TransferLock.values.byName(mode));
      } on FormatException {
        FlutterForegroundTask.sendDataToMain('transferLockFailure');
      }
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    try {
      _locks.set(TransferLock.none);
    } on FormatException {
      FlutterForegroundTask.sendDataToMain('transferLockFailure');
    }
    if (!isTimeout) return;
    try {
      // Android may freeze the UI isolate before it can dispatch the stop request.
      if (_token.isNotEmpty) stopWebListeners(_token);
    } finally {
      FlutterForegroundTask.sendDataToMain('dataSyncTimeout');
    }
  }
}

void _onTransferEvent(Object event) {
  if (event == 'transferReady') FlutterForegroundTask.sendDataToTask(_transfers.serviceState);
  if (event == 'transferLockFailure') diagnostics.record('后台传输唤醒锁', const FormatException(), StackTrace.current);
  final timer = _watch;
  if (event == 'dataSyncTimeout' && timer != null && timer.isActive) _checkService(timer);
}

// The system can stop dataSync without delivering the background isolate's final message.
Timer? _watch;

void _checkService(Timer timer) {
  unawaited(_transfers.expire(() async {
    if (await FlutterForegroundTask.isRunningService) return true;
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
        // The plugin only applies locks on start. The task owns them so adding
        // or removing a web session never restarts an active download.
        allowWakeLock: false,
        allowWifiLock: false,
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
}, onChange: FlutterForegroundTask.sendDataToTask);
