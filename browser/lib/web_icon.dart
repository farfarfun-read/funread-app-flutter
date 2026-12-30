import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// build-browser.sh reads the code points here and packages the original SVGs.
abstract final class WebIcons {
  // The packaged HTML includes the original paths for native browser labels.
  // Unpackaged Flutter builds can still use the corresponding font glyph.
  static web.Element? template(IconData icon) => web.document.getElementById('web-icon-${icon.codePoint}');


  static const github = IconData(0xf000, fontFamily: 'WebIcons');
  static const moon = IconData(0xf001, fontFamily: 'WebIcons');
  static const sunny = IconData(0xf002, fontFamily: 'WebIcons');
  static const search = IconData(0xf003, fontFamily: 'WebIcons');
  static const arrowDown = IconData(0xf004, fontFamily: 'WebIcons');
  static const upload = IconData(0xf005, fontFamily: 'WebIcons');
  static const download = IconData(0xf006, fontFamily: 'WebIcons');
  static const dArrowRight = IconData(0xf007, fontFamily: 'WebIcons');
  static const dArrowLeft = IconData(0xf008, fontFamily: 'WebIcons');
  static const delete = IconData(0xf009, fontFamily: 'WebIcons');
  static const refreshLeft = IconData(0xf00a, fontFamily: 'WebIcons');
  static const deleteFilled = IconData(0xf00b, fontFamily: 'WebIcons');
  static const videoPlay = IconData(0xf00c, fontFamily: 'WebIcons');
  static const check = IconData(0xf00d, fontFamily: 'WebIcons');
  static const setting = IconData(0xf00e, fontFamily: 'WebIcons');
  static const circleCheckFilled = IconData(0xf00f, fontFamily: 'WebIcons');
  static const edit = IconData(0xf010, fontFamily: 'WebIcons');
  static const folder = IconData(0xf011, fontFamily: 'WebIcons');
  static const link = IconData(0xf012, fontFamily: 'WebIcons');
  static const loading = IconData(0xf013, fontFamily: 'WebIcons');
  static const close = IconData(0xf014, fontFamily: 'WebIcons');
  static const infoFilled = IconData(0xf015, fontFamily: 'WebIcons');
  static const successFilled = IconData(0xf016, fontFamily: 'WebIcons');
  static const warningFilled = IconData(0xf017, fontFamily: 'WebIcons');
  static const circleCloseFilled = IconData(0xf018, fontFamily: 'WebIcons');
  static const minus = IconData(0xf019, fontFamily: 'WebIcons');
  static const plus = IconData(0xf01a, fontFamily: 'WebIcons');
}
