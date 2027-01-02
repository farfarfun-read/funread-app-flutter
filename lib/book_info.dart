import 'dart:ui' show ImageFilter, TileMode, VertexMode, Vertices;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart' show bookAuthor;
import 'reader_theme.dart';
import 'app_labels.dart';

Color bookSecondary(Map colors) => switch (colors['secondary']) {
  0xff737373 => const Color(0xa6000000),
  0xffbdbdbd => const Color(0xb3ffffff),
  _ => Color(colors['secondary'] ?? colors['summary']),
};

List<String> bookKinds(Map book) => [
  if ((book['wordCount'] ?? '').toString().trim().isNotEmpty) book['wordCount'].toString(),
  for (final tag in (book['kind'] ?? '').toString().split(RegExp('[,\n]')))
    if (tag.trim().isNotEmpty) tag.trim(),
];

class BookLabels extends StatelessWidget {
  const BookLabels(this.kinds, this.accent, {super.key});
  final List kinds;
  final Color accent;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
      for (final kind in kinds) Container(
        decoration: BoxDecoration(color: accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(kind, maxLines: 1, style: TextStyle(fontSize: 12, letterSpacing: 0,
          height: (kind as String).codeUnits.any((unit) => unit >= 0x2e80) ? 17 / 12 : 14 / 12, color: accent)),
      ),
    ]),
  );
}

class BookInfoScreen extends StatelessWidget {
  const BookInfoScreen({
    super.key, required this.book, required this.colors, required this.cover,
    required this.actions, required this.onAction, this.ink = false, this.backgroundCover, this.offlineAction,
  });

  final Map book, colors;
  final WidgetBuilder cover;
  final WidgetBuilder? backgroundCover;
  final List<String> actions;
  final String? offlineAction;
  final ValueChanged<String> onAction;
  final bool ink;
  Color color(String key) => Color(colors[key]);

  AppBar _toolbar(BuildContext context) {
    final edit = book['shelf'] == true;
    final share = !edit || MediaQuery.sizeOf(context).width >= 360;
    return AppBar(
      backgroundColor: Colors.transparent, elevation: 0, foregroundColor: Colors.white,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      iconTheme: const IconThemeData(color: Colors.white70),
      title: Text(context.label('book_info', '书籍信息'), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500, letterSpacing: 0)),
      actions: [
        if (edit) IconButton(
          tooltip: context.label('edit', '编辑'), onPressed: () => onAction('编辑书籍'),
          icon: const ImageIcon(AssetImage('assets/navigation/edit.png'), color: Colors.white),
        ),
        if (share) IconButton(
          tooltip: context.label('share', '分享'), onPressed: () => onAction('分享'),
          icon: const ImageIcon(AssetImage('assets/navigation/share.png'), size: 20, color: Colors.white),
        ),
        if (!share || actions.isNotEmpty) SizedBox(width: 40, child: readerMenuButton<String>(
          tooltip: context.label('more_options', '更多'),
          color: color('background'),
          onSelected: onAction,
          itemBuilder: (_) => [
            for (final key in [if (!share) '分享', ...actions])
              readerMenuOption(color('text'), key, key, asset: key == '分享' ? 'share' : null,
                  checked: book[key] is bool ? book[key] : null),
          ],
        )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final background = color('background');
    final content = <Widget>[
      if (!landscape) _row(context, 'author', 'by'),
      _row(context, 'origin', 'from', 'source'),
      _row(context, 'latest', 'latest'),
      _row(context, 'group', 'group', 'group'),
      // The landscape XML has no ll_toc container to hide for an online file.
      if (book['hasToc'] != false || landscape && book['webFile'] == true)
        _row(context, 'toc', 'toc', 'toc')
      else if (book['webFile'] == true)
        // Android keeps the invisible TOC row's 32 dp button and both 5 dp paddings.
        const SizedBox(height: 42),
      if (book['error'] case final String error)
        TextButton(onPressed: () => onAction('刷新'), child: Text('$error  ·  重试')),
      const SizedBox(height: 16),
      ConstrainedBox(constraints: const BoxConstraints(minHeight: 48),
        child: Padding(padding: EdgeInsets.only(bottom: landscape ? 8 : 12),
          child: SelectableText(book['intro'], style: TextStyle(
            color: bookSecondary(colors), fontSize: 14, height: landscape ? null : 1.45, letterSpacing: 0)))),
      const SizedBox(height: 8),
    ];
    return Theme(
      data: ThemeData(brightness: readerBrightness(background), useMaterial3: false),
      child: Stack(fit: StackFit.expand, children: [
        if (!ink) _background(context) else ColoredBox(color: color('primary')),
        ColoredBox(color: ink ? Colors.black54 : const Color(0x50000000)),
        Scaffold(
          appBar: _toolbar(context),
          backgroundColor: Colors.transparent,
          body: SafeArea(top: false, bottom: false, child: Row(children: [
            if (landscape) Expanded(child: CustomScrollView(slivers: [
              SliverFillRemaining(hasScrollBody: false, child: _header(context, true)),
            ])),
            Expanded(child: Column(children: [
              Expanded(child: landscape
                  ? Material(color: background, child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), children: content))
                  : RefreshIndicator(
                      color: color('accent'),
                      onRefresh: () async {
                        if (book['local'] != true) onAction('更新目录');
                      },
                      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                        SliverToBoxAdapter(child: _header(context, false)),
                        SliverFillRemaining(hasScrollBody: false, child: Material(
                          color: background,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: content),
                          ),
                        )),
                      ]),
                    )),
              _actions(context),
            ])),
          ])),
        ),
      ]),
    );
  }

  Widget _background(BuildContext context) {
    final sigma = 10.6 / MediaQuery.devicePixelRatioOf(context);
    return ExcludeSemantics(child: ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
      child: Builder(builder: backgroundCover ?? cover),
    ));
  }

  Widget _header(BuildContext context, bool landscape) {
    final background = color('background');
    final kinds = book['kinds'] as List;
    final info = Material(color: background, child: Padding(
      padding: landscape ? const EdgeInsets.fromLTRB(10, 8, 16, 3) : const EdgeInsets.fromLTRB(24, 10, 24, 6),
      child: Column(children: [
        InkWell(
          onTap: () => onAction('name'),
          child: SizedBox(width: double.infinity, child: Text(book['name'],
            textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, maxLines: landscape ? 1 : 2,
            style: TextStyle(color: color('text'), fontSize: landscape ? 18 : 20, letterSpacing: 0,
              fontWeight: landscape ? FontWeight.normal : FontWeight.bold))),
        ),
        SizedBox(height: landscape ? 6 : 8),
        if (kinds.isNotEmpty) BookLabels(kinds, color('accent')),
        if (!landscape || kinds.isNotEmpty) const SizedBox(height: 6),
        if (landscape) Expanded(child: _row(context, 'author', 'by')),
      ]),
    ));
    return Column(children: [
      SizedBox(height: landscape ? 30 : 8),
      SizedBox(
        width: double.infinity, height: landscape ? 206 : 168,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned.fill(top: landscape ? 128 : 90,
            child: CustomPaint(painter: _Arc(background, MediaQuery.devicePixelRatioOf(context)))),
          Card(
            margin: const EdgeInsets.all(3), elevation: 8, shadowColor: Colors.black45,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(landscape ? 5 : 8)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onAction('cover'), onLongPress: () => onAction('photo'),
              child: Semantics(label: context.label('img_cover', '封面'), image: true, child: SizedBox(
                width: landscape ? 130 : 110, height: landscape ? 182 : 154,
                child: Builder(builder: cover),
              )),
            ),
          ),
        ]),
      ),
      if (landscape) Expanded(child: info) else info,
    ]);
  }

  Widget _row(BuildContext context, String icon, String key, [String? action]) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final centered = landscape && icon == 'author';
    final gap = landscape ? (centered ? 4.0 : 2.0) : 6.0;
    final iconSize = landscape ? (MediaQuery.textScalerOf(context).scale(18) - gap).clamp(1.0, double.infinity) : 16.0;
    final glyph = const {
      'author': 'author', 'origin': 'web_outline', 'latest': 'book_last',
      'group': 'groups', 'toc': 'folder_open',
    }[icon];
    final format = switch (icon) {
      'author' => context.label('author_show', '作者：%s'),
      'origin' => context.label('origin_show', '来源：%s'),
      'latest' => context.label('lasted_show', '最新：%s'),
      'group' => context.label('group_s', '分组：%s'),
      _ => context.label('toc_s', '目录：%s'),
    };
    String value = book[key] ?? '';
    if (icon == 'author') value = bookAuthor(value);
    if (key == 'group' && value.isEmpty) {
      value = book['local'] == true ? context.label('local_no_group', '本地未分组') : context.label('no_group', '未分组');
    }
    final text = Text(format.replaceFirst('%s', value), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, letterSpacing: 0,
          color: icon == 'author' && !landscape ? bookSecondary(colors) : color('summary')));
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: landscape ? 24 : action == null ? 36 : 40),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: landscape ? 3 : 5),
        child: Row(mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
          // Impeller GLES can tint the transparent outer rows of an icon at odd pixel offsets.
          ClipRect(child: Align(heightFactor: 14 / 16, widthFactor: 1,
            child: ImageIcon(AssetImage('assets/navigation/$glyph.png'), size: iconSize, color: color('summary')))),
          SizedBox(width: gap),
          // Android rounds the top of a centered TextView down to a whole pixel.
          Flexible(fit: centered ? FlexFit.loose : FlexFit.tight, child: Padding(padding: EdgeInsetsDirectional.only(
              end: centered ? 0 : 6, bottom: 1 / MediaQuery.devicePixelRatioOf(context)),
            child: icon == 'author' && book['author'] != '' || icon == 'origin' && book['local'] != true
                ? InkWell(onTap: () => onAction(icon), child: text) : text)),
          if (action != null) ...[
            const SizedBox(width: 8),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (landscape ? .2 : .4)),
              child: _button(context, action, switch (action) {
              'source' => context.label('change_origin', '换源'),
              'group' => context.label('change_group', '设置分组'),
              _ => context.label('view_toc', '查看目录'),
            }, false)),
          ],
        ]),
      ),
    );
  }

  Widget _button(BuildContext context, String method, String title, bool large) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final shelf = method == 'shelf';
    final bg = color(shelf ? 'bottom' : 'accent');
    final lightText = !shelf && bg.computeLuminance() <= .22;
    final (radius, minHeight, fontSize) = switch ((landscape, large)) {
      (false, false) => (8.0, 32.0, 12.0),
      (false, true) => (23.0, 46.0, 15.0),
      (true, false) => (2.0, 0.0, 13.0),
      (true, true) => (0.0, 50.0, 15.0),
    };
    return Material(
      borderRadius: BorderRadius.circular(radius),
      color: shelf ? (landscape ? Colors.transparent : const Color(0x10000000)) : bg,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onAction(method),
        onLongPress: method == 'read' && offlineAction != null ? () => onAction(offlineAction!) : null,
        highlightColor: shelf ? null : const Color(0x1a000000),
        splashFactory: shelf ? null : NoSplash.splashFactory,
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          padding: landscape ? EdgeInsets.symmetric(horizontal: large ? 0 : 5)
              : EdgeInsets.fromLTRB(10, 4, 10, large ? 4 : 4 + 1 / MediaQuery.devicePixelRatioOf(context)),
          alignment: large ? Alignment.center : null,
          child: Center(widthFactor: 1, child: Text(title, textAlign: TextAlign.center,
            style: TextStyle(color: shelf ? color('text') : lightText ? Colors.white : Colors.black,
                fontSize: fontSize, letterSpacing: 0,
                // SkParagraph skips zero-offset unblurred shadows. A subpixel offset retains
                // the extra white coverage of Android's light-on-dark glyphs without shifting them.
                shadows: (!large || landscape) && lightText
                    ? const [Shadow(color: Color(0xe8ffffff), offset: Offset(0, 1 / 64))] : null,
                fontWeight: large && !landscape ? FontWeight.bold : FontWeight.normal))),
      )),
    );
  }

  Widget _actions(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    return ColoredBox(color: color('bottom'), child: SafeArea(top: false, child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        if (!landscape) ReaderDivider(color: Color(switch (colors['divider']) {
          0xffe3e3e3 => 0x8fe0e0e0, 0xff444444 => 0xff363636, _ => colors['divider'] ?? 0x8fe0e0e0,
        })),
        Padding(padding: landscape ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(child: _button(context, 'shelf', book['shelf']
                ? context.label('remove_from_bookshelf', '删除书籍')
                : context.label('add_to_bookshelf', '放入书架'), true)),
            if (!landscape) const SizedBox(width: 10),
            Expanded(child: Semantics(onLongPressHint: offlineAction,
                child: _button(context, 'read', context.label('reading', '阅读'), true))),
          ])),
      ],
    )));
  }
}

class _Arc extends CustomPainter {
  const _Arc(this.color, this.density);
  final Color color;
  final double density;

  @override
  void paint(Canvas canvas, Size size) {
    // A one-pixel coverage ramp keeps ArcView's quadratic smooth on GLES without MSAA.
    final positions = <Offset>[], colors = <Color>[], indices = <int>[];
    final halfPixel = .5 / density;
    const segments = 64;
    for (var i = 0; i <= segments; i++) {
      final t = i / segments, x = size.width * t;
      final y = 36 - 72 * t * (1 - t);
      positions.addAll([Offset(x, y - halfPixel), Offset(x, y + halfPixel), Offset(x, size.height)]);
      colors.addAll([color.withValues(alpha: 0), color, color]);
      if (i == 0) continue;
      // Join adjacent columns with two quads, one for the edge and one for the solid fill.
      for (var row = 0; row < 2; row++) {
        final n = (i - 1) * 3 + row;
        indices.addAll([n, n + 1, n + 3, n + 1, n + 4, n + 3]);
      }
    }
    final arc = Vertices(VertexMode.triangles, positions, colors: colors, indices: indices);
    canvas.drawVertices(arc, BlendMode.dst, Paint());
    arc.dispose();
  }

  @override
  bool shouldRepaint(_Arc old) => color != old.color || density != old.density;
}
