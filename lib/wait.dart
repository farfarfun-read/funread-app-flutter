import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WaitPanel extends StatefulWidget {
  const WaitPanel({super.key});

  @override
  State<WaitPanel> createState() => _WaitPanelState();
}

class _WaitPanelState extends State<WaitPanel> {
  static const _channel = MethodChannel('funread/wait');
  late final _config = _channel.invokeMapMethod('config');
  final _content = GlobalKey();
  String? _message;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'message') setState(() => _message = call.arguments as String);
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _config,
    builder: (context, snapshot) {
      final config = snapshot.data;
      if (config == null) return const SizedBox.shrink();
      MediaQuery.sizeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _content.currentContext?.size?.height.ceil();
        if (height != null && height != _height) {
          _height = height;
          _channel.invokeMethod<void>('height', height);
        }
      });
      return Material(color: Color(config['background']), child: Center(
        child: SingleChildScrollView(child: Padding(
          key: _content,
          padding: const EdgeInsets.all(20),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (MediaQuery.disableAnimationsOf(context))
              Icon(Icons.refresh, size: 30, color: Color(config['accent']))
            else
              Padding(padding: const EdgeInsets.all(5), child: SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Color(config['accent'])))),
            Flexible(child: Padding(padding: const EdgeInsets.all(6),
              child: Text(_message ?? config['message'], textAlign: TextAlign.center,
                style: TextStyle(color: Color(config['text']), fontSize: 14, height: 22 / 14, letterSpacing: 0)))),
          ]),
        )),
      ));
    },
  );
}
