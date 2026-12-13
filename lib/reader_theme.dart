import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ReaderTheme extends StatelessWidget {
  const ReaderTheme({super.key, required this.config, required this.child});

  final Map config;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = Color(config['background']);
    final primary = Color(config['primary']);
    final navigation = Color(config['navigation'] ?? config['background']);
    final dark = ThemeData.estimateBrightnessForColor(primary) == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: navigation,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness:
            ThemeData.estimateBrightnessForColor(navigation) == Brightness.dark
                ? Brightness.light : Brightness.dark,
      ),
      child: Theme(
        data: ThemeData(
          brightness: ThemeData.estimateBrightnessForColor(background),
          primaryColor: primary,
          useMaterial3: false,
          appBarTheme: AppBarThemeData(
            backgroundColor: primary,
            foregroundColor: dark ? Colors.white : Colors.black87,
            toolbarHeight: kToolbarHeight,
            shadowColor: const Color(0x44000000),
            elevation: (config['elevation'] as num?)?.toDouble(),
            iconTheme: IconThemeData(color: dark ? Colors.white70 : Colors.black54),
          ),
        ),
        child: child,
      ),
    );
  }
}
