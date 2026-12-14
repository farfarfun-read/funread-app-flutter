import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/pageKeys');

class PageKeysPanel extends StatefulWidget {
  const PageKeysPanel({super.key});

  @override
  State<PageKeysPanel> createState() => _PageKeysPanelState();
}

class _PageKeysPanelState extends State<PageKeysPanel> {
  final _content = GlobalKey();
  final _prev = TextEditingController();
  final _next = TextEditingController();
  TextEditingController? _editing;
  Map? _config;
  bool _failed = false;
  int _height = 0;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      final field = _editing;
      if (call.method != 'key' || field == null) return;
      final old = field.text;
      final separator = old.isEmpty || old.endsWith(',') ? '' : ',';
      final value = '$old$separator${call.arguments}';
      field.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      _prev.text = config['prev'];
      _next.text = config['next'];
      setState(() {
        _config = config;
        _failed = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _prev.dispose();
    _next.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return Material(child: Center(child: IconButton(onPressed: _load, icon: const Icon(Icons.refresh))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final labels = config['labels'];
    final fg = Color(config['text']);
    final accent = Color(config['accent']);
    final secondary = Color(config['secondary']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && height != _height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    Widget field(String key, TextEditingController controller) => Focus(
      onFocusChange: (focused) {
        if (!mounted || (!focused && _editing != controller)) return;
        _editing = focused ? controller : null;
        _channel.invokeMethod('editing', focused);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TextField(
          controller: controller,
          style: TextStyle(color: fg, fontSize: 18, letterSpacing: 0),
          cursorColor: accent,
          decoration: InputDecoration(
            isDense: true, contentPadding: const EdgeInsets.only(top: 6, bottom: 4),
            labelText: labels[key],
            labelStyle: TextStyle(color: accent, letterSpacing: 0),
            floatingLabelStyle: TextStyle(fontSize: 16, color: accent, letterSpacing: 0),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
          ),
        ),
      ),
    );
    Widget button(String key, VoidCallback action) => Expanded(child: TextButton(
      onPressed: action,
      style: TextButton.styleFrom(
        foregroundColor: fg, backgroundColor: Color(config['button']),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, height: 1.35, letterSpacing: 0),
        padding: const EdgeInsets.symmetric(vertical: 5),
        minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Text(labels[key]),
    ));
    return Material(
      color: Color(config['background']),
      child: SingleChildScrollView(child: Padding(
        key: _content,
        padding: const EdgeInsets.all(21),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(labels['title'], style: TextStyle(color: Color(config['titleColor']),
            fontSize: 18, letterSpacing: 0, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          field('prev', _prev),
          const SizedBox(height: 13),
          field('next', _next),
          const SizedBox(height: 22),
          Text(labels['help'], style: TextStyle(color: secondary, fontSize: 14, letterSpacing: 0, height: 1.15)),
          const SizedBox(height: 10),
          Row(children: [
            button('reset', () {
              _prev.clear();
              _next.clear();
            }),
            const SizedBox(width: 3),
            button('ok', () => _channel.invokeMethod('save', {'prev': _prev.text, 'next': _next.text})),
          ]),
        ]),
      )),
    );
  }
}
