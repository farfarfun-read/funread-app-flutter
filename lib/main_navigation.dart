import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'my.dart';
import 'shelf.dart';
import 'sources.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  static const _channel = MethodChannel('funread/navigation');
  Map? _config;
  PageController? _controller;
  List<int> _pages = const [];
  int _selected = 0;
  int _pending = 0;
  bool _dragging = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'update') setState(() => _update(call.arguments));
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final config = (await _channel.invokeMapMethod('config'))!;
      if (!mounted) return;
      setState(() {
        _config = config;
        if (_pages.isEmpty) _update(config['state']);
        _error = null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    }
  }

  void _update(Map state) {
    final pages = List<int>.from(state['pages']);
    final selected = state['selected'] as int;
    _pending = state['pending'];
    // Badge updates must not interrupt a drag or reselect the visible tab.
    if (_selected == selected && listEquals(_pages, pages)) return;
    _dragging = false;
    if (_selected != selected && _controller?.hasClients == true) {
      FocusScope.of(context).unfocus();
    }
    _selected = selected;
    _pages = pages;
    final controller = _controller;
    final target = pages.indexOf(selected);
    if (controller == null || !controller.hasClients) {
      controller?.dispose();
      _controller = PageController(initialPage: target, keepPage: false);
      return;
    }
    if (controller.page == target) return;
    // Use the updated bounds after a tab is hidden or restored. Coalesce
    // consecutive host changes and never jump back on a swipe acknowledgement.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients || pages != _pages) return;
      if (controller.page != target) controller.jumpToPage(target);
    });
  }

  bool _scroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics is! PageMetrics) return false;
    if ((notification is ScrollStartNotification && notification.dragDetails != null) ||
        (notification is ScrollUpdateNotification && notification.dragDetails != null)) {
      _dragging = true;
    }
    if (_dragging && notification is ScrollEndNotification) {
      _dragging = false;
      final index = (notification.metrics as PageMetrics).page?.round();
      if (index != null && index >= 0 && index < _pages.length && _pages[index] != _selected) {
        _channel.invokeMethod<void>('swipe', _pages[index]);
      }
    }
    return false;
  }

  void _leaveShelf() {
    if (_selected == 0 && _pages.length > 1) _channel.invokeMethod<void>('swipe', _pages[1]);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return _error == null ? const SizedBox.shrink() : Material(
        child: IconButton(onPressed: _load, tooltip: _error, icon: const Icon(Icons.refresh)));
    }
    final pages = _pages;
    final accent = Color(config['accent']);
    final eInk = config['eInk'] == true;
    Widget item(int id) {
      final active = id == _selected;
      final count = id == 0 ? _pending : 0;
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
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: PageView.builder(
          controller: _controller,
          itemCount: pages.length,
          findChildIndexCallback: (key) {
            final index = pages.indexOf((key as ValueKey<int>).value);
            return index < 0 ? null : index;
          },
          itemBuilder: (_, index) => switch (pages[index]) {
            0 => ShelfScreen(key: const ValueKey(0), onNextPage: _leaveShelf),
            1 => const SourcesScreen(key: ValueKey(1), explore: true),
            2 => const SourcesScreen(key: ValueKey(2), explore: false),
            3 => const MyScreen(key: ValueKey(3)),
            _ => throw StateError('Unknown home page ${pages[index]}'),
          },
        ),
      ),
      bottomNavigationBar: Material(
        color: eInk ? Colors.white : Color(config['bar']),
        elevation: (config['elevation'] as num?)?.toDouble() ?? 0,
        child: SafeArea(top: false, child: SizedBox(
          height: kBottomNavigationBarHeight,
          child: Column(children: [
            if (eInk) Divider(height: 1, thickness: 1, color: Color(config['divider'])),
            Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final id in pages) item(id)])),
          ]),
        )),
      ),
    );
  }
}
