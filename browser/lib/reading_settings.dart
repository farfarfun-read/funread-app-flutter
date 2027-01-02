import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import 'notice.dart';
import 'service.dart';

@JS('readLocalFont')
external JSPromise<JSArrayBuffer> _readLocalFont(JSString family);

Widget readerGlyph(int code, Color color) => ExcludeSemantics(child: Text(String.fromCharCode(code),
  style: TextStyle(fontFamily: 'ReaderIcons', color: color, height: 1, fontSize: 16)));

BoxDecoration popupPaper(int theme) => BoxDecoration(
  color: Color(const [0xfffbf8f1, 0xfff8f2e1, 0xffeef5ec, 0xffedf5f8,
    0xfffaeceb, 0xfff2f3f5, 0xff1e222b][theme]),
  image: theme == 4 ? null : DecorationImage(
    image: AssetImage('textures/popup_$theme.png'), alignment: Alignment.topLeft,
    fit: BoxFit.none, repeat: ImageRepeat.repeat, filterQuality: FilterQuality.none),
);

// Element Plus uses the same three-layer drawer shadow for both mobile panels.
// Flutter converts a blur radius to sigma differently from CSS.
Widget readerDrawer(Widget panel, bool night) => DecoratedBox(
  decoration: BoxDecoration(boxShadow: [
    BoxShadow(color: Color(night ? 0xb8000000 : 0x14000000), offset: const Offset(0, 16),
      blurRadius: 40.7, spreadRadius: 16),
    BoxShadow(color: Color(night ? 0xff000000 : 0x1f000000), offset: const Offset(0, 12),
      blurRadius: 26.85),
    BoxShadow(color: Color(night ? 0xff000000 : 0x29000000), offset: const Offset(0, 8),
      blurRadius: 12.99, spreadRadius: -8),
  ]), child: panel);

Widget readerPopover(Size screen, Widget child) {
  final width = (service.config['readWidth'] as num).toDouble();
  // The 60px toolbar starts 68px before the page. Popper adds a 12px gap.
  return Align(alignment: Alignment.topLeft,
    child: Container(margin: EdgeInsets.only(left: (screen.width - width) / 2 + 4, top: 2),
      width: width - 33,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xffebeef5)),
        boxShadow: const [BoxShadow(color: Color(0x20000000), blurRadius: 8)]),
      child: ClipRRect(borderRadius: BorderRadius.circular(11), child: child)));
}

class ReadingSettings extends StatefulWidget {
  const ReadingSettings({required this.changed, super.key});
  final VoidCallback changed;

  @override
  State<ReadingSettings> createState() => _ReadingSettingsState();
}

class _ReadingSettingsState extends State<ReadingSettings> with NoticeOverlay {
  final config = service.config;
  late String custom = config['customFontName'];
  bool downloading = false;

  void change(Json map, String key, Object value) {
    if (map[key] == value) return;
    setState(() {
      if (key == 'theme') {
        service.setTheme(value as int);
      } else {
        map[key] = value;
      }
    });
    widget.changed();
  }

  Future<void> chooseFont() async {
    final family = custom.trim();
    if (family.isEmpty) return;
    final network = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      content: const Text('已经安装在您的设备上的字体请确认输入的字体名称完整无误，或者从网络下载字体。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('确定')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('网络下载')),
      ],
    ));
    if (!mounted || network == null) return;
    Uri? source;
    if (network) {
      final form = GlobalKey<FormState>();
      source = await showDialog<Uri>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('提示'),
        content: Form(key: form, child: TextFormField(autofocus: true,
          decoration: const InputDecoration(labelText: '请输入 字体网络链接'),
          validator: (v) {
            final uri = Uri.tryParse(v?.trim() ?? '');
            if (uri == null || !['http', 'https'].contains(uri.scheme) ||
                uri.host.isEmpty || uri.userInfo.isNotEmpty) return '请输入有效的 http/https 字体链接';
            source = uri;
            return null;
          })),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(ctx, source);
          }, child: const Text('确定')),
        ],
      ));
      if (source == null || !mounted) return;
    }
    setState(() => downloading = true);
    try {
      final JSArrayBuffer bytes;
      if (network) {
        final response = await web.window.fetch(source.toString().toJS).toDart;
        if (!response.ok) throw Exception('HTTP ${response.status}');
        bytes = await response.arrayBuffer().toDart;
      } else {
        bytes = await _readLocalFont(family.toJS).toDart;
      }
      await web.FontFace('FunRead', bytes).load().toDart;
      final loader = FontLoader('custom:$family')
        ..addFont(Future.value(bytes.toDart.asByteData()));
      await loader.load();
      if (!mounted) return;
      config['customFontName'] = family;
      config['font'] = -1;
      widget.changed();
      notify('字体加载成功！', info: true);
    } catch (_) {
      if (mounted) notify(network ? '下载失败，请检查您输入的 url' : '无法读取本地字体，请检查字体名称和浏览器权限');
    } finally {
      if (mounted) setState(() => downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final mobile = screen.width < 776;
    final theme = config['theme'] as int;
    final night = theme == 6;
    final ink = Color(night ? 0xffc8cdd3 : 0xff1f2329);
    final accent = Color(night ? 0xffff7a8a : 0xffc8233a);
    final edge = Color(night ? 0xff4b5262 : 0x1f000000);
    final fill = Color(night ? 0x0fffffff : 0xb5ffffff);
    final divider = Color(night ? 0xff4b5262 : 0x1a000000);
    final narrow = screen.width <= 500;
    final spacing = config['spacing'] as Json;
    const colors = [0xccfaf5eb, 0xccf5eacc, 0xcce6f2e6, 0xcce4f1f5, 0xccf5e4e4, 0xcce0e0e0, 0x80000000];
    const fonts = ['雅黑', '宋体', '楷书'];

    Widget row(String label, List<Widget> controls, {bool themes = false}) {
      final name = Text(label, style: TextStyle(fontSize: 13, height: 18/13,
        color: Color(night ? 0xff9ca3af : 0xff555962)));
      final options = narrow
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: controls)
          : Wrap(spacing: themes ? 12 : 10, runSpacing: 8, children: controls);
      return Padding(padding: EdgeInsets.only(top: themes ? 20 : 18),
        child: narrow ? Column(crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [name, const SizedBox(height: 12), options])
          : Row(children: [SizedBox(width: 70, child: name), Expanded(child: options)]));
    }

    Widget option(String label, bool selected, VoidCallback? tap) => Semantics(selected: selected,
      child: OutlinedButton(onPressed: tap, style: OutlinedButton.styleFrom(
        foregroundColor: selected ? accent : ink, minimumSize: const Size(72, 34),
        visualDensity: VisualDensity.standard, backgroundColor: fill,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        side: BorderSide(color: selected ? accent : edge),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ), child: Text(label, style: TextStyle(fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal))));

    Widget adjust(String label, Json map, String key, num step, num min, [num? max, int digits = 0]) {
      final value = map[key] as num;
      Widget adjustButton(int direction) {
        final disabled = direction < 0 ? value <= min : max != null && (key == 'readWidth' ? value + step > max : value >= max);
        final code = switch (key) {
          'readWidth' => direction < 0 ? 58965 : 58975,
          'jumpDuration' => direction < 0 ? 0xe625 : 0xe626,
          _ => direction < 0 ? 58966 : 58976,
        };
        // A tooltip overlay can detach the focused HTML input when it closes.
        // Keep the accessible action name directly on the button instead.
        return Expanded(child: Semantics(label: '${direction < 0 ? "减小" : "增大"}$label',
          child: IconButton(color: ink, iconSize: 16,
            icon: readerGlyph(code, ink),
            onPressed: disabled ? null : () {
              num next = value + step * direction;
              if (digits != 0) next = (next * 100).round() / 100;
              if (next < min) next = min;
              if (max != null && next > max) next = max;
              change(map, key, next);
            },
          )));
      }
      return row(label, [Container(width: 274, height: 36,
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(8), border: Border.all(color: edge)),
        child: Row(children: [
          adjustButton(-1), VerticalDivider(color: divider, width: 1, indent: 8, endIndent: 8),
          Expanded(child: Text(value.toStringAsFixed(digits), textAlign: TextAlign.center,
            style: TextStyle(color: night ? ink : const Color(0xff4b5059),
              fontSize: 14, fontWeight: FontWeight.w600))),
          VerticalDivider(color: divider, width: 1, indent: 8, endIndent: 8), adjustButton(1),
        ]),
      )]);
    }

    final body = Material(color: Colors.transparent, child: Ink(
      padding: narrow ? const EdgeInsets.symmetric(horizontal: 16, vertical: 18)
        : const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: popupPaper(theme),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('设置', style: TextStyle(color: ink, fontFamily: 'Noto Serif CJK SC',
          fontSize: 18, height: 24/18, fontWeight: FontWeight.bold)),
        Flexible(child: SingleChildScrollView(child: Column(children: [
          row('阅读主题', [
            for (var i = 0; i < colors.length; i++) Semantics(button: true, selected: i == theme,
              label: i == 6 ? '夜间' : '主题${i + 1}', child: InkWell(
                onTap: () => change(config, 'theme', i), child: Container(
                  width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle,
                    color: Color(colors[i]), border: Border.all(
                      color: i == theme ? accent : night ? edge : const Color(0x24000000))),
                  child: Center(child: i == 6 ? readerGlyph(night ? 0xe664 : 0xe665,
                    night ? accent : const Color(0xfff3f4f6)) : i == theme ? readerGlyph(58980, accent) : null)))),
          ], themes: true),
          row('正文字体', [for (var i = 0; i < fonts.length; i++)
            option(fonts[i], config['font'] == i, () => change(config, 'font', i))]),
          row('自定字体', [
            SizedBox(width: 176, height: 34, child: TextFormField(initialValue: custom,
              style: TextStyle(color: ink, fontSize: 13), onChanged: (v) => custom = v,
              decoration: InputDecoration(hintText: '请输入自定义的字体名称',
                hintStyle: TextStyle(color: night ? ink : const Color(0xff757575)),
                filled: true, fillColor: fill, isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: edge)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: accent))))),
            option(downloading ? '下载中……' : '保存', config['font'] == -1, downloading ? null : chooseFont),
          ]),
          adjust('字体大小', config, 'fontSize', 2, 12, 48),
          adjust('字距', spacing, 'letter', .01, 0, 1, 2),
          adjust('行距', spacing, 'line', .1, .4, 2, 1),
          adjust('段距', spacing, 'paragraph', .1, 0, 3, 1),
          if (!mobile) adjust('页面宽度', config, 'readWidth', 80, 640, screen.width - 136),
          adjust('翻页速度', config, 'jumpDuration', 100, 0),
          row('无限加载', [for (final enabled in [false, true])
            option(enabled ? '开启' : '关闭', config['infiniteLoading'] == enabled,
              () => change(config, 'infiniteLoading', enabled))]),
        ]))),
      ]),
    ));
    final panel = ConstrainedBox(constraints: BoxConstraints(maxHeight: screen.height * .7 + (narrow ? 30 : 42)),
      child: body);
    if (!mobile) return readerPopover(screen, panel);
    return Align(alignment: Alignment.bottomCenter, child: readerDrawer(SizedBox(width: screen.width, child: panel), night));
  }
}
