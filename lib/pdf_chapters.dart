// Android groups ten page images under one PDF chapter. Keep the physical
// page rows in the library so older Flutter progress and bookmarks still work.
class PdfChapters {
  const PdfChapters(this.pageCount, {this.showTitle = true});

  final int pageCount;
  final bool showTitle;
  static const pagesPerChapter = 10;

  static bool isPdf(Map book) => book['origin'] == 'loc_book' &&
      (book['bookUrl'] as String? ?? '').toLowerCase().endsWith('.pdf');

  int get count => (pageCount + pagesPerChapter - 1) ~/ pagesPerChapter;
  String title(int chapter) => '分段_$chapter';
  int chapterOf(int page) => page ~/ pagesPerChapter;

  // TextChapterLayout writes a placeholder and a newline for each image.
  // The first page starts at the title, before the optional heading.
  int headingLength(int chapter) => showTitle ? title(chapter).length + 1 : 0;

  int positionOf(int page) {
    final offset = page % pagesPerChapter;
    return offset == 0 ? 0 : headingLength(chapterOf(page)) + 2 * offset;
  }

  int pageOf(int chapter, int position) {
    if (chapter < 0 || chapter >= count || position < 0) throw const FormatException('PDF 分段或进度无效');
    final heading = headingLength(chapter);
    final offset = position > heading ? (position - heading) ~/ 2 : 0;
    final page = chapter * pagesPerChapter + offset;
    if (offset >= pagesPerChapter || page >= pageCount) throw const FormatException('PDF 进度超出分段范围');
    return page;
  }

  List<Map> directory(List<Map> pages) {
    if (pages.length != pageCount) throw const FormatException('PDF 页数已变更');
    return [
      for (var i = 0; i < count; i++)
        {...Map<String, dynamic>.from(pages[i * pagesPerChapter]), 'index': i, 'url': 'pdf_$i', 'title': title(i)}
          ..remove('rawTitle')..remove('convertedTitle'),
    ];
  }

  List<String> images(int chapter) {
    final start = pageOf(chapter, 0);
    return [
      for (var i = start; i < start + pagesPerChapter && i < pageCount; i++) '$i',
    ];
  }

  String content(int chapter) => images(chapter).map((i) => '<img src="$i" >').join('\n');

  Map<String, dynamic> bookmark(Map row) {
    final int page = row['chapterIndex'];
    return {
      ...Map<String, dynamic>.from(row),
      'chapterName': title(chapterOf(page)),
      'chapterIndex': chapterOf(page),
      'chapterPos': positionOf(page),
    };
  }

  Map book(Map row) {
    final int page = row['durChapterIndex'];
    return {
      ...row,
      'totalChapterNum': count,
      'latestChapterTitle': count == 0 ? null : title(count - 1),
      'durChapterTitle': title(chapterOf(page)),
      'durChapterIndex': chapterOf(page),
      'durChapterPos': positionOf(page),
    };
  }
}
