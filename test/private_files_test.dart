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
    final opened = <String>[];
    final files = PrivateFiles(root, (f) async { opened.add(f.path); }, (_) async => accepted);
    final listing = await files.action('load', {});
    expect(listing!['items'], [{'name': 'files', 'icon': 'folder'}]);
    await files.action('open', {'revision': 1, 'index': 0});
    final args = {'revision': 2, 'index': 1};
    await files.action('open', args);
    expect(opened, [file.path]);
    await files.action('delete', args);
    expect(await file.exists(), isTrue);
    accepted = true;
    await files.action('delete', args);
    expect(await file.exists(), isFalse);
    await expectLater(files.action('delete', args), throwsStateError);
    final top = await files.action('path', {'revision': 3, 'index': 0});
    expect(top!['path'], isEmpty);
    await expectLater(files.currentDirectory(3), throwsStateError);
    for (final name in ['.', '../abc', 'outside', 'files', '', 'a/b']) {
      await expectLater(files.action('create', {'revision': 4, 'name': name}), throwsException);
    }
    final updated = await files.action('create', {'revision': 4, 'name': '字体'});
    final index = (updated!['items'] as List).indexWhere((row) => row['name'] == '字体');
    await files.action('open', {'revision': 5, 'index': index});
    expect((await files.currentDirectory(6)).path, '${root.path}/字体');
  });
}
