import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  void _answer(String action) {
    if (_answered) return;
    _answered = true;
    _channel.invokeMethod(action);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      final link = widget.channel == 'openUrl';
      MediaQuery.sizeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _answered) return;
        final height = (_message.currentContext!.size!.height + _actions.currentContext!.size!.height).ceil();
        if (height != _height) {
          _height = height;
          _channel.invokeMethod('height', height);
        }
      });
      return Material(color: Color(config['background']), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: SingleChildScrollView(child: Padding(
            key: _message, padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (config['labels']['title'] != null) Padding(padding: const EdgeInsets.only(bottom: 12),
                child: Text(config['labels']['title'], style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w500, color: Color(config['text'])))),
              Text(config['message'], style: TextStyle(fontSize: 16, color: Color(config['text']),
                height: link ? 22 / 16 : null, letterSpacing: link ? 0 : null)),
            ]),
          ))),
          Wrap(key: _actions, alignment: WrapAlignment.end, children: [
            for (final action in ['cancel', 'ok'])
              Semantics(button: true, child: InkWell(onTap: () => _answer(action), child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(config['labels'][action], style: TextStyle(fontSize: 14, color: Color(config['accent']),
                  height: link ? 19 / 14 : null, letterSpacing: link ? 0 : null)),
              ))),
          ]),
        ],
      ));
    },
  );
}
