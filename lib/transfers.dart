import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'api.dart' show stopWebListeners;
import 'diagnostics.dart';
import 'transfer_locks.dart';

class TransferAction {
  TransferAction(this.title, this.cancelLabel, this.cancel, {this.open});

  // A delayed PendingIntent from an old notification must never stop a new job.
  static int _next = 0;
  final String id = '${DateTime.now().microsecondsSinceEpoch}-${_next++}';
  final String title, cancelLabel;
  final void Function() cancel;
  final void Function()? open;
}

class Transfers {
  Transfers(this.notify, {this.onChange, this.running});
  final Future<void> Function(String?, TransferAction?) notify;
  final Future<bool> Function()? running;
  final void Function(Map<String, String>)? onChange;
  final _tasks = <Object, ({String label, void Function()? timeout, String? webToken, bool wakeLock, TransferAction? action})>{};
  Future<void> _pending = Future.value();
  TransferAction? _starting;

  TransferAction? get _action => _starting ?? _tasks.values.map((t) => t.action).nonNulls.firstOrNull;

  void dispatch(String id, {required bool cancel}) {
    final action = _action;
    if (action == null || id != action.id) return;
    if (cancel) {
      action.cancel();
    } else {
      action.open?.call();
    }
  }

  Map<String, String> get serviceState {
    final web = _tasks.values.where((t) => t.webToken != null).firstOrNull;
    final locks = web?.wakeLock == true ? TransferLock.cpuAndWifi :
        _tasks.values.any((t) => t.webToken == null) ? TransferLock.cpu : TransferLock.none;
    return {'token': web?.webToken ?? '', 'locks': locks.name, if (_action case final action?) 'action': action.id};
  }

  void _expired() {
    final expired = _tasks.values.toList();
    _tasks.clear();
    for (final task in expired) {
      task.timeout?.call();
    }
  }

  Future<void> expire(Future<bool> Function() running) {
    final result = _pending.then((_) async {
      if (_tasks.isEmpty || await running()) return;
      _expired();
    });
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> set(Object owner, String? label, {void Function()? onTimeout, String? webToken, bool wakeLock = false,
      TransferAction? action, bool update = false}) {
    final result = _pending.then((_) async {
      if ((label == null || update) && !_tasks.containsKey(owner)) return;
      // A queued progress update can arrive before the watchdog detects a
      // system timeout. It must not start a replacement foreground service.
      if (update && running != null && !await running!()) {
        _expired();
        return;
      }
      final next = {..._tasks};
      if (label == null) {
        next.remove(owner);
      } else {
        next[owner] = (label: label, timeout: onTimeout, webToken: webToken, wakeLock: wakeLock, action: action);
      }
      try {
        _starting = next.values.map((t) => t.action).nonNulls.firstOrNull;
        await notify(next.isEmpty ? null : next.values.map((task) => task.label).toSet().join('、'), _starting);
        if (label != null) _tasks[owner] = next[owner]!;
      } finally {
        _starting = null;
        if (label == null) _tasks.remove(owner);
        if (label == null || _tasks.isNotEmpty) onChange?.call(serviceState);
      }
    });
    _pending = result.catchError((Object _) {});
    return result;
  }
}

Transfers? get backgroundTransfers => Platform.isAndroid ? _transfers : null;

Future<void> setTransfer(Object owner, String? label, {void Function()? onTimeout, String? webToken, bool wakeLock = false}) =>
    Platform.isAndroid ? _transfers.set(owner, label, onTimeout: onTimeout, webToken: webToken, wakeLock: wakeLock)
        : Future.value();

@pragma('vm:entry-point')
void _transferTask() => FlutterForegroundTask.setTaskHandler(_TransferHandler());

class _TransferHandler extends TaskHandler {
  String _token = '';
  String? _action;
  final _locks = TransferLocks();

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    FlutterForegroundTask.sendDataToMain('transferReady');
  }

  @override
  void onReceiveData(Object data) {
    if (data case {'token': final String token, 'locks': final String mode}) {
      _token = token;
      _action = data['action'] as String?;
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
  void onNotificationButtonPressed(String id) => FlutterForegroundTask.sendDataToMain({'cancelTransfer': id});

  @override
  void onNotificationPressed() {
    if (_action case final id?) FlutterForegroundTask.sendDataToMain({'openTransfer': id});
  }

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
  if (event case {'cancelTransfer': final String id}) _transfers.dispatch(id, cancel: true);
  if (event case {'openTransfer': final String id}) _transfers.dispatch(id, cancel: false);
  if (event == 'transferReady') FlutterForegroundTask.sendDataToTask(_transfers.serviceState);
  if (event == 'transferLockFailure') diagnostics.record('后台传输唤醒锁', const FormatException(), StackTrace.current);
  final timer = _watch;
  if (event == 'dataSyncTimeout' && timer != null && timer.isActive) _checkService(timer);
}

// The system can stop dataSync without delivering the background isolate's final message.
Timer? _watch;

Future<bool> _serviceRunning() async {
  if (await FlutterForegroundTask.isRunningService) return true;
  _watch?.cancel();
  return false;
}

void _checkService(Timer timer) {
  if (timer.isActive) unawaited(_transfers.expire(_serviceRunning));
}

final _transfers = Transfers((text, action) async {
  final running = await FlutterForegroundTask.isRunningService;
  final title = action?.title ?? '趣读 · 传输中';
  final buttons = [if (action != null) NotificationButton(id: action.id, text: action.cancelLabel)];
  ServiceRequestResult result;
  if (text == null) {
    _watch?.cancel();
    if (!running) return;
    result = await FlutterForegroundTask.stopService();
  } else if (running) {
    result = await FlutterForegroundTask.updateService(
      notificationTitle: title, notificationText: text, notificationButtons: buttons,
    );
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
      notificationTitle: title,
      notificationText: text,
      notificationButtons: buttons,
    );
  }
  if (result is ServiceRequestFailure) throw result.error;
  if (text != null && _watch?.isActive != true) {
    _watch = Timer.periodic(const Duration(seconds: 4), _checkService);
  }
}, onChange: FlutterForegroundTask.sendDataToTask, running: _serviceRunning);
