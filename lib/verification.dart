import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'app_labels.dart';

class VerificationPanel extends StatefulWidget {
  const VerificationPanel({super.key, required this.origin, required this.image});
  final String origin;
  final Uint8List image;

  @override
  State<VerificationPanel> createState() => _VerificationState();
}

class _VerificationState extends State<VerificationPanel> {
  final _code = TextEditingController();
  bool _submitted = false;

  void _submit() {
    if (_submitted || _code.text.trim().isEmpty) return;
    _submitted = true;
    Navigator.pop(context, _code.text);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = context.label('verification_code', '验证码');
    final image = Image.memory(widget.image, fit: BoxFit.contain, cacheWidth: 800,
        semanticLabel: label, errorBuilder: (_, _, _) => const Text('验证码图片无效'));
    return AlertDialog(
      scrollable: true,
      title: Text(context.label('input_verification_code', '输入验证码')),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.origin),
          const Text('仅输入下图所示的图片验证码，请勿输入密码、短信或其他安全码。'),
          InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (preview) => Dialog(child: InteractiveViewer(child: image)),
            ),
            child: SizedBox(height: 100, child: image),
          ),
          TextField(
            controller: _code,
            maxLength: 64,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: label),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.label('dialog_cancel', '取消'))),
        TextButton(onPressed: _submit, child: Text(context.label('dialog_confirm', '确定'))),
      ],
    );
  }
}
