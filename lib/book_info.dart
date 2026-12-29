import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'app_labels.dart';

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
    child: Row(spacing: 6, children: [
      for (final kind in kinds) Container(
        decoration: BoxDecoration(color: accent.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(kind, maxLines: 1, style: TextStyle(fontSize: 12, height: 1.16, color: accent)),
      ),
    ]),
  );
}

class BookInfoScreen extends StatelessWidget {
  const BookInfoScreen({
    super.key, required this.book, required this.colors, required this.cover,
    required this.actions, required this.onAction, this.ink = false, this.backgroundCover,
  });

  final Map book, colors;
  final WidgetBuilder cover;
  final WidgetBuilder? backgroundCover;
  final List<String> actions;
  final ValueChanged<String> onAction;
  final bool ink;
  Color color(String key) => Color(colors[key]);

  AppBar _toolbar(BuildContext context) {
    final edit = book['shelf'] == true;
    final share = !edit || MediaQuery.sizeOf(context).width >= 360;
    final height = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical;
    return AppBar(
      backgroundColor: Colors.transparent, elevation: 0, foregroundColor: Colors.white,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      iconTheme: const IconThemeData(color: Colors.white70),
      title: Text(context.label('book_info', '书籍信息'), maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        if (edit) IconButton(
          tooltip: context.label('edit', '编辑'), onPressed: () => onAction('编辑书籍'),
          icon: const ImageIcon(AssetImage('assets/navigation/edit.png')),
        ),
        if (share) IconButton(
          tooltip: context.label('share', '分享'), onPressed: () => onAction('分享'),
          icon: const ImageIcon(AssetImage('assets/navigation/share.png'), size: 20),
        ),
        if (!share || actions.isNotEmpty) PopupMenuButton<String>(
          tooltip: context.label('more_options', '更多'),
          position: PopupMenuPosition.under,
          offset: const Offset(0, 4),
          menuPadding: EdgeInsets.zero,
          color: color('background'),
          shape: const RoundedRectangleBorder(),
          constraints: BoxConstraints(minWidth: 196, maxWidth: 196,
            maxHeight: (height - kToolbarHeight - 12).clamp(kMinInteractiveDimension, double.infinity)),
          onSelected: onAction,
          itemBuilder: (_) => [
            for (final key in [if (!share) '分享', ...actions])
              readerMenuOption(color('text'), key, key, asset: key == '分享' ? 'share' : null,
                  checked: book[key] is bool ? book[key] : null),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final background = color('background');
    final content = <Widget>[
      if (!landscape) _row(context, 'author', 'by'),
      _row(context, 'origin', 'from', book['local'] == true ? null : 'source'),
      _row(context, 'latest', 'latest'),
      _row(context, 'group', 'group', 'group'),
      if (book['hasToc'] != false) _row(context, 'toc', 'toc', 'toc'),
      if (book['error'] case final String error)
        TextButton(onPressed: () => onAction('刷新'), child: Text('$error  ·  重试')),
      const SizedBox(height: 16),
      SelectableText(book['intro'], style: TextStyle(color: color('secondary'), fontSize: 14, height: 1.45)),
      const SizedBox(height: 20),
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
            if (landscape) Expanded(child: ListView(padding: EdgeInsets.zero, children: [_header(context, true)])),
            Expanded(child: Column(children: [
              Expanded(child: landscape
                  ? Material(color: background, child: ListView(
                      padding: const EdgeInsets.all(16), children: content))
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
    return Column(children: [
      SizedBox(height: landscape ? 30 : 8),
      SizedBox(
        width: double.infinity, height: landscape ? 206 : 168,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned.fill(top: landscape ? 128 : 90, child: ClipPath(
            clipper: const _Arc(), clipBehavior: Clip.antiAlias, child: ColoredBox(color: background))),
          Card(
            margin: const EdgeInsets.all(3), elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(landscape ? 5 : 8)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onAction(book['shelf'] == true ? '编辑书籍' : 'photo'), onLongPress: () => onAction('photo'),
              child: Semantics(label: context.label('img_cover', '封面'), image: true, child: SizedBox(
                width: landscape ? 130 : 110, height: landscape ? 182 : 154,
                child: Builder(builder: cover),
              )),
            ),
          ),
        ]),
      ),
      Material(color: background, child: Padding(
        padding: EdgeInsets.fromLTRB(landscape ? 10 : 24, 10, landscape ? 16 : 24, 6),
        child: Column(children: [
          InkWell(
            onTap: () => onAction('name'),
            child: SizedBox(width: double.infinity, child: Text(book['name'],
              textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, maxLines: 2,
              style: TextStyle(color: color('text'), fontSize: 20, fontWeight: FontWeight.bold))),
          ),
          const SizedBox(height: 8),
          if (kinds.isNotEmpty) BookLabels(kinds, color('accent')),
          if (!landscape) const SizedBox(height: 6),
          if (landscape) _row(context, 'author', 'by'),
        ]),
      )),
    ]);
  }

  Widget _row(BuildContext context, String icon, String key, [String? action]) {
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
    if (icon == 'author') value = value.replaceAll(RegExp(r'^\s*作\s*者[:：\s]+|\s+著'), '');
    if (key == 'group' && value.isEmpty) {
      value = book['local'] == true ? context.label('local_no_group', '本地未分组') : context.label('no_group', '未分组');
    }
    final text = Text(format.replaceFirst('%s', value), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, color: color(icon == 'author' ? 'secondary' : 'summary')));
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          ImageIcon(AssetImage('assets/navigation/$glyph.png'), size: 16, color: color('summary')),
          const SizedBox(width: 6),
          Expanded(child: icon == 'author' && book['author'] != '' || icon == 'origin' && book['local'] != true
              ? InkWell(onTap: () => onAction(icon), child: text) : text),
          if (action != null) ...[
            const SizedBox(width: 8),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
              child: _button(action, switch (action) {
              'source' => context.label('change_origin', '换源'),
              'group' => context.label('change_group', '设置分组'),
              _ => context.label('view_toc', '查看目录'),
            }, false)),
          ],
        ]),
      ),
    );
  }

  Widget _button(String method, String title, bool large) {
    final shelf = method == 'shelf';
    final bg = color(shelf ? 'bottom' : 'accent');
    final dark = readerBrightness(bg) == Brightness.dark;
    return Material(
      borderRadius: BorderRadius.circular(large ? 23 : 8),
      color: shelf ? const Color(0x10000000) : bg,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: () => onAction(method), child: Container(
        constraints: BoxConstraints(minHeight: large ? 46 : 32),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        alignment: large ? Alignment.center : null,
        child: Center(widthFactor: 1, child: Text(title, textAlign: TextAlign.center,
          style: TextStyle(color: dark ? Colors.white : Colors.black87, fontSize: large ? 15 : 12,
              fontWeight: large ? FontWeight.bold : FontWeight.normal))),
      )),
    );
  }

  Widget _actions(BuildContext context) => ColoredBox(color: color('bottom'), child: SafeArea(top: false, child: Column(
    mainAxisSize: MainAxisSize.min, children: [
      ReaderDivider(color: Color(colors['divider'] ?? 0x8fe0e0e0)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(children: [
        Expanded(child: _button('shelf', book['shelf']
            ? context.label('remove_from_bookshelf', '删除书籍')
            : context.label('add_to_bookshelf', '放入书架'), true)),
        const SizedBox(width: 10),
        Expanded(child: _button('read', context.label('reading', '阅读'), true)),
      ])),
    ],
  )));
}

class _Arc extends CustomClipper<Path> {
  const _Arc();
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 36)
    ..quadraticBezierTo(size.width / 2, 0, size.width, 36)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_Arc oldClipper) => false;
}
