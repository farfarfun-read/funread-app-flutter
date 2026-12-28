import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/private_files.dart';

void main() {
  test('private browser rejects links, stale indices and unconfirmed removal', () async {
    final tmp = await Directory.systemTemp.createTemp();
    addTearDown(() => tmp.delete(recursive: true));
    final root = Directory(await tmp.resolveSymbolicLinks());
    final dir = await Directory('${root.path}/files').create();
    final file = await File('${dir.path}/book.txt').writeAsString('abc');
    await Link('${root.path}/outside').create(root.parent.path);
    var accepted = false;
    final shared = <String>[];
    final files = PrivateFiles(root, (f) async { shared.add(f.path); }, (_) async => accepted);
    final listing = await files.action('load', {});
    expect(listing!['items'], [{'name': 'files', 'icon': 'folder'}]);
    await files.action('open', {'revision': 1, 'index': 0});
    final args = {'revision': 2, 'index': 1};
    await files.action('open', args);
    expect(shared, [file.path]);
    await files.action('delete', args);
    expect(await file.exists(), isTrue);
    accepted = true;
    await files.action('delete', args);
    expect(await file.exists(), isFalse);
    await expectLater(files.action('delete', args), throwsStateError);
    final top = await files.action('path', {'revision': 3, 'index': 0});
    expect(top!['path'], isEmpty);
  });
}
