import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:web/web.dart' as web;

import 'catalog.dart';
import 'notice.dart';
import 'reading_settings.dart';
import 'service.dart';
import 'system_text.dart';

class Chapter extends StatefulWidget {
  const Chapter({super.key, required this.onLeaving});
  final ValueChanged<Future<void>> onLeaving;
  @override
  State<Chapter> createState() => _ChapterState();
}

class _ChapterState extends State<Chapter> with NoticeOverlay {
  static final images = RegExp(r'''<img[^>]*src=['"]([^'"]*(?:['"][^>]+\})?)['"][^>]*>''');
  static final single = RegExp(r'^\s*<img[^>]*src[^>]+>$');
  static final asciiSpace = RegExp(r'[ \t\r\f]+');
  static final blankParagraph = RegExp(r'^[ \t\r\f]*$');
  final session = web.window.sessionStorage;
  final scroll = ScrollController(keepScrollOffset: false);
  // Moving the reader between mobile and desktop parents must not recreate its scroll position.
  final scrollKey = GlobalKey();
  final lines = <({int chapter, int end, GlobalKey key, String? text})>[];
  final pdfChapters = <int>{};
  final pendingPages = <GlobalKey>{};
  final decodedImages = <(GlobalKey, int), String>{};
  final imageOffsets = <(String?, double, double), double>{};
  Size? viewport;
  ({GlobalKey key, double top})? paragraphAnchor;

  bool placingPage = false;
  bool legacyPdfTitleHidden = false;
  bool resizingPdf = false;
  int? failedChapter;
  int failedIndex = 0, failedPosition = 0;
  bool appending = false, jumping = false;
  int lastSync = 0;
  List<Json> chapters = [];
  String? error;
  int index = 0, pos = 0, generation = 0;
  bool loading = true;
  String get name => session.getItem('bookName') ?? '';
  String get url => Uri.encodeComponent(session.getItem('bookUrl') ?? '');
  String get title => chapters.isEmpty ? '' : chapters[index]['title'] ?? '';
  late final JSFunction visibility, keyboard;

  @override
  void initState() {
    super.initState();
    visibility = ((web.Event _) {
      if (web.document.hidden) {
        flushSettings();
        save();
      }
    }).toJS;
    web.document.addEventListener('visibilitychange', visibility);
    keyboard = ((web.KeyboardEvent event) {
      if (loading || jumping || error != null || ModalRoute.of(context)?.isCurrent != true) return;
      final key = event.key;
      if (!const ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].contains(key)) return;
      event.preventDefault();
      if (event.type == 'keydown') return;
      if (key == 'ArrowUp' || key == 'ArrowDown') {
        page(key == 'ArrowUp' ? -1 : 1);
      } else {
        turn(key == 'ArrowLeft' ? -1 : 1);
      }
    }).toJS;
    web.window.addEventListener('keydown', keyboard);
    web.window.addEventListener('keyup', keyboard);
    scroll.addListener(onScroll);
    if (name.trim().isEmpty || (session.getItem('bookUrl') ?? '').trim().isEmpty ||
        session.getItem('bookAuthor') == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        notify('书籍信息为空，即将自动返回书架页面...', warning: true);
        Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) returnToShelf();
        });
      });
      return;
    }
    load(int.tryParse(session.getItem('chapterIndex') ?? '') ?? 0,
      position: int.tryParse(session.getItem('chapterPos') ?? '') ?? 0);
  }

  void returnToShelf() {
    if (ModalRoute.of(context)?.isFirst == true) {
      Navigator.pushReplacementNamed(context, '/');
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> refreshCatalog(int chapter, int id) async {
    try {
      final updated = await service.fetchCatalog(url);
      if (!mounted || id != generation || updated.isEmpty) return;
      if (updated.length != chapters.length) notify('书籍$name: 章节目录已更新', info: true);
      // A replacement chapter at the same position must not relabel already displayed text.
      if (chapter >= updated.length || updated[chapter]['url'] != chapters[chapter]['url'] ||
          updated[chapter]['index'] != chapters[chapter]['index']) return;
      setState(() => chapters = updated);
      checkBottom();
    } catch (e) {
      if (mounted && id == generation) notify('$e');
    }
  }

  @override
  void dispose() {
    flushSettings();
    web.document.removeEventListener('visibilitychange', visibility);
    web.window.removeEventListener('keydown', keyboard);
    web.window.removeEventListener('keyup', keyboard);
    scroll.dispose();
    super.dispose();
  }

  // PDF sections contain numeric image paths, including on older services
  // which did not expose the Android title length. Ordinary pictures keep
  // their paragraph offsets even if their source happens to be a number.
  static final pdfImage = RegExp(r'''^\s*<img\s+src=["']\d+["']\s*/?>\s*$''');
  int? pdfHeading(Json row) {
    final explicit = row['pdfHeadingLength'];
    if (explicit is int && explicit >= 0) return explicit;
    final index = row['index'];
    if (row['url'] != 'pdf_$index' || row['title'] != '分段_$index') return null;
    return (row['title'] as String).length + 1;
  }

  (int, List<String>)? pdfSection(Json row, String content, int position) {
    final heading = pdfHeading(row);
    if (heading == null) return null;
    final pages = content.trim().split(RegExp(r'\n+'));
    if (!pages.every(pdfImage.hasMatch)) return null;
    if (row['pdfHeadingLength'] == null) {
      // v1.3.1 omits the title mode. Only infer a hidden title if the saved
      // position is a valid page start without a title and cannot be one with it.
      if (position > 0 && position.isEven && position ~/ 2 < pages.length &&
          (heading.isOdd || position < heading + 2)) legacyPdfTitleHidden = true;
      if (legacyPdfTitleHidden) return (0, pages);
    }
    return (heading, pages);
  }

  int get currentPdfPage => lines.indexWhere((line) =>
    line.chapter == index && line.text != null && line.end == pos);

  Future<void> showPdfPage(int i, {int duration = 0}) async {
    if (!mounted || loading || !scroll.hasClients || jumping || i < 0 || i >= lines.length) return;
    final box = lines[i].key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final view = scroll.position;
    final top = view.pixels + box.localToGlobal(Offset.zero).dy;
    final target = i == 1 ? 0.0 : top + (box.size.height - view.viewportDimension) / 2;
    final offset = target.clamp(0.0, view.maxScrollExtent).toDouble();
    final id = generation;
    // Several landscape pages can fit in one viewport. A keyboard step still
    // selects one page even if both targets clamp to the same scroll offset.
    placingPage = true;
    try {
      await jump(offset, duration: duration);
    } finally {
      placingPage = false;
    }
    if (!mounted || id != generation || !scroll.hasClients) return;
    if ((scroll.offset - offset).abs() > .5) {
      onScroll();
    } else {
      recordLine(i);
      checkBottom();
    }
  }

  // Until decoding finishes, the leading pages do not yet have their final
  // heights. Reposition after layout without recording intermediate offsets.
  void pdfPageReady(GlobalKey key) {
    if (!pendingPages.remove(key) || pendingPages.isNotEmpty) return;
    final id = generation;
    final reposition = resizingPdf || lines.last.chapter == index;
    resizingPdf = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || id != generation || !scroll.hasClients) return;
      if (reposition && pdfChapters.contains(index)) showPdfPage(currentPdfPage);
      checkBottom();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final layoutChanged = viewport != null && (viewport!.width < 776) != (size.width < 776);
    if (layoutChanged) catalogQuery = null;
    if (viewport != size && pdfChapters.contains(index)) {
      final page = currentPdfPage, id = generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (id == generation) showPdfPage(page);
      });
    } else if (layoutChanged && paragraphAnchor != null) {
      final id = generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && id == generation) restoreParagraph();
      });
    }
    viewport = size;
  }

  // Like browser scroll anchoring, keep the paragraph at its current screen
  // offset when an earlier picture finishes decoding or the text reflows.
  double? anchoredOffset() {
    final anchor = paragraphAnchor;
    final box = anchor?.key.currentContext?.findRenderObject();
    if (anchor == null || box is! RenderBox || !box.hasSize) return null;
    return RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset - anchor.top;
  }

  void restoreParagraph() {
    if (!scroll.hasClients || placingPage || jumping) return;
    final offset = anchoredOffset();
    if (offset == null) return;
    // A short chapter can still grow as its illustrations load. Do not
    // overwrite its saved position with an earlier, temporary paragraph.
    final target = offset.clamp(0.0, scroll.position.maxScrollExtent).toDouble();
    if (target == scroll.offset) return;
    placingPage = target != offset;
    try {
      scroll.jumpTo(target);
    } finally {
      placingPage = false;
    }
  }

  Future<void> load(int chapter, {int position = 0, bool append = false, bool sync = false}) async {
    final id = ++generation;
    if (append) {
      if (failedChapter == chapter) dismissNotice();
      setState(() => appending = true);
      if (failedChapter == null && lines.last.chapter == index) save();
    } else {
      if (failedChapter != null) dismissNotice();
      setState(() {
        loading = true;
        appending = false;
        error = null;
      });
    }
    try {
      if (chapters.isEmpty) {
        await service.loadSettings();
        if (!mounted || id != generation) return;
        final cached = service.cachedCatalog(url);
        // A phone-side title setting changes the meaning of a saved PDF
        // position. Read its current heading before interpreting the offset.
        if (chapter >= 0 && chapter < cached.length && pdfHeading(cached[chapter]) == null) {
          chapters = cached;
          unawaited(refreshCatalog(chapter, id));
        } else {
          chapters = await service.fetchCatalog(url);
          if (!mounted || id != generation) return;
        }
      }
      if (chapter < 0 || chapter >= chapters.length) throw const FormatException('未找到章节');
      final row = chapters[chapter]['index'] as int;
      String? text;
      String? failure;
      try {
        text = await service.request('getBookContent?url=$url&index=$row') as String;
      } catch (e) {
        failure = '获取章节内容失败！${e.toString().replaceFirst('Exception: ', '')}';
      }
      if (!mounted || id != generation) return;
      if (append && failedChapter == chapter) {
        // Replace the failed preload in place without losing the preceding text and anchor.
        lines.removeWhere((line) => line.chapter == chapter);
      }
      failedChapter = failure == null ? null : chapter;
      if (!append) {
        lines.clear();
        paragraphAnchor = null;
        pendingPages.clear();
        decodedImages.clear();
        resizingPdf = false;
        pdfChapters.clear();
        index = chapter;
        pos = math.max(0, position);
      }
      lines.add((chapter: chapter, end: 0, key: GlobalKey(), text: null));
      if (failure != null) {
        // Keep the catalog and page controls available without saving the error as reading progress.
        lines.add((chapter: chapter, end: 0, key: GlobalKey(), text: failure));
        notify(failure);
      } else {
        if (pdfSection(chapters[chapter], text!, position) case (final heading, final pages)) {
          pdfChapters.add(chapter);
          // A page starts after the title and two UTF-16 units for every
          // preceding picture (one placeholder and one newline). Ignore indent.
          for (final (page, image) in pages.indexed) {
            final key = GlobalKey();
            pendingPages.add(key);
            final start = page == 0 ? 0 : heading + page * 2;
            lines.add((chapter: chapter, end: start, key: key, text: image.trim()));
          }
          if (!append) {
            final page = math.max(0, (pos - heading) ~/ 2);
            pos = page < pages.length ? lines[page + 1].end : 0;
          }
        } else {
          var offset = -1;
          for (final paragraph in text.split(RegExp(r'\n+'))) {
            offset += paragraph.replaceAll(images, ' ').length + 1;
            lines.add((chapter: chapter, end: offset, key: GlobalKey(),
              text: blankParagraph.hasMatch(paragraph) ? '' : paragraph));
          }
          if (!append && pos > offset) pos = 0;
        }
      }
      setState(() {
        loading = false;
        appending = false;
      });
      if (!append && failure == null) {
        persist();
        if (sync) save();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || id != generation || !scroll.hasClients) return;
        // Short chapters may still leave no scrollbar after the first preload.
        if (append) {
          checkBottom();
          return;
        }
        if (pdfChapters.contains(chapter)) {
          showPdfPage(currentPdfPage);
          checkBottom();
          return;
        }
        final target = lines.indexWhere((line) => line.end >= pos);
        if (target > 0) {
          paragraphAnchor = (key: lines[target].key, top: 0);
          restoreParagraph();
        } else {
          scroll.jumpTo(0);
        }
        checkBottom();
      });
    } catch (e) {
      if (!mounted || id != generation) return;
      if (append) {
        setState(() => appending = false);
        notify('获取章节内容失败！$e');
      } else {
        setState(() {
          failedIndex = chapter;
          failedPosition = position;
          chapters = [];
          lines.clear();
          index = 0;
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  void turn(int step) {
    final target = index + step;
    if (target < 0 || target >= chapters.length) {
      notify(step < 0 ? '本章是第一章' : '本章是最后一章');
      return;
    }
    notify(step < 0 ? '上一章' : '下一章', info: true);
    load(target, sync: true);
  }

  void page(int step) {
    if (!scroll.hasClients) return;
    if (pdfChapters.contains(index)) {
      var next = currentPdfPage + step;
      while (next >= 0 && next < lines.length && lines[next].text == null) {
        next += step;
      }
      if (next >= 0 && next < lines.length && pdfChapters.contains(lines[next].chapter)) {
        showPdfPage(next, duration: service.config['jumpDuration'] as int);
        return;
      }
    }
    final view = scroll.position;
    final height = viewport?.height ?? view.viewportDimension;
    final target = (view.pixels + step * (height - 100))
        .clamp(0.0, view.maxScrollExtent).toDouble();
    if (target == view.pixels) {
      notify(step < 0 ? '已到达页面顶部' : '已到达页面底部', warning: true);
      return;
    }
    jump(target, duration: service.config['jumpDuration'] as int);
  }

  Future<void> jump(double target, {int duration = 1000}) async {
    if (jumping || !scroll.hasClients) return;
    if (duration <= 0) {
      scroll.jumpTo(target);
    } else {
      jumping = true;
      try {
        await scroll.animateTo(target, duration: Duration(milliseconds: duration), curve: Curves.easeInOutQuad);
      } finally {
        jumping = false;
      }
    }
  }

  void checkBottom() {
    if (loading || appending || pendingPages.isNotEmpty || failedChapter != null || !scroll.hasClients || lines.isEmpty ||
        service.config['infiniteLoading'] != true) return;
    final next = lines.last.chapter + 1;
    if (next < chapters.length && scroll.position.extentAfter <= scroll.position.viewportDimension * .2 + 64) {
      load(next, append: true);
    }
  }

  void persist() {
    if (failedChapter == index) return;
    selectBook({
      'name': name, 'author': session.getItem('bookAuthor'), 'bookUrl': session.getItem('bookUrl'),
      'isSeachBook': session.getItem('isSeachBook') == 'true', 'chapterIndex': index, 'chapterPos': pos,
    });
  }

  void onScroll() {
    if (loading || placingPage || error != null || !scroll.hasClients) return;
    // Text progress follows the first 24 pixels. A PDF page may be shorter
    // than the viewport, so track the page at its center instead.
    final pdf = pdfChapters.contains(index);
    final marker = pdf ? scroll.position.viewportDimension / 2 : 24.0;
    var low = 0, high = lines.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final box = lines[mid].key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      if (box.localToGlobal(Offset.zero).dy <= marker) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (pdf) {
      if (scroll.offset == 0) {
        low = 1;
      } else if (scroll.position.extentAfter == 0) {
        low = lines.length;
      }
    }
    if (!pdf && low > 0 && scroll.offset != 0) {
      final key = lines[low - 1].key;
      final box = key.currentContext!.findRenderObject()!;
      final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset - scroll.offset;
      paragraphAnchor = (key: key, top: top);
    } else {
      paragraphAnchor = null;
    }
    if (low > 0 || scroll.offset == 0) recordLine(low > 0 ? low - 1 : 0);
    checkBottom();
  }

  void recordLine(int i) {
    final line = lines[i];
    if (failedChapter == line.chapter || (index == line.chapter && pos == line.end)) return;
    if (index != line.chapter) setState(() => index = line.chapter);
    pos = line.end;
    persist();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - lastSync >= 60000) {
      lastSync = now;
      save();
    }
  }

  void save() {
    if (loading || error != null || title.isEmpty || index == failedChapter) return;
    web.window.navigator.sendBeacon(service.base.resolve('saveBookProgress').toString(), jsonEncode({
      'name': name, 'author': session.getItem('bookAuthor'), 'durChapterIndex': index,
      'durChapterTitle': title, 'durChapterPos': pos, 'durChapterTime': DateTime.now().millisecondsSinceEpoch,
    }).toJS);
  }

  Widget paragraph(String line, TextStyle style, double width, GlobalKey paragraphKey, {required bool pdf}) {
    final block = single.hasMatch(line);
    final spans = <InlineSpan>[];
    // Normal HTML whitespace collapses only in rendered text. Keep the original UTF-16
    // offsets for progress, the full-width Chinese indent and any spaces in image URLs.
    void appendText(int start, int end) {
      if (start == end) return;
      var text = line.substring(start, end).replaceAll(asciiSpace, ' ');
      if (start == 0 && text.startsWith(' ')) text = text.substring(1);
      if (end == line.length && text.endsWith(' ')) text = text.substring(0, text.length - 1);
      if (text.isNotEmpty) spans.add(TextSpan(text: text));
    }
    var offset = 0;
    for (final match in images.allMatches(line)) {
      appendText(offset, match.start);
      offset = match.end;
      final src = match[1]!.trim();
      if (src.isEmpty || RegExp(r'^(javascript:|vbscript:|data:(?!image/))', caseSensitive: false).hasMatch(src)) {
        continue;
      }
      final direct = RegExp(r'^(https?:|data:|blob:)').hasMatch(src) && !RegExp(r',\s*\{').hasMatch(src);
      String proxy(double size) => src.startsWith(service.base.toString()) ? src :
        service.base.resolve('image?path=${Uri.encodeComponent(src)}&url=$url&width=${size.round()}').toString();
      Widget picture(String path) => Image.network(path, fit: BoxFit.contain,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer, height: block ? null : style.fontSize,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, _) {
          final slot = (paragraphKey, match.start);
          if (frame != null) {
            decodedImages[slot] = path;
            if (pdf) pdfPageReady(paragraphKey);
          } else if (pdf) {
            if (pendingPages.add(paragraphKey)) resizingPdf = true;
            if (!decodedImages.containsKey(slot)) return SizedBox(height: MediaQuery.sizeOf(context).height * .85);
          }
          // HTML images receive their source at creation time. Retain the old
          // element until the replacement for the new width has decoded.
          return KeyedSubtree(key: ValueKey(decodedImages[slot]), child: child);
        },
        errorBuilder: (_, _, _) {
          if (path != proxy(width)) return picture(proxy(width));
          if (pdf) pdfPageReady(paragraphKey);
          return const Icon(Icons.broken_image_outlined);
        });
      final image = picture(direct ? src : proxy(block ? width : style.fontSize! * 2));
      if (block) {
        return Center(child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: image)));
      }
      final key = (style.fontFamily, style.fontSize!, style.height!);
      final shift = imageOffsets.putIfAbsent(key, () => inlineImageShift(
        service.config['font'], service.config['customFontName'], style));
      spans.add(WidgetSpan(alignment: PlaceholderAlignment.middle,
        child: Transform.translate(offset: Offset(0, shift), child: image)));
    }
    appendText(offset, line.length);
    if (spans.isEmpty) return const SizedBox.shrink();
    return readerText(TextSpan(children: spans), style, align: TextAlign.justify);
  }

  double cssPixels(double value) => (value * 64).floor() / 64;

  // CanvasKit rounds line boxes to whole pixels, while Chromium lays out CSS
  // line-height in 1/64 px. Reserve the fractional height for each wrapped
  // line so long chapters land on the same text after page turns.
  Widget readerText(TextSpan text, TextStyle style, {TextAlign? align}) {
    final line = style.fontSize! * style.height!;
    return Align(alignment: Alignment.topLeft, widthFactor: 1,
      heightFactor: cssPixels(line) / line.round(),
      child: Text.rich(text, textAlign: align, style: style, strutStyle:
        StrutStyle.fromTextStyle(style, forceStrutHeight: true, leading: 0)));
  }

  bool showTools = false, leaving = false;
  PointerDownEvent? press;
  bool get temporary => session.getItem('isSeachBook') == 'true';

  Future<void> leave() async {
    if (leaving) return;
    leaving = true;
    try {
      final keep = await showDialog<bool>(context: context, barrierDismissible: false,
        builder: (ctx) => AlertDialog(title: const Text('放入书架'),
          content: Text('是否将《$name》放入书架？'), actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('否')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认')),
          ]));
      if (keep == null || !mounted) return;
      if (!keep) {
        await service.request('deleteBook', {
          'name': name, 'author': session.getItem('bookAuthor'), 'bookUrl': session.getItem('bookUrl'),
          'chapterIndex': index, 'chapterPos': pos, 'isSeachBook': true,
        });
      }
      if (!mounted) return;
      session.removeItem('isSeachBook');
      if (keep) {
        persist();
        save();
        session.removeItem('isSeachBook');
      }
      returnToShelf();
    } catch (e) {
      if (mounted) notify('$e');
    } finally {
      leaving = false;
    }
  }

  // The desktop popover and phone drawer each keep their search until
  // switching layouts or leaving this book.
  String? catalogQuery;

  Future<void> catalog() async {
    final target = await showDialog<int>(context: context,
      barrierColor: MediaQuery.sizeOf(context).width < 776 ? const Color(0x80000000) : Colors.transparent,
      builder: (_) => Catalog(chapters: chapters, current: index,
        initialQuery: catalogQuery, onQuery: (value) => catalogQuery = value));
    catalogQuery ??= '';
    if (target != null && mounted) await load(target, sync: true);
  }

  Timer? pendingSave;

  void flushSettings() {
    if (pendingSave?.isActive != true) return;
    pendingSave!.cancel();
    saveSettings();
  }

  void settings() {
    showDialog<void>(context: context,
      barrierColor: MediaQuery.sizeOf(context).width < 776 ? const Color(0x80000000) : Colors.transparent,
      builder: (_) =>
      ReadingSettings(changed: () {
        if (!mounted) return;
        setState(() {});
        pendingSave?.cancel();
        pendingSave = Timer(const Duration(milliseconds: 500), saveSettings);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) checkBottom();
        });
      }));
  }

  Future<void> saveSettings() async {
    try {
      await service.request('saveReadConfig', service.config);
    } catch (e) {
      if (mounted) notify('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = service.config;
    final screen = MediaQuery.sizeOf(context).width;
    var width = (config['readWidth'] as num).toDouble();
    if (screen >= 776) {
      final excess = width + 136 - screen;
      width = math.max(640.0, width - (excess > 0 ? (excess / 80).ceil() * 80 : 0));
      config['readWidth'] = width.toInt();
    }
    final font = (config['fontSize'] as num).toDouble();
    final spacing = config['spacing'];
    final titleSize = (font * 1.35).roundToDouble();
    final paragraphGap = cssPixels(font * (spacing['paragraph'] as num));
    // Standalone pictures inherit the 18px content font. The margins of adjacent
    // paragraphs and pictures collapse to the larger value, including after a title.
    double margin(String text) => single.hasMatch(text) ? cssPixels(1.2 * 18) : paragraphGap;
    double gapAfter(int i) {
      final text = lines[i].text;
      if (text == '') return 0;
      var gap = text == null ? 1.75 * titleSize : margin(text);
      for (var j = i + 1; j < lines.length; j++) {
        final next = lines[j].text;
        if (next == null) break;
        gap = math.max(gap, margin(next));
        if (next.isNotEmpty) break;
      }
      return gap;
    }
    final family = switch (config['font']) {
      1 => 'Noto Serif CJK SC',
      2 => 'KaiTi',
      -1 => 'custom:${config['customFontName']}',
      _ => 'Roboto',
    };
    final fallbacks = [if (config['font'] == 2) 'Noto Serif CJK SC', 'Roboto', 'Emoji'];
    final theme = (config['theme'] as int).clamp(0, 6);
    final night = theme == 6;
    final mobile = screen < 776;
    final edge = BorderSide(color: night ? const Color(0xff303642) : Colors.black.withValues(alpha: .1));
    final seam = BorderSide(color: night ? edge.color : Colors.black.withValues(alpha: .19));
    final contentBorder = BorderSide(color: night ? const Color(0xff2b313d) : Colors.black.withValues(alpha: .08));
    BoxDecoration paper(String kind, List<int> colors) => BoxDecoration(
      color: Color(colors[theme]),
      border: kind == 'content' && !mobile ? Border.symmetric(vertical: contentBorder) : null,
      image: theme == 4 ? null : DecorationImage(
        image: AssetImage('textures/${kind}_$theme.png'),
        // CSS repeats the 50px paper under the border, starting at the padding edge.
        alignment: kind == 'content' && !mobile ? Alignment(-1 + 2 / (width + 2 - 50), -1) : Alignment.topLeft,
        fit: BoxFit.none, repeat: ImageRepeat.repeat, filterQuality: FilterQuality.none),
    );
    final background = paper('body', [0xffebe5d8, 0xffe8dec4, 0xffd8e7d6, 0xffd8e6ec, 0xffebcece, 0xffdcdde0, 0xff111318]);
    final color = Color(night ? 0xffc8cdd3 : 0xff23201c);
    final popup = popupPaper(theme);
    final content = Container(decoration: paper('content',
      [0xfff7f3e9, 0xfff3ebd5, 0xffe6f0e4, 0xffe5f0f5, 0xfff5e4e4, 0xffeaebee, 0xff17191f]),
      child: loading ? const LoadingIndicator('正在获取信息') : SingleChildScrollView(key: scrollKey, controller: scroll,
        physics: _ParagraphPhysics(anchoredOffset),
        // The mobile paper starts inside its one-pixel border. Its text still starts at y=64.
        padding: mobile ? const EdgeInsets.fromLTRB(20, 63, 20, 64) :
          const EdgeInsets.symmetric(horizontal: 65, vertical: 64),
        child: SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, line) in lines.indexed)
            if (line.text == null) Padding(key: line.key, padding: EdgeInsets.only(bottom: gapAfter(i)),
              child: readerText(TextSpan(text: chapters[line.chapter]['title']), TextStyle(height: 1.4,
                fontFamily: family, fontFamilyFallback: fallbacks,
                fontSize: titleSize, color: color, fontWeight: FontWeight.bold)))
            else if (failedChapter == line.chapter) Column(key: line.key, children: [
              Text(line.text!, style: TextStyle(color: color, fontSize: font)),
              TextButton(onPressed: appending ? null : () => load(line.chapter,
                  append: lines.first.chapter != line.chapter, position: index == line.chapter ? pos : 0, sync: true),
                child: const Text('重试加载章节')),
            ])
            else Padding(key: line.key, padding: EdgeInsets.only(bottom: gapAfter(i)),
              child: paragraph(line.text!, TextStyle(fontSize: font, color: color, fontFamily: family, fontFamilyFallback: fallbacks,
                leadingDistribution: TextLeadingDistribution.even,
                height: 1.0 + (spacing['line'] as num), letterSpacing: font * (spacing['letter'] as num)), width,
                line.key, pdf: pdfChapters.contains(line.chapter))),
        ]))));
    // Adjacent CSS buttons overlap their one-pixel edges.
    BoxDecoration toolEdges({bool last = false}) =>
      BoxDecoration(border: Border(left: edge, right: edge, bottom: last ? edge : seam));
    Widget glyph(int code) => readerGlyph(code, night ? color : const Color(0xff1f2329));
    Widget tool(String label, int icon, VoidCallback? action, {bool last = false}) => Container(
      width: mobile ? math.min(screen / 5, 78.0) : 60, height: mobile ? 63 : 61,
      foregroundDecoration: mobile ? null : toolEdges(last: last),
      child: InkWell(onTap: action, child: Padding(padding: const EdgeInsets.only(top: 13),
        child: Column(children: [
          glyph(icon), const SizedBox(height: 5),
          Text(label, style: TextStyle(fontSize: 12, color: Color(night ? 0xff9ca3af : 0xad000000))),
        ]))));
    final tools = Flex(direction: mobile ? Axis.horizontal : Axis.vertical,
      mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        tool('目录', 58905, loading ? null : catalog), tool('设置', 58971, loading ? null : settings),
        tool('书架', 58892, () => Navigator.maybePop(context)),
        tool('顶部', 58914, loading ? null : () => jump(0)),
        tool('底部', 58915, loading ? null : () => jump(scroll.position.maxScrollExtent), last: true),
      ]);
    final arrows = mobile ? Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (final step in [-1, 1]) TextButton(onPressed: loading ? null : () => turn(step),
          style: TextButton.styleFrom(minimumSize: const Size(92, 67), visualDensity: VisualDensity.standard,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          child: Row(spacing: 6, children: [
            if (step < 0) glyph(58920),
            Text(step < 0 ? '上一章' : '下一章', style: TextStyle(color: color)),
            if (step > 0) glyph(58913),
          ])),
      ])) : Column(mainAxisSize: MainAxisSize.min, children: [
        for (final step in [-1, 1]) Container(width: 44, height: 44, foregroundDecoration: toolEdges(last: step > 0),
          child: Semantics(label: step < 0 ? '上一章' : '下一章',
            child: IconButton(color: color, padding: const EdgeInsets.only(bottom: 2),
              onPressed: loading ? null : () => turn(step),
              icon: glyph(step < 0 ? 58920 : 58913)))),
      ]);
    Widget bar(Widget child, bool top) => IgnorePointer(ignoring: !showTools, child: AnimatedSlide(
      offset: showTools ? Offset.zero : Offset(0, top ? -1 : 1), duration: const Duration(milliseconds: 220),
      child: AnimatedOpacity(opacity: showTools ? 1 : 0, duration: const Duration(milliseconds: 220),
        child: DecoratedBox(decoration: BoxDecoration(boxShadow: [
          BoxShadow(color: const Color(0x1f000000), blurRadius: 9.53, offset: Offset(0, top ? 2 : -2)),
        ]), child: Material(type: MaterialType.transparency, child: Ink(decoration: popup, child: child))))));
    final direct = ModalRoute.of(context)?.isFirst == true;
    return PopScope(canPop: !temporary && !direct, onPopInvokedWithResult: (popped, _) {
      if (popped) {
        if (!leaving) save();
      } else if (temporary) {
        widget.onLeaving(leave());
      } else if (direct) {
        save();
        returnToShelf();
      }
    },
      child: Title(title: title.isEmpty ? name : '$name | $title', color: color,
        child: Scaffold(backgroundColor: background.color,
          body: error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(error!),
              TextButton(onPressed: () => load(failedIndex, position: failedPosition), child: const Text('重试加载目录')),
              TextButton(onPressed: () => Navigator.maybePop(context), child: const Text('书架')),
            ]))
          : mobile ? Stack(children: [
              Positioned.fill(child: Listener(behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => press = event,
                onPointerCancel: (_) => press = null,
                onPointerUp: (event) {
                  final start = press;
                  press = null;
                  if (start != null && start.pointer == event.pointer && (event.position - start.position).distance < 12 &&
                      event.timeStamp - start.timeStamp < const Duration(milliseconds: 500)) {
                    setState(() => showTools = !showTools);
                  }
                }, child: Container(decoration: BoxDecoration(border: Border.all(color: contentBorder.color)), child: content))),
              Positioned(left: 0, right: 0, top: 0, child: bar(tools, true)),
              Positioned(left: 0, right: 0, bottom: 0, child: bar(arrows, false)),
            ])
          : Stack(alignment: Alignment.center, children: [
            // The original outer paper starts one CSS pixel above the chapter border.
            Positioned.fill(top: -1, child: DecoratedBox(decoration: background)),
            Center(child: Material(type: MaterialType.transparency, child: SizedBox(
              width: width + 136, child: Stack(children: [
              Positioned.fill(left: 67, right: 67, child: content),
              Positioned(top: 0, right: width + 76, child: Ink(decoration: popup, child: tools)),
              Positioned(bottom: 0, left: width + 76, child: DecoratedBox(
                decoration: BoxDecoration(border: Border(top: edge)),
                child: Padding(padding: const EdgeInsets.only(top: 1), child: Ink(decoration: popup, child: arrows)))),
            ])))),
          ]),
        )));
  }
}

class _ParagraphPhysics extends ScrollPhysics {
  const _ParagraphPhysics(this.offset, {super.parent});

  final double? Function() offset;

  @override
  _ParagraphPhysics applyTo(ScrollPhysics? ancestor) => _ParagraphPhysics(offset, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({required ScrollMetrics oldPosition, required ScrollMetrics newPosition,
      required bool isScrolling, required double velocity}) {
    final target = offset();
    if (target != null) return target.clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
    return super.adjustPositionForNewDimensions(oldPosition: oldPosition, newPosition: newPosition,
      isScrolling: isScrolling, velocity: velocity);
  }
}
