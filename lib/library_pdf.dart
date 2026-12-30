import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'app_labels.dart';
import 'package:pdfx/pdfx.dart';

import 'api.dart';
import 'library_contents.dart';
import 'library_offline.dart' show privateBookFile;

class LibraryPdf extends StatefulWidget {
  const LibraryPdf({super.key, required this.db, required this.book, this.chapter});
  final Library db;
  final Map book;
  final int? chapter;
  @override
  State<LibraryPdf> createState() => _LibraryPdfState();
}

class _LibraryPdfState extends State<LibraryPdf> {
  late final PdfControllerPinch _controller;
  List<Map> _pages = const [];
  late int _page = widget.chapter ?? widget.book['durChapterIndex'];
  Future<void> _saving = Future.value();

  @override
  void initState() {
    super.initState();
    _controller = PdfControllerPinch(
      document: _open(),
      initialPage: _page + 1,
    )..addListener(_pageChanged);
  }

  Future<PdfDocument> _open() async {
    final db = widget.db, book = widget.book;
    final String url = book['bookUrl'];
    final file = await privateBookFile(Directory(db.directoryPath), url);
    if (file == null) throw const FormatException('文件不在本地书库中');
    final document = await PdfDocument.openFile(file.path);
    try {
      var rows = await db.directory(url);
      final latest = book['latestChapterTime'] as int? ?? 0;
      if (rows.length != document.pagesCount || (await file.lastModified()).millisecondsSinceEpoch > latest) {
        await db.refreshPdf(book, rows.firstOrNull, document.pagesCount);
        rows = await db.directory(url);
      }
      if (_page < 0 || _page >= rows.length) throw const FormatException('PDF 进度超出页数');
      if (!mounted) throw const FormatException('阅读器已关闭');
      setState(() => _pages = rows);
      if (widget.chapter != null) _save(_page);
      return document;
    } catch (_) {
      await document.close();
      rethrow;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_pageChanged);
    _controller.dispose();
    super.dispose();
  }

  void _report(Object error) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
  }

  void _pageChanged() {
    // pdfx 2.11.1 emits onPageChanged before recalculating visible areas for this transform.
    scheduleMicrotask(() {
      if (!mounted || _controller.pagesCount == null) return;
      final index = _controller.page - 1;
      if (index == _page) return;
      setState(() => _page = index);
      _save(index);
    });
  }

  void _save(int index) {
    final time = DateTime.now().millisecondsSinceEpoch;
    final db = widget.db, book = widget.book, row = _pages[index];
    _saving = _saving
        .then((_) => db.progress(book, row, 0, time))
        .catchError(_report);
  }

  Future<void> _action(bool mark) async {
    try {
      final pages = _pages;
      if (pages.isEmpty) return;
      if (mark) {
        await widget.db.bookmark(pages[_page], 0, pages[_page]['title'], '');
        _report('已添加书签');
      } else {
        final value = await chooseChapter(context, widget.db, widget.book, pages, _page);
        if (mounted && value != null) _controller.jumpToPage(value.$1);
      }
    } catch (error) {
      _report(error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.book['name']),
      actions: [
        IconButton(onPressed: () => _action(true), icon: const Icon(Icons.bookmark_add_outlined), tooltip: context.label('bookmark_add', '添加书签')),
        IconButton(onPressed: () => _action(false), icon: const Icon(Icons.list), tooltip: context.label('chapter_list', '目录')),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: PdfViewPinch(
              controller: _controller,
              onDocumentError: _report,
            ),
          ),
          Text('${_page + 1} / ${_pages.isEmpty ? widget.book['totalChapterNum'] : _pages.length}'),
        ],
      ),
    ),
  );
}
