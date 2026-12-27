import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'library_home.dart';
import 'library_backup.dart';

void main() => runApp(const FunRead());

class FunRead extends StatefulWidget {
  const FunRead({super.key});

  @override
  State<FunRead> createState() => _FunReadState();
}

class _FunReadState extends State<FunRead> {
  Locale? _locale;

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: _locale,
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: appLanguages.values,
    home: LibraryHome(onLanguage: (locale) => setState(() => _locale = locale)),
  );
}
