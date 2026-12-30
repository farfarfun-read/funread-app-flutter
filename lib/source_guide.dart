import 'package:flutter/services.dart';

enum SourceGuide {
  ruleHelp,
  jsHelp,
  regexHelp;

  Future<String> load() => rootBundle.loadString('android/app/src/main/assets/web/help/md/$name.md');
}
