import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeState();
}

class _WelcomeState extends State<WelcomeScreen> {
  static const _channel = MethodChannel('funread/welcome');
  static const _logo = AssetImage('android/app/src/main/res/drawable/image_funread.png');
  Map? _config;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _load().whenComplete(binding.allowFirstFrame);
  }

  Future<void> _load() async {
    final config = await _channel.invokeMapMethod('config');
    if (!mounted || config == null) return;
    if (config['showIcon'] == true) await precacheImage(_logo, context);
    if (mounted) setState(() => _config = config);
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final showText = config['showText'] == true;
    final accent = Color(config['accent']);
    final labels = config['labels'];
    final showIcon = config['showIcon'] == true;
    final scale = MediaQuery.textScalerOf(context);
    Widget vertical(String text, double size) => SizedBox(
      width: scale.scale(size) * 1.2,
      child: Text(text, style: TextStyle(fontSize: size, height: 1.18, color: accent)),
    );
    return Material(type: MaterialType.transparency, child: SafeArea(
      top: false, left: false, right: false,
      child: LayoutBuilder(builder: (context, bounds) => Column(children: [
        Expanded(child: Align(alignment: const Alignment(0, -.2), child: showText
          ? FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  decoration: BoxDecoration(border: Border(left: BorderSide(color: accent, width: 6))),
                  padding: const EdgeInsets.only(left: 6),
                  child: vertical(labels['title'], 49),
                ),
                Padding(padding: const EdgeInsets.only(left: 6, top: 60), child: vertical('书香随行', 16)),
              ]))
          : null)),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: bounds.maxHeight * (showText ? .65 : 1)),
          child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(dimension: 96, child: !showIcon ? null :
              Image(image: _logo, fit: BoxFit.contain, semanticLabel: labels['welcome'])),
            const SizedBox(height: 28),
            Visibility(
              visible: showText, maintainSize: true, maintainState: true, maintainAnimation: true,
              child: Text('farfarfun · FunRead', style: TextStyle(color: accent, fontSize: 14, height: 1.2)),
            ),
            const SizedBox(height: 32),
          ])),
        ),
      ])),
    ));
  }
}
