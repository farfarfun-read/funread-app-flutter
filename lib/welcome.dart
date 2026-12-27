import 'package:flutter/material.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.title,
    required this.accent,
    this.showText = true,
    this.showIcon = true,
  });

  static const _logo = AssetImage('assets/image_funread.png');
  final String title;
  final Color accent;
  final bool showText, showIcon;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    Widget vertical(String text, double size) => SizedBox(
      width: scale.scale(size) * 1.2,
      child: Text(
        text,
        style: TextStyle(fontSize: size, height: 1.18, color: accent),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, bounds) => Column(
            children: [
              Expanded(
                child: Align(
                  alignment: const Alignment(0, -.2),
                  child: showText
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  border: Border(left: BorderSide(color: accent, width: 6)),
                                ),
                                padding: const EdgeInsets.only(left: 6),
                                child: vertical(title, 49),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(left: 6, top: 60),
                                child: vertical('书香随行', 16),
                              ),
                            ],
                          ),
                        )
                      : null,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bounds.maxHeight * (showText ? .65 : 1)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 96,
                        child: !showIcon ? null : Image(image: _logo, fit: BoxFit.contain, semanticLabel: title),
                      ),
                      const SizedBox(height: 28),
                      Visibility(
                        visible: showText,
                        maintainSize: true,
                        maintainState: true,
                        maintainAnimation: true,
                        child: Text(
                          'farfarfun · FunRead',
                          style: TextStyle(color: accent, fontSize: 14, height: 1.2),
                        ),
                      ),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
