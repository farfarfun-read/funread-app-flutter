import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dialog_toolbar.dart';

class ConfirmationPanel extends StatefulWidget {
  const ConfirmationPanel(this.channel, {super.key});

  final String channel;

  @override
  State<ConfirmationPanel> createState() => _ConfirmationState();
}

class _ConfirmationState extends State<ConfirmationPanel> {
  late final _channel = MethodChannel('funread/${widget.channel}');
  final _message = GlobalKey();
  final _actions = GlobalKey();
  late final _config = _channel.invokeMapMethod('config');
  int _height = 0;
  bool _answered = false;
  bool? _deleteFile;

  @override
  void initState() {
    super.initState();
    if (widget.channel == 'openUrl') {
      _channel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'dismissPicker' && Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      });
    }
  }

  @override
  void dispose() {
    if (widget.channel == 'openUrl') _channel.setMethodCallHandler(null);
    super.dispose();
  }

  void _answer(String action) {
    if (_answered) return;
    _answered = true;
    _channel.invokeMethod(action, action == 'ok' ? _deleteFile : null);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      _deleteFile ??= config['deleteFile'];
      final link = widget.channel == 'openUrl';
      final toolbar = config['toolbar'];
      final alert = widget.channel == 'readerPrompt';
      MediaQuery.sizeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _answered) return;
        final height = (_message.currentContext!.size!.height + _actions.currentContext!.size!.height +
            (toolbar == null ? 0 : kToolbarHeight)).ceil();
        if (height != _height) {
          _height = height;
          _channel.invokeMethod('height', height);
        }
      });
      return _content(config, _answer, alert: alert, link: link, channel: _channel,
        messageKey: _message, actionsKey: _actions, deleteFile: _deleteFile,
        onFileChanged: (value) => setState(() => _deleteFile = value));
    },
  );
}

Future<bool?> showReaderPrompt(BuildContext context, MethodChannel channel, Map data, String name) async {
  final ink = data['ink'] == true;
  final config = data[name] as Map;
  channel.invokeMethod<void>('opened');
  try {
    return await showDialog<bool>(
      context: context,
      barrierColor: ink ? Colors.transparent : const Color(0x99000000),
      animationStyle: ink ? AnimationStyle.noAnimation : null,
      builder: (context) => Center(child: FractionallySizedBox(widthFactor: .95,
        child: Material(
          borderRadius: BorderRadius.circular(12), clipBehavior: Clip.antiAlias,
          elevation: ink ? 0 : 24,
          child: _content(config, (action) {
            if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, action == 'ok');
          }, alert: true),
        ),
      )),
    );
  } finally {
    channel.invokeMethod<void>('closed');
  }
}

Widget _content(Map config, ValueChanged<String> answer, {
  required bool alert, bool link = false, MethodChannel? channel, Key? messageKey, Key? actionsKey,
  bool? deleteFile, ValueChanged<bool?>? onFileChanged,
}) {
  final cloud = alert && config['cloud'] == true;
  final toolbar = config['toolbar'];
  return Material(color: Color(config['background']), child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (toolbar != null) DialogToolbar(data: toolbar, channel: channel!),
      Flexible(child: SingleChildScrollView(child: Container(
        key: messageKey,
        constraints: alert ? const BoxConstraints(minHeight: 102) : null,
        padding: alert ? EdgeInsets.fromLTRB(24, 20, 24, cloud ? 1 : 4) : const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (config['labels']['title'] != null) Padding(padding: EdgeInsets.only(bottom: alert ? 10 : 12),
            child: Text(config['labels']['title'], style: TextStyle(
              fontSize: 20, height: alert ? 1.3 : null, letterSpacing: alert ? 0 : null,
              fontWeight: FontWeight.w500, color: Color(config['text'])))),
          Text(config['message'], style: TextStyle(fontSize: 16, color: Color(config['text']),
            height: cloud ? 19 / 16 : (alert ? 1.25 : (link ? 22 / 16 : null)), letterSpacing: link || alert ? 0 : null)),
          if (deleteFile != null) CheckboxListTile(
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            activeColor: Color(config['accent']), value: deleteFile,
            title: Text(config['fileLabel'], style: TextStyle(color: Color(config['text']))),
            onChanged: onFileChanged,
          ),
        ]),
      ))),
      Padding(
        key: actionsKey,
        padding: alert ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4) : EdgeInsets.zero,
        child: Wrap(alignment: WrapAlignment.end, children: [
          for (final action in [if (config['labels']['cancel'] != null) 'cancel', 'ok'])
            Semantics(button: true, child: InkWell(onTap: () => answer(action), child: Container(
              constraints: alert ? const BoxConstraints(minWidth: 64, minHeight: 48) : null,
              padding: alert ? const EdgeInsets.all(8) : const EdgeInsets.all(16),
              child: Center(widthFactor: 1, heightFactor: 1, child: Text(config['labels'][action],
                style: TextStyle(fontSize: 14, color: Color(config['accent']),
                  fontWeight: alert ? FontWeight.w500 : null,
                  height: link ? 19 / 14 : null, letterSpacing: link ? 0 : null))),
            ))),
        ]),
      ),
    ],
  ));
}
