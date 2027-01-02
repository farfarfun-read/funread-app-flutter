import 'package:flutter/material.dart';

import 'reader_theme.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({
    super.key,
    required this.pages,
    required this.tabs,
    required this.controller,
    required this.reselect,
    required this.accent,
    this.background,
    this.wallpaper,
    required this.inFolder,
    required this.up,
    required this.loading,
  });
  final List<Widget> pages;
  final List<BottomNavigationBarItem> tabs;
  final PageController controller;
  final Color accent;
  final Color? background;
  final Widget? wallpaper;
  final ValueChanged<int> reselect;
  final VoidCallback up;
  final bool inFolder, loading;

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  late int selected = widget.controller.initialPage;

  @override
  void didUpdateWidget(MainNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs.length == widget.tabs.length) return;
    final label = oldWidget.tabs[selected].label;
    final index = widget.tabs.indexWhere((tab) => tab.label == label);
    selected = index < 0 ? 0 : index;
    final target = selected;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.controller.hasClients) widget.controller.jumpToPage(target);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: selected == 0 && !widget.inFolder,
    onPopInvokedWithResult: (popped, _) {
      if (popped) return;
      if (selected != 0) {
        widget.controller.jumpToPage(0);
      } else if (widget.inFolder) {
        widget.up();
      }
    },
    child: Scaffold(
      body: Stack(
        children: [
          if (widget.wallpaper != null) widget.wallpaper!,
          PageView(
            controller: widget.controller,
            onPageChanged: (i) => setState(() => selected = i),
            children: widget.pages,
          ),
          if (widget.loading) const SafeArea(child: LinearProgressIndicator()),
        ],
      ),
      bottomNavigationBar: Material(
        color: widget.background,
        child: SafeArea(top: false, child: SizedBox(height: 50, child: Row(children: [
          for (final (index, tab) in widget.tabs.indexed)
            Expanded(child: Semantics(
              selected: index == selected, button: true, label: tab.label,
              child: InkResponse(
                onTap: index == selected ? null : () => widget.controller.jumpToPage(index),
                onDoubleTap: index == selected ? () => widget.reselect(index) : null,
                child: Center(child: readerPixelAlign(IconTheme(
                  data: IconThemeData(size: 24, color: index == selected ? widget.accent
                      : (widget.background ?? Theme.of(context).canvasColor).computeLuminance() >= .5
                          ? Colors.black54 : Colors.white70),
                  child: index == selected ? tab.activeIcon : tab.icon,
                ))),
              ),
            )),
        ]))),
      ),
    ),
  );
}
