import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dialog_toolbar.dart';

class VerificationPanel extends StatefulWidget {
  const VerificationPanel({super.key});

  @override
  State<VerificationPanel> createState() => _VerificationState();
}

class _VerificationState extends State<VerificationPanel> {
  static const _channel = MethodChannel('funread/verification');
  final _code = TextEditingController();
  Map? _config;
  Uint8List? _image;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'dismissPicker' && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    });
    _load();
  }

  Future<void> _submit() async {
    if (_submitted) return;
    _submitted = true;
    await _channel.invokeMethod<void>('submit', _code.text);
  }

  Future<void> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (!mounted) return;
    setState(() => _config = config);
    final image = await _channel.invokeMethod<Uint8List>('image');
    if (mounted) setState(() => _image = image);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final accent = Color(config['accent']);
    final String label = config['labels']['code'];
    return Material(color: Color(config['background']), child: Column(children: [
      DialogToolbar(data: config['toolbar'], channel: _channel, onAction: _submit),
      Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(label: label, image: true, button: true, child: InkWell(
          onTap: () => _channel.invokeMethod('preview'),
          child: SizedBox(height: 100, child: _image == null ? null : Image.memory(_image!, fit: BoxFit.contain)),
        )),
        Padding(padding: const EdgeInsets.fromLTRB(6, 11, 6, 3), child: TextField(
          controller: _code, cursorColor: accent, maxLines: null,
          style: TextStyle(fontSize: 18, color: Color(config['text'])),
          decoration: InputDecoration(labelText: label, labelStyle: TextStyle(color: Color(config['secondary'])),
            floatingLabelStyle: TextStyle(color: accent),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 2))),
        )),
      ]))),
    ]));
  }
}
