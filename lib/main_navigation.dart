import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  static const _channel = MethodChannel('funread/navigation');
  Map? _config;
  Map? _state;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'update') setState(() => _state = call.arguments);
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        _state ??= config['state'];
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return _error == null ? const SizedBox.shrink() : Material(
        child: IconButton(onPressed: _load, tooltip: _error, icon: const Icon(Icons.refresh)));
    }
    final state = _state!;
    final accent = Color(config['accent']);
    final eInk = config['eInk'] == true;
    Widget item(int id) {
      final active = id == state['selected'];
      final count = id == 0 ? state['pending'] as int : 0;
      final icon = config[active ? 'active' : 'icons'][id];
      return Expanded(child: Semantics(
        button: true, selected: active, label: config['labels']['$id'],
        child: InkWell(
          splashFactory: eInk ? NoSplash.splashFactory : null,
          highlightColor: eInk ? Colors.transparent : null,
          onTap: () => _channel.invokeMethod<void>('select', id),
          child: Center(child: Badge(
            isLabelVisible: count > 0, backgroundColor: accent, textColor: Colors.white,
            label: Text('$count'),
            child: ImageIcon(MemoryImage(icon), size: 24,
              color: active ? accent : Color(config['inactive'])),
          )),
        ),
      ));
    }
    return Material(
      color: eInk ? Colors.white : Color(config['bar']),
      child: Column(children: [
        if (eInk) Divider(height: 1, thickness: 1, color: Color(config['divider'])),
        Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final id in state['pages']) item(id)])),
      ]),
    );
  }
}
