import 'package:flutter/material.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({
    super.key,
    required this.pages,
    required this.tabs,
    required this.controller,
    required this.home,
    required this.accent,
    required this.inFolder,
    required this.up,
    required this.loading,
  });
  final List<Widget> pages;
  final List<BottomNavigationBarItem> tabs;
  final PageController controller;
  final Color accent;
  final VoidCallback home, up;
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
          PageView(
            controller: widget.controller,
            onPageChanged: (i) => setState(() => selected = i),
            children: widget.pages,
          ),
          if (widget.loading) const SafeArea(child: LinearProgressIndicator()),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: selected,
        selectedItemColor: widget.accent,
        onTap: (i) {
          if (i == 0 && selected == 0) widget.home();
          widget.controller.jumpToPage(i);
        },
        items: widget.tabs,
      ),
    ),
  );
}
