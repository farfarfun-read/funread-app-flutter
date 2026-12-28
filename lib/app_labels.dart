import 'package:flutter/widgets.dart';

class AppLabels extends InheritedWidget {
  const AppLabels({super.key, required this.labels, required super.child});
  final Map<String, dynamic> labels;

  @override
  bool updateShouldNotify(AppLabels oldWidget) => labels != oldWidget.labels;
}

extension ReaderLabels on BuildContext {
  String label(String key, String fallback) =>
      dependOnInheritedWidgetOfExactType<AppLabels>()?.labels[key] ?? fallback;
}
