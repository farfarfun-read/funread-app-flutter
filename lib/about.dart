import 'package:flutter/material.dart';

import 'document.dart';
import 'reader_theme.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.config, required this.invoke});
  final Map config;
  final Future<void> Function(String) invoke;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  bool _checking = false;
  String label(String key) => widget.config['labels'][key];
  Color color(String key) => Color(widget.config[key]);
  Future<void> _invoke(String key) async {
    final check = key == 'check_update';
    if (check && _checking) return;
    if (check) setState(() => _checking = true);
    try {
      await widget.invoke(key);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted && check) setState(() => _checking = false);
    }
  }

  Widget _card() {
    final accent = color('accent');
    final onAccent = accent.computeLuminance() > .22 ? Colors.black : Colors.white;
    final tinted = accent.withValues(alpha: color('pill').a);
    final String version = widget.config['version'];
    final name = label('name');
    final description = label('description');
    final start = description.indexOf(name);
    Widget pill(String text, bool primary) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: primary ? tinted : color('pill')),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.4,
          color: primary ? onAccent : color('secondary'),
          fontWeight: primary ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
    Widget button(bool update) {
      final key = update ? 'check_update' : 'update_log';
      final busy = update && _checking;
      return Opacity(
        opacity: busy ? .65 : 1,
        child: Material(
          color: update ? tinted : color('pill'),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: busy ? null : () => _invoke(key),
            child: Container(
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: update ? 20 : 17),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (update) ...[Icon(Icons.system_update, color: onAccent, size: 24), const SizedBox(width: 6)],
                  Flexible(
                    child: Text(
                      label(busy ? 'checking' : key),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: update ? onAccent : color('text'),
                        height: update ? null : 1.12,
                        fontWeight: update ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        color: color('card'),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 1, offset: Offset(0, .5))],
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: widget.config['icon'] == null
                ? Image.asset('assets/image_funread.png', width: 68, height: 68, excludeFromSemantics: true)
                : Image.memory(widget.config['icon'], width: 68, height: 68, excludeFromSemantics: true),
          ),
          const SizedBox(height: 12),
          Text(
            name,
            style: TextStyle(fontSize: 21, height: 1.35, color: color('text'), fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              pill(version, true),
              pill(label('license'), false),
            ],
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: [
                if (start < 0)
                  TextSpan(text: description)
                else ...[
                  TextSpan(text: description.substring(0, start)),
                  TextSpan(
                    text: name,
                    style: TextStyle(color: accent),
                  ),
                  TextSpan(text: description.substring(start + name.length)),
                ],
              ],
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.55, letterSpacing: 0, color: color('secondary')),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(flex: 3, child: button(true)),
              const SizedBox(width: 10),
              Flexible(child: button(false)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(Map row) {
    if (row['key'] == null) {
      return Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text(
            row['title'],
            style: TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.bold, color: color('accent')),
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => _invoke(row['key']),
      child: Container(
        alignment: AlignmentDirectional.centerStart,
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row['title'],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, height: 1.4, letterSpacing: 0, color: color('text')),
            ),
            if (row['description'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  row['description'],
                  style: TextStyle(fontSize: 13, height: 1.4, letterSpacing: 0, color: color('summary')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    return ReaderTheme(
      config: config,
      child: Scaffold(
        backgroundColor: color('background'),
        appBar: AppBar(
          leading: const BackButton(),
          title: Text(label('title'), style: const TextStyle(letterSpacing: 0, fontWeight: FontWeight.bold)),
          actionsIconTheme: IconThemeData(color: color('menuColor')),
          actions: [
            for (final key in ['share', 'scoring'])
              IconButton(
                tooltip: label(key),
                icon: Icon(key == 'share' ? Icons.share : Icons.star_outline),
                onPressed: () => _invoke(key),
              ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
          children: [_card(), for (final row in config['rows']) _row(row)],
        ),
      ),
    );
  }
}

class UpdatePanel extends StatelessWidget {
  const UpdatePanel({super.key, required this.config, required this.link, required this.open, this.resize});
  final Map config;
  final Future<void> Function(String) link;
  final ValueChanged<bool> open;
  final ValueChanged<int>? resize;
  @override
  Widget build(BuildContext context) {
    final labels = config['labels'];
    final accent = Color(config['accent']);
    final onAccent = readerBrightness(accent) == Brightness.light ? Colors.black : Colors.white;
    final pill = Color(config['pill']);
    void download() => open(true);
    Widget button(bool primary) => Flexible(
      child: Material(
        // Android tints the original pill with SRC_IN, preserving the drawable alpha.
        color: primary ? accent.withValues(alpha: accent.a * pill.a) : pill,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: primary ? download : () => open(false),
            child: Container(
              height: 36,
              padding: EdgeInsets.symmetric(horizontal: primary ? 18 : 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  labels[primary ? 'now' : 'page'],
                  style: TextStyle(
                    fontSize: 13,
                    letterSpacing: 0,
                    fontWeight: primary ? FontWeight.bold : FontWeight.normal,
                    color: primary ? onAccent : Color(config['text']),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return ReaderTheme(
      config: config,
      child: Material(
        color: Color(config['background']),
        child: Column(
          children: [
            SizedBox(
              height: kToolbarHeight,
              child: AppBar(
                primary: false,
                automaticallyImplyLeading: false,
                elevation: 0,
                title: Text(config['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: download,
                      style: TextButton.styleFrom(foregroundColor: Theme.of(context).appBarTheme.foregroundColor),
                      child: Text((labels['download'] as String).toUpperCase()),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ReaderDocument(
                link: link,
                resize: resize,
                content: config['content'],
                markdown: true,
                notes: true,
                color: Color(config['secondary']),
              ),
            ),
            ColoredBox(
              color: Color(config['divider']),
              child: const SizedBox(width: double.infinity, height: 1),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [button(false), const SizedBox(width: 10), button(true)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
