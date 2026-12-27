import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'reader_theme.dart';

Map<String, Object> _payload(Map row, bool toc) => toc
    ? {
        'id': int.parse(row['id']),
        'name': row['name'],
        'rule': row['rule'],
        'example': ?row['example'],
        'serialNumber': row['order'],
        'enable': row['enabled'],
      }
    : {
        'name': row['name'],
        'urlRule': row['urlRule'],
        'showRule': row['showRule'],
        'enabled': row['enabled'],
        'sortNumber': row['order'],
      };

String prettyRule(Object data) => const JsonEncoder.withIndent(
  '  ',
).convert(data).replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');

Uint8List exportRules(List<Map> rows, bool toc) =>
    utf8.encode(prettyRule([for (final row in rows) _payload(row, toc)]));

class RuleEditPanel extends StatefulWidget {
  const RuleEditPanel({
    super.key,
    required this.config,
    this.base,
    required this.save,
    required this.cancel,
    this.copy,
    this.paste,
  });
  final Map config;
  final Map? base;
  final Future<bool> Function(Map) save;
  final VoidCallback cancel;
  final Future<void> Function(String)? copy;
  final Future<String?> Function()? paste;

  @override
  State<RuleEditPanel> createState() => _RuleEditState();
}

class _RuleEditState extends State<RuleEditPanel> {
  final _fields = <String, TextEditingController>{};
  Map? _config;
  Map? _original;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _action('load');
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _action(String method) async {
    if (_saving) return;
    try {
      final config = widget.config;
      if (!mounted) return;
      final server = config['serverType'] != null;
      final toc = config['labels']['regex'] != null;
      final keys = server
          ? const {'name': 'name', 'url': 'url', 'username': 'username', 'password': 'password'}
          : toc
          ? const {'name': 'name', 'regex': 'rule', 'example': 'example'}
          : const {'name': 'name', 'url': 'urlRule', 'show': 'showRule'};
      if (method == 'load' || method == 'paste') {
        Map? row;
        if (server) {
          row = widget.base ?? {};
        } else if (method == 'paste') {
          final text = await widget.paste!();
          if (text == null || !mounted) return;
          row = await compute(clipboardRule, text);
          if (row == null) throw const FormatException('剪贴板内容不是规则');
        } else {
          row = widget.base;
          _original = row ??= {'order': toc ? -1 : 0, 'enabled': true};
        }
        if (!mounted || row == null) return;
        for (final key in keys.entries) {
          _fields.putIfAbsent(key.key, TextEditingController.new).text = row[key.value] ?? '';
        }
        setState(() {
          _config = config;
          _error = null;
        });
        return;
      }
      if (method == 'save') setState(() => _saving = true);
      Object? data;
      if (method != 'cancel') {
        final fields = {for (final key in keys.entries) key.value: _fields[key.key]!.text};
        if (server) {
          data = fields;
        } else {
          if (toc) _original!['id'] ??= DateTime.now().millisecondsSinceEpoch.toString();
          final draft = _payload({..._original!, ...fields}, toc);
          data = method == 'copy' ? prettyRule(draft) : draft;
        }
      }
      if (method == 'cancel') {
        widget.cancel();
        return;
      }
      if (method == 'copy') {
        await widget.copy!(data as String);
        return;
      }
      final accepted = await widget.save(data as Map);
      if (mounted && accepted == false) setState(() => _saving = false);
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message ?? e.code;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      if (_error == null) return const SizedBox.shrink();
      return Material(
        child: Center(
          child: TextButton(onPressed: () => _action('load'), child: Text(_error!)),
        ),
      );
    }
    final labels = config['labels'] as Map;
    final serverType = config['serverType'] as String?;
    final accent = Color(config['accent']);
    return ReaderTheme(
      config: config,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _action('cancel'),
              child: Semantics(label: labels['cancel'], button: true),
            ),
          ),
          Padding(
            padding: MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(16),
            child: Center(
              child: Material(
                color: Color(config['card']),
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: kToolbarHeight,
                      child: AppBar(
                        primary: false,
                        automaticallyImplyLeading: false,
                        elevation: 5,
                        title: Text(labels['title']),
                        actions: [
                          SizedBox(
                            width: 44,
                            child: IconButton(
                              tooltip: labels['save'],
                              icon: const Icon(Icons.save_outlined),
                              onPressed: _saving ? null : () => _action('save'),
                            ),
                          ),
                          if (serverType == null)
                            SizedBox(
                              width: 42,
                              child: PopupMenuButton<String>(
                                tooltip: labels['more'],
                                enabled: !_saving,
                                onSelected: _action,
                                itemBuilder: (_) => [
                                  for (final key in ['copy', 'paste'])
                                    PopupMenuItem(value: key, child: Text(labels[key])),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          children: [
                            for (final field in _fields.entries) ...[
                              if (field.key == 'url' && serverType != null)
                                Row(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Text('TYPE', style: TextStyle(color: accent)),
                                    ),
                                    DropdownButtonHideUnderline(
                                      child: DropdownButton<String>(
                                        value: serverType,
                                        onChanged: _saving ? null : (_) {},
                                        items: [DropdownMenuItem(value: serverType, child: Text(serverType))],
                                      ),
                                    ),
                                  ],
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: TextField(
                                  controller: field.value,
                                  maxLines: field.key == 'password' ? 1 : null,
                                  enabled: !_saving,
                                  obscureText: field.key == 'password',
                                  enableSuggestions: field.key != 'password',
                                  autocorrect: field.key != 'password',
                                  style: TextStyle(fontSize: 18, color: Color(config['text'])),
                                  cursorColor: accent,
                                  textAlignVertical: TextAlignVertical.bottom,
                                  decoration: ruleInput(labels[field.key] ?? field.key, accent),
                                ),
                              ),
                            ],
                            if (_error != null) Text(_error!),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
