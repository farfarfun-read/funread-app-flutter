import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('funread/aloudConfig');

class AloudConfigPanel extends StatefulWidget {
  const AloudConfigPanel({super.key});

  @override
  State<AloudConfigPanel> createState() => _AloudConfigState();
}

class _AloudConfigState extends State<AloudConfigPanel> {
  final _content = GlobalKey();
  Map? _config;
  int _height = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await _load();
    });
    _load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _channel.invokeMapMethod('config');
      if (!mounted) return;
      setState(() {
        _config = config;
        _error = null;
      });
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _activate(Map item) async {
    try {
      final String key = item['key'];
      if (item['value'] == null) {
        await _channel.invokeMethod(key);
      } else {
        await _channel.invokeMethod('set', {'key': key, 'value': !item['value']});
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Material(child: Center(child: TextButton(onPressed: _load, child: Text(_error!))));
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final items = (config['items'] as List).cast<Map>();
    final ignoreFocus = items.firstWhere((row) => row['key'] == 'ignoreAudioFocus')['value'] == true;
    final accent = Color(config['accent']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _content.currentContext?.size?.height.ceil();
      if (height != null && _height != height) {
        _height = height;
        _channel.invokeMethod('height', height);
      }
    });
    Widget preference(Map item) {
      final enabled = item['key'] != 'pauseReadAloudWhilePhoneCalls' || ignoreFocus;
      final bool? value = item['value'];
      return MergeSemantics(child: InkWell(
        onTap: enabled ? () => _activate(item) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['title'], maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, height: 22 / 16, color: Color(config['text']))),
                const SizedBox(height: 3),
                Text(item['summary'], style: TextStyle(fontSize: 13, color: Color(config['summary']))),
              ],
            )),
            if (value != null) ...[
              const SizedBox(width: 8),
              SizedBox(width: 48, child: Switch(value: value, activeThumbColor: accent,
                activeTrackColor: accent.withValues(alpha: .5),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: enabled ? (_) => _activate(item) : null)),
            ],
          ]),
        ),
      ));
    }
    final background = Color(config['background']);
    return Theme(
      data: ThemeData(useMaterial3: false, brightness: ThemeData.estimateBrightnessForColor(background)),
      child: Material(color: background, child: SingleChildScrollView(
        child: Column(key: _content, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(config['labels']['title'], style: TextStyle(
              color: accent, fontSize: 13, height: 16 / 13, fontWeight: FontWeight.w500))),
          for (final item in items) preference(item),
        ]),
      )),
    );
  }
}
