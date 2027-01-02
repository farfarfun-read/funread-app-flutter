import 'package:flutter/material.dart';

import 'aloud_config.dart';
import 'api.dart';
import 'app_labels.dart';
import 'library_rules.dart' show editSpeechEngine, speechEngineMenu;
import 'reader_choice.dart' show readerChoice;
import 'selection_bar.dart';
import 'source_login.dart' show showSpeechLogin;
import 'source_session.dart' show clearSpeechLogin;

typedef SpeechEngineSelection = ({Object value, String title, bool onlyBook});

/// Radio changes are provisional. Only a footer action applies an engine to
/// this book or all books. A specific system voice lasts for this session.
class SpeechEnginePicker extends StatefulWidget {
  const SpeechEnginePicker({super.key, required this.db, required this.colors,
    required this.engines, required this.packages, required this.voices, required this.selected,
    required this.changed, this.importRules});

  final Library db;
  final Map colors;
  final List<Map> engines, voices;
  final Map<String, String> packages;
  final String selected;
  final ValueChanged<List<Map>> changed;
  final Future<void> Function(String)? importRules;

  @override
  State<SpeechEnginePicker> createState() => _SpeechEnginePickerState();
}

class _SpeechEnginePickerState extends State<SpeechEnginePicker> {
  late List<Map> _engines = widget.engines;
  late String _selected = widget.selected;
  bool _busy = false;
  String? _error;

  Future<void> _chooseVoice() async {
    final names = [for (final voice in widget.voices) "${voice['locale']}  ${voice['name']}（本次）"];
    final index = await readerChoice(context, '系统音色（仅本次）', names, colors: widget.colors);
    if (!mounted || index == null) return;
    final SpeechEngineSelection choice = (value: index, title: names[index], onlyBook: false);
    Navigator.pop(context, choice);
  }

  Future<void> _manage(String action, [Map? engine]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      switch (action) {
        case 'login':
          await showSpeechLogin(context, engine!, ifNeeded: true);
        case 'edit':
          await editSpeechEngine(context, widget.db, engine, widget.colors, onSaved: (saved) {
            if (!mounted) return;
            // The editor stays open. Revoke the previous playback permission
            // now, without waiting for the user to close it.
            _engines = [for (final row in _engines) if (row['id'] != saved['id']) row, saved];
            widget.changed(_engines);
          });
        case 'delete':
          if (!await confirmSelectionDelete(context, widget.colors, name: engine!['name']) || !mounted) return;
          await widget.db.deleteSpeech(engine);
          if ((engine['loginUrl'] as String?)?.trim().isNotEmpty == true) await clearSpeechLogin(engine);
        default:
          await widget.importRules!(action);
      }
      if (!mounted) return;
      final rows = await widget.db.speechEngines();
      if (!mounted) return;
      widget.changed(rows);
      _engines = rows;
      if (!_selected.startsWith('sys:') && !rows.any((row) => '${row['id']}' == _selected)) _selected = 'sys:';
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    Map item(String id, String title, Object value) =>
        {'id': id, 'title': title, 'value': value, 'checked': _selected == id};
    final items = [
      item('sys:', '系统默认', ''),
      for (final package in widget.packages.entries)
        item('sys:${package.key}', package.value, package.key),
      for (final engine in _engines) item('${engine['id']}', engine['name'], engine),
    ];
    void finish(Map row, bool onlyBook) {
      final SpeechEngineSelection result = (value: row['value'], title: row['title'], onlyBook: onlyBook);
      Navigator.pop(context, result);
    }
    // Android's 90% dialog window includes 16 dp of decor on every edge.
    return FractionallySizedBox(widthFactor: 1, heightFactor: .9, child: Padding(
      padding: const EdgeInsets.all(16), child: Material(
      color: Color(colors['background']),
      elevation: 8, shadowColor: const Color(0xcc000000),
      clipBehavior: Clip.antiAlias, borderRadius: BorderRadius.circular(2),
      child: Column(children: [
        if (_error != null) Text(_error!, maxLines: 3, overflow: TextOverflow.ellipsis),
        Expanded(child: AbsorbPointer(absorbing: _busy, child: AloudEngineList(
          chooseVoice: widget.voices.isEmpty ? null : _chooseVoice,
          toolbar: SizedBox(height: kToolbarHeight, child: AppBar(
            automaticallyImplyLeading: false, primary: false, elevation: 0, titleSpacing: 16,
            title: Text(context.label('speak_engine', '朗读引擎'), style: const TextStyle(
              fontSize: 20, height: 1.5, letterSpacing: 0, fontWeight: FontWeight.w500)),
            actions: [
              IconButton(tooltip: context.label('add', '添加'),
                icon: const ImageIcon(AssetImage('assets/navigation/add.png')), onPressed: () => _manage('edit')),
              SizedBox(width: 40, child: speechEngineMenu(widget.db, colors, _engines,
                  importRules: widget.importRules == null ? null : _manage)),
            ],
          )),
          config: {
            ...colors, 'secondary': colors['secondary'] ?? colors['text'],
            'items': items,
            'labels': {
              'edit': context.label('edit', '编辑'), 'delete': context.label('delete', '删除'),
              'book': context.label('book', '书'), 'general': context.label('general', '全局'),
              'cancel': context.label('cancel', '取消'),
            },
          },
          activate: (row, action) {
            if (action != 'select') {
              _manage(action, row['value']);
            } else {
              setState(() => _selected = row['id']);
              final engine = row['value'];
              if (engine is Map && (engine['loginUrl'] as String?)?.trim().isNotEmpty == true) {
                _manage('login', engine);
              }
            }
          },
          finish: (action) {
            if (action == 'cancel') return Navigator.pop(context);
            final selection = items.where((row) => row['id'] == _selected).firstOrNull;
            if (selection == null) {
              setState(() => _error = '已保存的语音不可用，请重新选择');
              return;
            }
            finish(selection, action == 'book');
          },
        ))),
      ]),
    )));
  }
}
