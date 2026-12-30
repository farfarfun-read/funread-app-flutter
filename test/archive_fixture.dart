import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';

// Linux lacks Android's archive reader. Keep the real import transaction and shelf.
class ArchiveLibrary extends Fake implements Library {
  ArchiveLibrary(this.db);
  final Library db;
  List<String> files = ['山海.txt', '旧子夜.txt', '子夜.txt'];

  @override
  int get localBookImportSort => 0;
  @override
  Future<List<Map>> books() => db.books();
  @override
  Future<Map?> book(String url) => db.book(url);
  @override
  Future<List> unpack(String url) async {
    final archive = File(url);
    expect(await archive.readAsString(), '本地压缩包');
    final entries = await Directory('${archive.parent.path}/entries').create();
    for (final (index, name) in files.indexed) {
      await File('${entries.path}/$index.txt').writeAsString('第一章\n$name 的正文');
    }
    return [for (final (index, name) in files.indexed) ['$index.txt', name]];
  }

  @override
  Future<String> importLocal(String url, String filename, {
    int? pages, Map? previous, String? charset, String? archiveName, int? remoteRevision, Map<int, String> groups = const {},
    Map? webFile,
  }) => db.importLocal(url, filename, archiveName: archiveName, groups: groups, charset: charset,
      previous: previous, remoteRevision: remoteRevision, pages: pages, webFile: webFile);
}

Future<void> waitForPicker(WidgetTester tester, String text) async {
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
    if (find.text(text).evaluate().isNotEmpty && find.byType(LinearProgressIndicator).evaluate().isEmpty) return;
  }
  fail('未等到 $text，当前 ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}');
}
