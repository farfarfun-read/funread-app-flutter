// Release-mode emulator entry point. The normal app never imports this file.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:funread_app_flutter/main.dart' as app;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const certificate = String.fromEnvironment('DAV_REPLAY_CERT');
  if (!kReleaseMode || !Platform.isAndroid || certificate.isEmpty) {
    throw StateError('Missing isolated Android WebDAV fixture');
  }
  SecurityContext.defaultContext.setTrustedCertificatesBytes(base64Decode(certificate));
  const storage = FlutterSecureStorage();
  if (!await storage.containsKey(key: 'funread.webdav')) {
    await storage.write(key: 'funread.webdav', value: jsonEncode([
      'https://10.0.2.2:18763/', 'reader', 'fixture', true, '', 'emulator', true, false, false,
    ]));
  }
  app.main();
}
