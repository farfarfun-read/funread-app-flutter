import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'records.dart';

void main() => runApp(const FunRead());

class FunRead extends StatelessWidget {
  const FunRead({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: [
      Locale('en'),
      Locale('zh'),
      Locale('ja'),
      Locale('es'),
      Locale('vi'),
      Locale('pt'),
    ],
    home: RecordsScreen(),
  );
}
