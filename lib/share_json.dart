import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

Future<void> shareJson(String name, Uint8List bytes, String title) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'application/json')],
    fileNameOverrides: [name], title: title,
  ));
}
