import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_labels.dart';
import 'diagnostics.dart';
import 'library_home.dart';
import 'library_backup.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  diagnostics.install();
  runApp(const FunRead());
}

class FunRead extends StatefulWidget {
  const FunRead({super.key});

  @override
  State<FunRead> createState() => _FunReadState();
}

class _FunReadState extends State<FunRead> {
  Locale? _locale;
  Map<String, dynamic> _labels = {};

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: _locale,
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: appLanguages.values,
    builder: (_, child) => AppLabels(labels: _labels, child: child!),
    home: LibraryHome(onLanguage: (locale, labels) => setState(() {
      _locale = locale;
      _labels = labels;
    })),
  );
}
