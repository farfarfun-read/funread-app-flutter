import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' show max, min;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import 'empty.dart';
import 'navigation.dart';
import 'notice.dart';
import 'service.dart';
import 'source_choice.dart';
import 'system_text.dart';
import 'web_icon.dart';

@JS('funreadSourceShortcut')
external JSFunction? get _sourceShortcut;
@JS('funreadSourceShortcut')
external set _sourceShortcut(JSFunction? value);

// Imported source files may contain numeric strings or the numbers themselves.
num? _numberValue(Object? value) {
  final parsed = value is num ? value : value is String ? num.tryParse(value) : null;
  return parsed != null && parsed.isFinite ? parsed : null;
}

// The form and the last generated JSON are independent. The original store
// keeps both while visiting the shelf, and resets both on a mode switch or reload.
class _SourceDraft {
  _SourceDraft(this.book, this.form);
  final bool book;
  Json form;
  String? output;
}

// Switching between editors keeps the surrounding controls until the user
// leaves both editors.
class _EditorSession {
  String keyword = '', filter = '';
  final selected = <String>{};
  final sections = <bool, String>{};
}

// A resize can stack the focused JSON editor below the form. Tell Flutter
// to leave the outer scroll offset in the user's control while the panes move.
class _SourceScrollPhysics extends ScrollPhysics {
  const _SourceScrollPhysics({super.parent});

  @override
  _SourceScrollPhysics applyTo(ScrollPhysics? ancestor) => _SourceScrollPhysics(parent: buildParent(ancestor));

  @override
  bool get allowImplicitScrolling => false;
}

class Sources extends StatefulWidget {
  const Sources({super.key, required this.book});
  final bool book;
  @override
  State<Sources> createState() => _SourcesState();
}

class _SourcesState extends State<Sources> with NoticeOverlay {
  static const pretty = JsonEncoder.withIndent('    ');
  final text = TextEditingController();
  final jsonFocus = FocusNode();
  final shortcutsFocus = FocusNode();
  final toolbarStates = <String, WidgetStatesController>{};
  WidgetStatesController? pressedButton;
  late final JSFunction buttonPress, buttonRelease;
  final fieldFocus = <Json, FocusNode>{};
  final choiceMenus = <Json, MenuController>{};
  final fieldSizes = <Json, _SourceTextSize>{};
  final outputHeights = <String, double>{};
  bool jsonEdited = false;
  bool emptyObject = false;
  bool formatWarning = false;
  TextEditingController? _keyword;
  TextEditingController get keyword => _keyword ??= TextEditingController(text: session.keyword);
  final storage = web.window.localStorage;
  final tabs = const {'editTab': '编辑源', 'editDebug': '调试源', 'editList': '源列表', 'editHelp': '帮助信息'};
  late final schema = rootBundle.loadString('schemas/${widget.book ? 'book' : 'rss'}.json')
      .then((value) => jsonDecode(value) as Json);
  static _SourceDraft? retained;
  late final _SourceDraft draft;
  Json get current => draft.form;
  set current(Json value) => draft.form = value;
  late final session = ModalRoute.settingsOf(context)?.arguments as _EditorSession? ?? _EditorSession();
  String get section => session.sections[widget.book] ?? 'base';
  set section(String value) => session.sections[widget.book] = value;
  // A manual selection survives visiting the shelf, but only toolbar
  // actions update localStorage and therefore the next page load.
  static String? activeTab;
  String get tab => activeTab ??= tabs.containsKey(storage.getItem('tabName')) ? storage.getItem('tabName')! : 'editTab';
  String get filter => session.filter;
  final log = TextEditingController();
  final logScroll = ScrollController();
  int revision = 0;
  web.WebSocket? socket;
  String? debugDraft, hoveredLink;
  static final lists = {true: <Json>[], false: <Json>[]};
  List<Json> get sources => lists[widget.book]!;
  set sources(List<Json> rows) => lists[widget.book] = rows;
  static final failures = {true: <String>{}, false: <String>{}};
  Set<String> get failedUrls => failures[widget.book]!;
  Set<String> get selected => session.selected;
  bool busy = false;
  bool pulling = false;
  String get kind => widget.book ? 'BookSource' : 'RssSource';
  String get prefix => widget.book ? 'bookSource' : 'source';
  String get url => '${prefix}Url';
  String get name => '${prefix}Name';
  String get title => widget.book ? '书源管理' : '订阅源管理';
  bool get night => service.config['theme'] == 6;
  // The editor uses the Element Plus theme. Only the brand uses shelf text colors.
  Color get ink => Color(night ? 0xffe5eaf3 : 0xff303133);
  Color get subtle => Color(night ? 0xffcfd3dc : 0xff606266);
  Color get secondary => Color(night ? 0xffa3a6ad : 0xff909399);
  Color get placeholder => Color(night ? 0xff8d9095 : 0xffa8abb2);
  Color get line => Color(night ? 0xff4c4d4f : 0xffdcdfe6);
  Color get lightLine => Color(night ? 0xff414243 : 0xffe4e7ed);
  Color get divider => Color(night ? 0xff363637 : 0xffebeef5);
  Color get surface => Color(night ? 0xff141414 : 0xffffffff);
  Color get overlay => Color(night ? 0xff1d1e1f : 0xffffffff);
  Color get lightFill => Color(night ? 0xff262727 : 0xfff5f7fa);
  Color get blue => Color(night ? 0xff5e8bff : 0xff105ffa);

  TextStyle get codeStyle => TextStyle(fontSize: 13, height: 1.55, color: subtle,
    fontFamily: 'Noto Mono', fontFamilyFallback: const ['Roboto', 'Emoji']);

  Json empty() => widget.book ? {for (final key in ['ruleSearch', 'ruleBookInfo', 'ruleToc', 'ruleContent', 'ruleExplore']) key: <String, dynamic>{}} : {};

  Json formCopy(Json value) {
    final fields = jsonDecode(jsonEncode(value)) as Json;
    // The original number controls apply their minimum even on hidden tabs.
    for (final key in ['customOrder', if (widget.book) 'weight']) {
      if ((_numberValue(fields[key]) ?? 0) < 0) fields[key] = 0;
    }
    return fields;
  }

  @override
  void dispose() {
    if (_sourceShortcut == shortcut) _sourceShortcut = null;
    web.window.removeEventListener('blur', clearShortcuts);
    web.window.removeEventListener('pointerdown', buttonPress);
    web.window.removeEventListener('pointerup', buttonRelease);
    web.window.removeEventListener('pointercancel', buttonRelease);
    for (final states in toolbarStates.values) {
      states.dispose();
    }
    socket?.close();
    for (final node in fieldFocus.values) {
      node.dispose();
    }
    jsonFocus.dispose();
    shortcutsFocus.dispose();
    text.dispose();
    _keyword?.dispose();
    log.dispose();
    logScroll.dispose();
    super.dispose();
  }

  final notices = <Widget>[];

  void message(String value, {bool success = false, bool info = false}) {
    if (!mounted) return;
    final notice = noticeBox(value, success: success, info: info);
    setState(() => notices.add(notice));
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => notices.remove(notice));
    });
  }

  // Manual tab selection follows a source-type switch. Only toolbar actions
  // that generate, pull or push a source change the next page's default tab.
  void select(String key, {bool remember = false}) {
    if (remember) storage.setItem('tabName', key);
    setState(() => activeTab = key);
  }

  void showEditor(Json item) {
    jsonEdited = false;
    emptyObject = item.isEmpty;
    text.text = emptyObject ? '' : pretty.convert(item);
    draft.output = text.text;
  }

  Json? parseEditor() {
    // A valid empty object is shown as a blank field. Manually erased JSON still needs validation.
    if (emptyObject && text.text.isEmpty) return {};
    try {
      final source = jsonDecode(text.text);
      if (source is! Json) throw const FormatException();
      return source;
    } on FormatException {
      // A single click can blur the editor and invoke the edit action together.
      if (!formatWarning) {
        formatWarning = true;
        message('粘贴的源格式错误');
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          formatWarning = false;
        });
      }
      return null;
    }
  }

  void replace(Json item, {bool undo = false}) {
    Json history;
    try {
      history = jsonDecode(storage.getItem('history') ?? '') as Json;
      if (history['new'] is! List || history['old'] is! List) throw const FormatException();
    } catch (_) {
      history = {'new': [], 'old': []};
    }
    final stack = history[undo ? 'old' : 'new'] as List;
    if (undo) {
      final items = history['new'] as List;
      if (items.isEmpty) return;
      item = items.removeLast() as Json;
    }
    stack.add(current);
    if (stack.length > 50) stack.removeAt(0);
    storage.setItem('history', jsonEncode(history));
    setState(() {
      current = formCopy(item);
      fieldSizes.clear();
      revision++;
    });
  }

  void normalize(Object? item) {
    bool blank(Object? value) => value == null || value is String && value.trim().isEmpty;
    if (item is Json) {
      item.removeWhere((_, value) => blank(value));
      item.values.forEach(normalize);
    } else if (item is List) {
      // Deleting a JavaScript array property leaves a hole that serializes as null.
      for (var i = 0; i < item.length; i++) {
        if (blank(item[i])) {
          item[i] = null;
        } else {
          normalize(item[i]);
        }
      }
    }
  }

  void debug(Json item, String draft) {
    final ws = socket = web.WebSocket(service.socket(widget.book ? 'bookSourceDebug' : 'rssSourceDebug').toString());
    debugDraft = draft;
    final search = item['ruleSearch'];
    final defaultKey = search is Json ? search['checkKeyWord'] : null;
    final key = !widget.book ? '' : keyword.text.isNotEmpty ? keyword.text
        : defaultKey is String && defaultKey.isNotEmpty ? defaultKey : '我的';
    ws.onopen = ((web.Event _) {
      if (mounted && socket == ws) ws.send(jsonEncode({'tag': item[url], 'key': key}).toJS);
    }).toJS;
    ws.onmessage = ((web.MessageEvent event) {
      if (!mounted || socket != ws) return;
      log.text += '${(event.data as JSString).toDart}\n';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && logScroll.hasClients) logScroll.jumpTo(logScroll.position.maxScrollExtent);
      });
    }).toJS;
    ws.onerror = ((web.Event _) {
      if (mounted && socket == ws) message('后端连接失败，请检查趣读 Web 服务或者设置其它可用链接');
    }).toJS;
    ws.onclose = ((web.CloseEvent _) {
      if (socket == ws) {
        socket = null;
        debugDraft = null;
      }
    }).toJS;
  }

  Future<void> act(String action, {bool restart = false}) async {
    if (busy) return;
    if (action == '调试源') {
      select('editDebug');
      if (socket != null && !restart && debugDraft == jsonEncode(current)) return;
      socket?.close();
      socket = null;
      debugDraft = null;
      log.clear();
    }
    setState(() {
      busy = true;
      pulling = action == '拉取源';
    });
    try {
      switch (action) {
        case '生成源':
          showEditor(current);
          select('editTab', remember: true);
        case '编辑源':
          final item = parseEditor();
          if (item != null) replace(item);
        case '撤销操作':
          replace({}, undo: true);
        case '清空表单':
        case '清除历史':
          replace(empty());
          showEditor({});
          if (action == '清除历史') storage.setItem('history', '{"new":[],"old":[]}');
          message(action == '清除历史' ? '已清除所有历史记录' : '已清除', success: true);
        case '拉取源':
          final data = await service.request('get${kind}s');
          if (!mounted) return;
          setRows(data);
          select('editList', remember: true);
          message('成功拉取${sources.length}条源', success: true);
        case '推送源':
          select('editList', remember: true);
          if (sources.isEmpty) {
            message('空空如也', info: true);
            return;
          }
          message('正在推送中', info: true);
          final data = await service.request('save${kind}s', sources) as List;
          if (!mounted) return;
          final saved = data.map((v) => v[url] as String).toSet();
          final rejected = [for (final row in sources) if (!saved.contains(row[url])) row[url] as String];
          failedUrls
            ..clear()
            ..addAll(rejected);
          final count = rejected.length;
          final warning = count > 0 ? '\n推送失败的源将用红色字体标注!' : '';
          message('批量推送源到「FunRead」\n共计: ${sources.length} 条\n成功: ${sources.length - count} 条\n失败: $count 条$warning', success: true);
        case '调试源':
        case '保存源':
          final draft = jsonEncode(current);
          final item = jsonDecode(draft) as Json;
          if (action == '保存源') normalize(item);
          if ([name, url].any((key) => item[key] is! String || (item[key] as String).trim().isEmpty) ||
              action == '保存源' && widget.book && item['bookSourceType'] == null) {
            message('请检查<必填>项是否全部填写');
            return;
          }
          await service.request('save$kind', item);
          if (!mounted) return;
          if (action == '调试源') {
            debug(item, draft);
            return;
          }
          // A failed request or edits made while it was pending must leave the draft intact.
          if (jsonEncode(current) == draft) current = formCopy(item);
          failedUrls.remove(item[url]);
          final rows = {for (final row in sources) row[url]: row};
          rows[item[url]] = item;
          sources = rows.values.toList();
          message('源《${item[name]}》已成功保存到「FunRead」', success: true);
        case '主题':
          // Preserve the reader's font and spacing when opened directly without the shelf.
          final wasNight = night;
          await service.loadSettings();
          if (!mounted) return;
          setState(() => service.setTheme(wasNight ? service.day : 6));
          await service.request('saveReadConfig', service.config);
      }
    } catch (e) {
      final reason = e.toString().replaceFirst('Exception: ', '');
      message(switch (action) {
        '推送源' => '批量推送源失败!\nErrorMsg: $reason',
        '保存源' => '源《${current[name]}》保存失败!\nErrorMsg: $reason',
        _ => reason,
      });
    } finally {
      if (mounted) setState(() {
        busy = false;
        pulling = false;
      });
    }
  }

  InputDecoration decoration(String? hint, {double size = 14, bool multiline = false}) => InputDecoration(isDense: true,
    hintText: hint, hintStyle: TextStyle(fontSize: size, color: placeholder),
    hintMaxLines: multiline ? null : 1, maintainHintSize: !multiline,
    contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 11),
    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: line)),
    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: blue)));

  // Element Plus rounds each label up when calculating its left margin,
  // but the label itself retains the fractional width of mixed Latin/CJK text.
  final labelWidths = <Json, double>{};
  late final markerWidth = systemTextMetrics('*', 14, 400).width + 4;
  double labelWidth(Json spec) => labelWidths.putIfAbsent(spec, () =>
    (systemTextMetrics(spec['title'], 14, 400).width + (spec['required'] == true ? markerWidth : 0)).ceilToDouble());

  Widget fieldLabel(Json spec) => Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
    if (spec['required'] == true) SystemLabel('*', 14, const Color(0xfff56c6c), surface, height: 32 / 14),
    SystemLabel(spec['title'], 14, subtle, surface, height: 32 / 14),
  ]);

  Widget field(Json spec, double width) {
    final id = spec['id'] as String;
    final group = spec['namespace'] as String?;
    final nested = group == null ? current : current[group];
    final value = nested is Json ? nested[id] : null;
    void change(Object? v) {
      if (group == null) {
        current[id] = v;
      } else {
        if (current[group] is! Json) current[group] = <String, dynamic>{};
        current[group][id] = v;
      }
    }
    final hint = spec['hint'] as String?;
    final choices = spec['array'] as List?;
    // The original web form uses Boolean(value). Non-empty strings and nonzero numbers are on.
    final enabled = value != null && value != false && value != 0 && value != '';
    late final number = _numberValue(value);
    late final focus = fieldFocus.putIfAbsent(spec, FocusNode.new);
    late final menu = choiceMenus.putIfAbsent(spec, MenuController.new);
    void toggle() => setState(() => change(!enabled));

    // The web form uses native labels linked to the actual input. Clicking one
    // also toggles a switch or opens the chooser, just like clicking its control.
    void activate() {
      if (choices != null) {
        menu.open();
      } else {
        focus.requestFocus();
        if (spec['type'] == 'Boolean') toggle();
      }
    }

    final input = switch (spec['type']) {
      'Boolean' => Semantics(toggled: enabled,
        child: InkWell(focusNode: focus, onTap: toggle, borderRadius: BorderRadius.circular(16),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AnimatedContainer(
            duration: const Duration(milliseconds: 200), curve: Curves.ease,
            width: 40, height: 20, padding: const EdgeInsets.all(2),
            alignment: enabled ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(color: enabled ? blue : line, borderRadius: BorderRadius.circular(10)),
            child: const DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: SizedBox.square(dimension: 16)))))),
      'Array' => SourceChoice(menu: menu, items: choices!.cast<String>(), initial: number, onChanged: change,
        decoration: decoration(null), color: subtle, night: night,
        menuColor: overlay, menuBorder: lightLine, highlight: lightFill),
      'Number' => _SourceNumber(focus: focus,
        title: spec['title'], initial: number, changed: change, decoration: decoration(null),
        color: subtle, fill: lightFill),
      _ => _SourceText(focus: focus, value: value?.toString() ?? '', color: subtle, surface: surface, changed: change,
        hint: hint, size: fieldSizes.putIfAbsent(spec, _SourceTextSize.new),
        decoration: decoration(null, multiline: true).copyWith(contentPadding: const EdgeInsets.fromLTRB(11, 8, 11, 10))),
    };
    return Padding(key: ValueKey('$revision/$section/$group/$id'), padding: const EdgeInsets.only(bottom: 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: width - labelWidth(spec)),
        GestureDetector(excludeFromSemantics: true, behavior: HitTestBehavior.opaque,
          onTap: activate, child: Padding(padding: const EdgeInsets.only(right: 12), child: fieldLabel(spec))),
        Expanded(child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 32),
          child: Align(alignment: Alignment.bottomLeft, heightFactor: 1,
            child: Semantics(container: true, label: spec['title'],
              identifier: spec['type'] == 'Number' ? 'source-number-$id' : null, child: input)))),
      ]));
  }

  Widget strip(Map<String, String> labels, String active, ValueChanged<String> tap) =>
    DecoratedBox(decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 2, color: lightLine))),
      child: SizedBox(height: 40, child: _SourceTabs(labels, active, tap, ink, blue, secondary, surface)));

  static const actions = {
      '推送源': WebIcons.upload, '拉取源': WebIcons.download, '生成源': WebIcons.dArrowRight,
      '编辑源': WebIcons.dArrowLeft, '清空表单': WebIcons.delete, '撤销操作': WebIcons.refreshLeft,
      '清除历史': WebIcons.deleteFilled, '调试源': WebIcons.videoPlay, '保存源': WebIcons.check,
    };

  late final JSFunction shortcut, clearShortcuts;
  final heldKeys = <String, String>{};
  final intercepted = <String>{};
  ValueChanged<List<String>>? capture;
  late List<List<String>> bindings;

  List<List<String>> readBindings() {
    const key = 'funread_web_hotkeys';
    final raw = storage.getItem(key);
    if (raw != null) {
      try {
        final items = jsonDecode(raw);
        if (items is List && items.isNotEmpty) {
          return List.generate(actions.length, (i) => (items[i] as List).cast<String>().toList());
        }
      } catch (_) {
        storage.removeItem(key);
        message('快捷键配置错误');
      }
    }
    return List.generate(actions.length, (_) => <String>[]);
  }

  String bindingKey(String key) => switch (key.toLowerCase()) {
    'control' || 'ctrl' => '⌃', 'alt' || 'option' => '⌥', 'shift' => '⇧',
    'meta' || 'command' || 'cmd' => '⌘', 'escape' => 'esc', ' ' => 'space',
    'arrowup' => 'up', 'arrowdown' => 'down', 'arrowleft' => 'left', 'arrowright' => 'right',
    'delete' => 'del', 'insert' => 'ins', '[' => '{', ']' => '}',
    _ => key.length == 1 ? key.toUpperCase() : key.toLowerCase(),
  };

  String keyId(web.KeyboardEvent event) => event.code.isEmpty ? event.key : event.code;

  // hotkeys-js preserves the order in which the keys went down, including
  // multiple letters. A keypad key can instead be a navigation key with Num Lock off.
  List<String> keys(web.KeyboardEvent event) {
    final key = event.key;
    final code = event.code;
    heldKeys[keyId(event)] = switch (code) {
      _ when code.startsWith('Key') || code.startsWith('Digit') => code.substring(code.length - 1),
      'NumpadDecimal' when event.keyCode == 46 => 'del',
      _ when code.startsWith('Numpad') && key.length == 1 => 'num_${code.substring(6).toLowerCase()}',
      'Backquote' => '`', 'Minus' => '-', 'Equal' => '=', 'BracketLeft' => '{', 'BracketRight' => '}',
      'Backslash' => r'\', 'Semicolon' => ';', 'Quote' => "'", 'Comma' => ',', 'Period' => '.', 'Slash' => '/',
      _ => bindingKey(key),
    };
    return heldKeys.values.toSet().toList();
  }

  @override
  void initState() {
    super.initState();
    if (retained?.book != widget.book) retained = _SourceDraft(widget.book, empty());
    draft = retained!;
    if (draft.output case final output?) {
      text.text = output;
      emptyObject = output.isEmpty;
    }
    jsonFocus.addListener(() {
      if (!mounted || jsonFocus.hasFocus || !jsonEdited) return;
      jsonEdited = false;
      final item = parseEditor();
      if (item != null) showEditor(item);
    });
    // Check persisted bindings as soon as the editor mounts, including
    // when the user never opens the shortcut dialog or presses a key.
    bindings = readBindings();
    shortcut = onShortcut.toJS;
    clearShortcuts = ((web.Event _) {
      heldKeys.clear();
      intercepted.clear();
      releaseButton();
    }).toJS;
    // Web semantics debounces pointer downs while waiting for a DOM click.
    // Paint :active immediately, leaving the actual action to OutlinedButton.
    buttonPress = ((web.PointerEvent event) {
      final target = event.target;
      if (busy || !event.isPrimary || event.button != 0 || pressedButton != null ||
          target == null || !target.isA<web.Element>() || _sourceShortcut != shortcut) return;
      const attr = 'flt-semantics-identifier';
      final id = (target as web.Element).closest('[$attr^="source-tool-"]')?.getAttribute(attr);
      pressedButton = toolbarStates[id]?..update(WidgetState.pressed, true);
    }).toJS;
    buttonRelease = ((web.PointerEvent event) {
      if (event.isPrimary) releaseButton();
    }).toJS;
    web.window.addEventListener('pointerdown', buttonPress);
    web.window.addEventListener('pointerup', buttonRelease);
    web.window.addEventListener('pointercancel', buttonRelease);
    web.window.addEventListener('blur', clearShortcuts);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == true) _sourceShortcut = shortcut;
  }

  void onShortcut(web.KeyboardEvent event) {
    final id = keyId(event);
    if (event.type == 'keyup') {
      heldKeys.remove(id);
      // Avoid sending an unmatched key-up to the engine.
      if (intercepted.remove(id)) event.stopImmediatePropagation();
      return;
    }
    final record = capture;
    if (record == null && ModalRoute.of(context)?.isCurrent != true) return;
    final pressed = keys(event);
    final index = record == null ? bindings.indexWhere((match) => match.isNotEmpty &&
      match.length == pressed.length && match.every((key) => pressed.contains(bindingKey(key)))) : -1;
    if (record == null && index < 0) return;
    intercepted.add(id);
    event.preventDefault();
    event.stopImmediatePropagation();
    if (record != null) {
      record(pressed);
    } else {
      act(actions.keys.elementAt(index));
    }
  }

  Widget shortcutBackdrop(double inset) => IgnorePointer(child: ExcludeFocus(child: ExcludeSemantics(
    child: HtmlElementView.fromTagName(tagName: 'div', key: ValueKey((night, inset)), onElementCreated: (view) {
      final element = view as web.HTMLDivElement;
      // Include the area above the dialog in this layer so the recording
      // notice paints after the dimmed page, even in the canvas renderer.
      element.style
        ..pointerEvents = 'none'
        ..boxSizing = 'border-box'
        ..paddingTop = '${inset}px';
      final panel = web.HTMLDivElement();
      element.appendChild(panel);
      panel.style
        ..height = '100%'
        ..backgroundColor = night ? '#1d1e1f' : 'white'
        ..borderRadius = '4px'
        ..boxShadow = '0 12px 32px 4px rgba(0,0,0,${night ? .36 : .04}), '
          '0 8px 20px rgba(0,0,0,${night ? .72 : .08}), 0 0 0 100vmax rgba(0,0,0,.5)';
    }))));

  static const shortcutKeyStyle = TextStyle(fontSize: 12, height: 14/12, fontWeight: FontWeight.w600,
    fontFamily: 'Noto Mono', fontFamilyFallback: ['Symbols', 'Symbols2', 'Roboto']);

  Widget shortcutKey(String key) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: lightFill,
      border: Border.all(color: line), borderRadius: BorderRadius.circular(5),
      boxShadow: [BoxShadow(color: Color(night ? 0xff636466 : 0xffcdd0d6), offset: const Offset(0, 2))]),
    child: Text(key, style: shortcutKeyStyle.copyWith(color: ink)));

  late final plusWidth = systemTextMetrics('+', 14, 400).width;

  double shortcutWidth(List<String> keys) {
    if (keys.isEmpty) return 28;
    // A word such as "enter" needs more room than a single letter.
    var width = keys.length > 1 ? 28 + plusWidth : 0.0;
    final painter = TextPainter(textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context));
    for (final key in keys) {
      painter.text = TextSpan(text: key, style: shortcutKeyStyle);
      painter.layout();
      width = max(width, painter.width + 16);
    }
    painter.dispose();
    return width;
  }

  Widget shortcutRow(String action, List<String> keys, Widget edit) => LayoutBuilder(builder: (_, box) {
    // As the dialog narrows, shrink the five-em label before wrapping the
    // unset text. Each separator stays with its preceding key when possible.
    const gapAndButton = 14.0 + 78.0;
    final minimum = shortcutWidth(keys);
    final room = max(14 + minimum, box.maxWidth - gapAndButton);
    final label = (room - minimum).clamp(14.0, 70.0).toDouble();
    final value = keys.isEmpty
      ? Padding(padding: const EdgeInsets.all(7), child: SystemLabel('未设置', 14, subtle, Colors.transparent,
          maxWidth: room - label - 14, height: 20/14))
      : Padding(padding: const EdgeInsets.only(top: 9, bottom: 14), child: Wrap(runSpacing: 16, children: [
          for (final (i, key) in keys.indexed) Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            shortcutKey(key),
            if (i + 1 < keys.length) Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SystemLabel('+', 14, subtle, Colors.transparent, height: 20/14)),
          ]),
        ]));
    return OverflowBox(alignment: Alignment.topLeft, fit: OverflowBoxFit.deferToChild,
      minWidth: room + gapAndButton, maxWidth: room + gapAndButton,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: label, child: Padding(padding: const EdgeInsets.only(top: 7),
          child: Align(alignment: Alignment.centerRight, child: SystemLabel(action, 14, subtle,
            Colors.transparent, maxWidth: label, height: 20/14)))),
        const SizedBox(width: 14),
        Expanded(child: value),
        edit,
      ]));
  });

  Future<void> shortcuts() async {
    final draft = readBindings();
    var outside = false;
    Future<void>? dismissed;
    heldKeys.clear();
    try {
      await showDialog<void>(context: context, barrierColor: Colors.transparent, builder: (ctx) {
        dismissed = ModalRoute.of<void>(ctx)?.completed;
        final size = MediaQuery.sizeOf(ctx);
        final inset = size.height * .15;
        final ratio = MediaQuery.devicePixelRatioOf(ctx);
        // The browser snaps painted edges to device pixels but retains
        // fractional CSS coordinates for the buttons and their hit targets.
        double snap(double edge) => (edge * ratio).round() / ratio - edge;
        final left = snap(size.width / 4);
        final right = snap(size.width * .75);
        final disabled = Color(night ? 0xff6c6e72 : 0xffa8abb2);
        return StatefulBuilder(builder: (_, redraw) {
          final enabled = capture == null;
          Widget label(IconData icon, String caption) => Transform.translate(offset: Offset(right, 0),
            child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
              Icon(icon, size: 14),
              SystemLabel(caption, 14, enabled ? subtle : disabled, Colors.transparent, height: 1, weight: 500),
            ]));

          void record(int index) {
            draft[index] = [];
            capture = (pressed) => redraw(() {
              if (pressed.length == 1 && pressed.first == 'esc') {
                capture = null;
              } else {
                draft[index] = pressed;
              }
            });
            notify('按ESC键或者点击空白处结束录入', info: true);
          }

          final controls = Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 3),
                child: LayoutBuilder(builder: (_, box) => SystemLabel(enabled ? '快捷键设置' : '快捷键设置 ',
                  18, ink, Colors.transparent, height: 24/18, maxWidth: box.maxWidth,
                  suffix: enabled ? null : (text: '/ 录入中', size: 14.0, color: subtle))))),
              OutlinedButton(onPressed: !enabled ? null : () {
                storage.setItem('funread_web_hotkeys', jsonEncode(draft));
                bindings = draft;
                Navigator.pop(ctx);
              }, style: OutlinedButton.styleFrom(foregroundColor: subtle, side: BorderSide(color: enabled ? line : lightLine),
                disabledForegroundColor: disabled, padding: EdgeInsets.zero, visualDensity: VisualDensity.standard,
                minimumSize: const Size(80, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: label(WebIcons.circleCheckFilled, '保存')),
            ]),
            const SizedBox(height: 16),
            for (var i = 0; i < draft.length; i++) shortcutRow(actions.keys.elementAt(i), draft[i],
              TextButton(onPressed: !enabled ? null : () => redraw(() => record(i)),
                style: TextButton.styleFrom(foregroundColor: subtle, disabledForegroundColor: disabled,
                  padding: EdgeInsets.zero, visualDensity: VisualDensity.standard,
                  minimumSize: const Size(78, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: label(WebIcons.edit, '编辑'))),
          ]);
          return PopScope<void>(
            canPop: enabled,
            onPopInvokedWithResult: (popped, _) {
              if (!popped) redraw(() => capture = null);
            },
            child: Semantics(namesRoute: true, label: enabled ? '快捷键设置' : '快捷键设置 / 录入中',
              child: Dialog(
                backgroundColor: Colors.transparent, alignment: Alignment.topCenter, elevation: 0,
                insetPadding: EdgeInsets.fromLTRB(12, inset, 12, 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                constraints: BoxConstraints.tightFor(width: size.width / 2),
                child: TapRegion(
                  onTapOutside: (_) => outside = enabled,
                  onTapInside: (_) => outside = false,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(top: -inset, child: Transform.translate(offset: Offset(left, 0),
                      child: shortcutBackdrop(inset))),
                    Material(type: MaterialType.transparency,
                      child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: controls)),
                  ])),
              )),
          );
        });
      });
    } finally {
      dismissNotice();
      capture = null;
      heldKeys.clear();
      // Resizing while recording can move the launcher into a different pane.
      // Save and Escape restore it. A click on the backdrop leaves no button
      // focused once the route's own focus restoration has finished.
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        shortcutsFocus.requestFocus();
        if (outside) {
          await dismissed;
          if (mounted && shortcutsFocus.hasFocus) {
            shortcutsFocus.unfocus();
            (web.document.activeElement as web.HTMLElement?)?.blur();
          }
        }
      }
    }
  }

  Widget actionLabel(IconData icon, String label) => Row(mainAxisSize: MainAxisSize.min, spacing: 6,
    children: [Icon(icon, size: 14), Text(label)]);

  void releaseButton() {
    pressedButton?.update(WidgetState.pressed, false);
    pressedButton = null;
  }

  Widget tools(bool narrow) {
    final buttons = <Widget>[];
    for (final e in {...actions, '快捷键': WebIcons.setting}.entries) {
      final svg = WebIcons.template(e.value);
      final danger = e.key.startsWith('清');
      final debug = e.key == '调试源';
      final save = e.key == '保存源';
      final pale = Color(night ? 0xff1e2845 : 0xffe8f0ff);
      const red = Color(0xfff56c6c);
      final outline = danger ? Color(night ? 0xff854040 : 0xfffab6b6) : Color(night ? 0xff9cb9ff : 0xff70a0ff);
      ({Color ink, Color fill, Color edge}) colors(Set<WidgetState> states) {
        final pressed = states.contains(WidgetState.pressed);
        if (!states.contains(WidgetState.disabled) && (pressed || states.contains(WidgetState.hovered))) {
          if (!danger && !save && !debug) {
            return (ink: blue, fill: pale, edge: pressed ? blue : Color(night ? 0xffbccfff : 0xffa0c0ff));
          }
          final fill = switch ((danger, pressed)) {
            (true, true) => Color(night ? 0xfff78989 : 0xffc45656),
            (true, false) => red,
            (false, true) => Color(night ? 0xff4873e6 : 0xff0d4cc9),
            (false, false) => save ? Color(night ? 0xff7da2ff : 0xff4080ff) : blue,
          };
          return (ink: Colors.white, fill: fill, edge: fill);
        }
        if (danger) return (ink: red, fill: Color(night ? 0xff2b1d1d : 0xfffef0f0), edge: outline);
        if (debug) return (ink: blue, fill: pale, edge: outline);
        if (save) return (ink: Colors.white, fill: blue, edge: blue);
        return (ink: subtle, fill: night && svg != null ? Colors.transparent : surface, edge: line);
      }
      final id = 'source-tool-${e.key}';
      buttons.add(Semantics(identifier: id, child: SizedBox(width: narrow ? null : 108, height: 32, child: OutlinedButton(
        statesController: toolbarStates.putIfAbsent(id, WidgetStatesController.new),
        focusNode: e.key == '快捷键' ? shortcutsFocus : null,
        onPressed: busy ? null : e.key == '快捷键' ? shortcuts : () => act(e.key),
        clipBehavior: Clip.none,
        style: ButtonStyle(
          animationDuration: const Duration(milliseconds: 100),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: narrow && svg == null ? 16 : 0)),
          visualDensity: VisualDensity.standard,
          side: svg == null ? WidgetStateProperty.resolveWith((states) => BorderSide(color: colors(states).edge))
            : const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: svg == null ? WidgetStateProperty.resolveWith((states) => colors(states).fill)
            : const WidgetStatePropertyAll(Colors.transparent),
          foregroundColor: WidgetStateProperty.resolveWith((states) => colors(states).ink),
          backgroundBuilder: svg != null ? null : (_, states, child) => Stack(fit: StackFit.passthrough, clipBehavior: Clip.none,
            children: [child!, if (states.contains(WidgetState.focused)) Positioned.fill(
              child: _focusRing('source-tool-focus', outline))]),
          foregroundBuilder: (_, states, icon) {
            final palette = colors(states);
            if (svg != null) {
              return SystemLabel(e.key, 14, palette.ink, palette.fill, width: narrow ? null : 108,
                height: 1, weight: 500, transition: 'color .1s, background-color .1s, border-color .1s',
                panel: (icon: svg, border: palette.edge, surface: surface,
                  outline: states.contains(WidgetState.focused) ? outline : null));
            }
            return Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
              icon!, SystemLabel(e.key, 14, palette.ink, palette.fill, height: 20 / 14, weight: 500,
                transition: 'color .1s, background-color .1s'),
            ]);
          }),
        child: Icon(e.value, size: 14),
      ))));
    }
    final group = Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: buttons);
    if (narrow) return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: group);
    return Container(width: 128, padding: const EdgeInsets.only(top: 1),
      child: Center(child: SingleChildScrollView(child: group)));
  }

  void setRows(Object? data) {
    if (data is! List || data.any((row) => row is! Json || row[url] is! String || row[name] is! String)) {
      throw const FormatException('上传的源格式错误');
    }
    sources = data.cast<Json>().toList();
    failedUrls.clear();
  }

  void importFile() {
    final input = web.HTMLInputElement()..type = 'file'..accept = '.json,.txt';
    void readFile(web.Event _) async {
      final file = input.files?.item(0);
      input.remove();
      if (file == null) return;
      try {
        final contents = (await file.text().toDart).toDart;
        if (mounted) setState(() => setRows(jsonDecode(contents)));
      } catch (e) {
        message('上传的源格式错误: $e');
      }
    }
    input.onchange = readFile.toJS;
    input.oncancel = ((web.Event _) => input.remove()).toJS;
    input.setAttribute('hidden', '');
    web.document.body!.appendChild(input);
    input.click();
  }

  void exportFile(List<Json> items) {
    final time = DateTime.now().toIso8601String();
    final stamp = time.substring(0, 4) + time.substring(8, 10) + time.substring(11, 19).replaceAll(':', '');
    final content = pretty.convert(items);
    final blob = web.Blob([content.toJS].toJS, web.BlobPropertyBag(type: 'application/json'));
    final objectUrl = web.URL.createObjectURL(blob);
    try {
      web.HTMLAnchorElement()..download = '${kind}_$stamp.json'..href = objectUrl..click();
    } finally {
      web.URL.revokeObjectURL(objectUrl);
    }
  }

  Future<void> deleteRows(List<Json> items) async {
    final urls = items.map((row) => row[url]).toSet();
    setState(() => busy = true);
    try {
      await service.request('delete${kind}s', items);
      if (!mounted) return;
      sources.removeWhere((row) => urls.contains(row[url]));
      failedUrls.removeAll(urls);
      selected.removeAll(urls);
    } catch (e) {
      message(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration searchDecoration(String hint) => decoration(hint).copyWith(
    prefixIcon: Icon(WebIcons.search, size: 14, color: placeholder),
    prefixIconConstraints: const BoxConstraints.tightFor(width: 34, height: 32),
    contentPadding: EdgeInsets.zero);

  Widget panel({double? stackedHeight}) {
    // The desktop columns share a fixed height. In the stacked view only the
    // editor, debug log and populated list reserve a viewport-relative height.
    Widget pane({required Widget child, double? inset}) {
      if (stackedHeight == null) return Expanded(child: child);
      return inset == null ? child : SizedBox(height: stackedHeight - inset, child: child);
    }

    Widget output({required Widget child, required double inset}) {
      final key = tab;
      final height = outputHeights[key] ?? (stackedHeight == null ? null : stackedHeight - inset);
      return Align(alignment: Alignment.topCenter, heightFactor: 1,
        child: _ResizeArea(minimum: 30, resized: (value) => setState(() => outputHeights[key] = value),
          child: SizedBox(height: height, child: child)));
    }

    if (tab == 'editList') {
      final rows = sources.where((row) => ['Name', 'Url', 'Group', 'Comment'].any(
        (suffix) => (row['$prefix$suffix'] ?? '').toString().contains(filter))).toList();
      final visible = {for (final row in rows) row[url]: row};
      final checked = [for (final address in selected) if (visible.containsKey(address)) visible[address]!];
      Widget action(String label, IconData icon, VoidCallback? onPressed, {bool danger = false}) {
        const red = Color(0xfff56c6c);
        return SizedBox(width: 80, height: 32, child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero, visualDensity: VisualDensity.standard,
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, letterSpacing: 0),
            side: BorderSide(color: danger ? Colors.transparent : onPressed == null ? lightLine : line),
            backgroundColor: danger ? red : surface,
            disabledBackgroundColor: danger ? Color(night ? 0xff854040 : 0xfffab6b6) : surface,
            foregroundColor: danger ? Colors.white : subtle,
            disabledForegroundColor: night ? const Color(0x80ffffff) : danger ? Colors.white : placeholder),
          child: actionLabel(icon, label)));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(height: 32, child: TextFormField(initialValue: filter,
          decoration: searchDecoration('筛选源'),
          style: TextStyle(color: subtle, fontSize: 14),
          onChanged: (v) => setState(() => session.filter = v))),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          action('打开', WebIcons.folder, busy ? null : importFile),
          action('导出', WebIcons.download, rows.isEmpty ? null : () => exportFile(selected.isEmpty ? rows : checked)),
          action('删除', WebIcons.delete, busy || checked.isEmpty ? null : () => deleteRows(checked), danger: true),
          action('清空', WebIcons.delete, busy || sources.isEmpty ? null : () => setState(() {
            lists[!widget.book]!.clear();
            failures[!widget.book]!.clear();
            selected.clear();
            setRows([]);
          }), danger: true),
        ]),
        const SizedBox(height: 4),
        Text(['共 ${sources.length} 条源', if (filter.isNotEmpty) '匹配 ${rows.length} 条',
          if (checked.isNotEmpty) '已选 ${checked.length} 条'].join(' · '), style: TextStyle(color: secondary, fontSize: 12, height: smallLabelHeight)),
        const SizedBox(height: 4),
        pane(inset: rows.isEmpty ? null : 190, child: rows.isEmpty
          ? EmptyState(sources.isEmpty ? '暂无源，点击「拉取源」或「打开」导入' : '未找到匹配的源', night: night, width: 72)
          : ListView.builder(itemCount: rows.length, itemBuilder: (_, i) {
          final row = rows[i];
          final address = row[url] as String;
          final title = row[name] as String;
          final editing = address == current[url];
          final marked = selected.contains(address);
          final failed = failedUrls.contains(address);
          final tint = failed ? const Color(0xfff56c6c) : blue;
          void toggle() => setState(() {
            if (!selected.add(address)) selected.remove(address);
          });
          void edit() => setState(() {
            current = formCopy(row);
            fieldSizes.clear();
            revision++;
          });
          return Container(height: 40, margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(color: editing ? Color(night ? 0xff1e2845 : 0xffe8f0ff) : null,
              borderRadius: BorderRadius.circular(4), border: Border.all(
                color: editing ? blue : marked || failed ? tint : line)),
            padding: const EdgeInsets.only(right: 19),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: Semantics(container: true, enabled: true, checked: marked, label: '$title $address', onTap: toggle,
                excludeSemantics: true, child: InkWell(onTap: toggle, child: Row(children: [
                  const SizedBox(width: 11),
                  Container(width: 14, height: 14, decoration: BoxDecoration(
                    color: marked ? tint : surface, border: Border.all(color: marked ? tint : line),
                    borderRadius: BorderRadius.circular(2)),
                    child: marked ? const Icon(Icons.check, color: Colors.white, size: 11) : null),
                  const SizedBox(width: 8),
                  Expanded(child: BrowserTitle(title,
                    child: Text(title, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: marked || failed ? tint : subtle,
                        fontFamilyFallback: const ['Emoji'])))),
                ])))),
              Semantics(container: true, excludeSemantics: true, button: true, label: '编辑 $title', onTap: edit,
                child: Center(child: SizedBox(width: 44, height: 32, child: IconButton(
                  icon: Icon(WebIcons.edit, size: 14, color: subtle), onPressed: edit)))),
            ]));
        })),
      ]);
    }
    if (tab == 'editDebug') return Column(children: [
      if (widget.book) ...[
        SizedBox(height: 32, child: TextField(controller: keyword, decoration: searchDecoration('搜索书名、作者'),
          onChanged: (value) => session.keyword = value,
          style: TextStyle(fontSize: 14, color: subtle), onSubmitted: (_) => act('调试源', restart: true))),
        const SizedBox(height: 4),
      ],
      pane(child: output(inset: 150, child: ValueListenableBuilder(
        valueListenable: log,
        // The web engine leaves an unfocused read-only textarea empty in Chrome's accessibility tree.
        builder: (_, value, child) => Semantics(container: true, explicitChildNodes: true,
          liveRegion: true, label: value.text, child: child),
        child: TextField(controller: log, scrollController: logScroll, expands: true,
          readOnly: true, minLines: null, maxLines: null, textAlignVertical: TextAlignVertical.top,
          style: codeStyle, decoration: decoration('这里用于输出调试信息', size: 13)
            .copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5))),
      ))),
      // SourceDebug.vue gives both log panes the same height, even without the book search bar.
      if (stackedHeight == null && !outputHeights.containsKey(tab)) SizedBox(height: widget.book ? 4 : 40),
    ]);
    if (tab == 'editHelp') {
      const links = {
        'appHelp': 'APP帮助文档', 'ruleHelp': '书源制作教程', 'jsHelp': 'js变量和函数',
        'xpathHelp': 'xpath语法教程', 'regexHelp': '正则表达式教程', 'txtTocRuleHelp': 'txt目录正则说明',
        'debugHelp': '书源调试说明', 'httpTTSHelp': '在线朗读规则', 'webDavBookHelp': 'WebDav书籍简明使用教程',
        'webDavHelp': 'WebDav备份教程', 'regexr': '正则表达式在线验证工具',
      };
      String linkUrl(String topic) => topic == 'regexr' ? 'https://regexr-cn.com/' : 'help/$topic.html';
      Widget helpLink(String topic, String label) {
        final active = hoveredLink == topic;
        final color = active ? blue : subtle;
        final url = linkUrl(topic);
        return Semantics(container: true, link: true, linkUrl: Uri.parse(url), child: InkWell(
          hoverColor: Colors.transparent,
          onHover: (value) => setState(() => hoveredLink = value ? topic : null),
          onTap: () => openBrowserTab(url),
          child: DecoratedBox(decoration: BoxDecoration(border: active ? Border(bottom: BorderSide(color: color)) : null),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(WebIcons.link, size: 14, color: color),
                Flexible(child: LayoutBuilder(builder: (_, size) =>
                  SystemLabel(label, 14, color, surface, weight: 500, maxWidth: size.maxWidth))),
              ])))));
      }
      const hints = {
        r'^$()[]{}.?+*|': '这些是 Java 正则特殊符号，匹配需转义',
        '(?s)': '前缀表示跨行解析', '(?m)': '前缀表示逐行匹配', '(?i)': '前缀表示忽略大小写',
      };
      return ListView(shrinkWrap: stackedHeight != null, primary: false,
        physics: stackedHeight == null ? null : const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6), children: [
        for (final entry in links.entries) Padding(padding: const EdgeInsets.only(bottom: 8),
          child: Align(alignment: Alignment.centerLeft, child: helpLink(entry.key, entry.value))),
        Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: lightFill,
            border: Border.all(color: divider), borderRadius: BorderRadius.circular(10)),
          child: SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            Padding(padding: const EdgeInsets.only(bottom: 2),
              child: Text('常用正则提示', style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w600))),
            for (final tip in hints.entries) Text.rich(TextSpan(children: [
              WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(tip.key, style: codeStyle.copyWith(fontSize: 14, height: 16/14)))),
              TextSpan(text: ' ${tip.value}'),
            ]), style: TextStyle(color: subtle, fontSize: 14, height: 24/14)),
          ]))),
      ]);
    }
    final editor = output(inset: 110, child: TextField(controller: text, focusNode: jsonFocus, expands: true, minLines: null, maxLines: null,
      onChanged: (_) {
        jsonEdited = true;
        emptyObject = false;
      },
      textAlignVertical: TextAlignVertical.top, style: codeStyle,
      decoration: decoration("这里输出序列化的JSON数据,可直接导入'FunRead'APP", size: 13, multiline: true)
        .copyWith(contentPadding: const EdgeInsets.fromLTRB(11, 7, 11, 5))));
    return Padding(padding: EdgeInsets.only(bottom: stackedHeight == null ? 0 : 4), child: editor);
  }

  static final _brandWidth = systemTextMetrics('趣读', 17, 700, serif: true).width;
  static final _slashWidth = systemTextMetrics('/', 16, 400).width;
  late final _headingWidth = systemTextMetrics(title, 14, 600).width;
  late final _bookWidth = systemTextMetrics('书源', 12, widget.book ? 600 : 500).width;
  late final _rssWidth = systemTextMetrics('订阅源', 12, widget.book ? 500 : 600).width;

  Widget header(double width) {
    // SourceEditor.vue shrinks the brand, title and mode switch in proportion
    // to their intrinsic widths. Gaps, padding and the theme button stay fixed.
    const headerPadding = 40, toggleWidth = 24, gaps = 38, switchPadding = 4, tabPadding = 40;
    final room = width - headerPadding - toggleWidth - gaps - switchPadding - _slashWidth;
    final switchWidth = _bookWidth + _rssWidth + tabPadding;
    final scale = min(1.0, room / (_brandWidth + _headingWidth + switchWidth));
    // Each CJK label keeps at least one character, even after wrapping.
    final modes = max(tabPadding + _bookWidth / 2 + _rssWidth / 3, switchWidth * scale);
    final brand = max(_brandWidth / 2, _brandWidth * min(1.0, (room - modes) / (_brandWidth + _headingWidth)));
    final heading = max(_headingWidth / title.length, min(_headingWidth, room - modes - brand));
    final bookWidth = max(_bookWidth / 2, (modes - tabPadding) * _bookWidth / (_bookWidth + _rssWidth));
    final rssWidth = max(_rssWidth / 3, modes - tabPadding - bookWidth);
    return Container(height: 49, padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: divider))),
      child: Stack(fit: StackFit.expand, children: [
        OverflowBox(alignment: Alignment.centerLeft, minWidth: 0, minHeight: 0,
          maxWidth: double.infinity, maxHeight: double.infinity,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Semantics(link: true, linkUrl: Uri.parse('#/'), child: InkWell(hoverColor: Colors.transparent,
              onHover: (value) => setState(() => hoveredLink = value ? '/' : null),
              onTap: () {
                if (modifiedLink) return;
                final navigator = Navigator.of(context);
                var shelf = false;
                navigator.popUntil((route) {
                  shelf = route.settings.name == '/';
                  return shelf || route.isFirst;
                });
                if (!shelf) navigator.pushNamed('/');
              },
              child: SystemLabel('趣读', 17, hoveredLink == '/' ? blue : Color(night ? 0xffe5e7eb : 0xff1f2329),
                surface, serif: true, weight: 700, width: brand))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SystemLabel('/', 16, placeholder, surface, height: 1.5)),
            SystemLabel(title, 14, ink, surface, weight: 600, width: heading),
            const SizedBox(width: 18),
            Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(
              color: lightFill, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final book in [true, false]) DecoratedBox(decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: book == widget.book ? const [BoxShadow(color: Color(0x14000000), offset: Offset(0, 1), blurRadius: 3)] : null),
                  child: BrowserLink(book ? '#/bookSource' : '#/rssSource',
                    child: TextButton(onPressed: () {
                      if (!modifiedLink && book != widget.book) {
                        Navigator.pushReplacementNamed(context, book ? '/bookSource' : '/rssSource',
                          arguments: session);
                      }
                    }, style: TextButton.styleFrom(visualDensity: VisualDensity.standard,
                      minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: book == widget.book ? surface : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))).copyWith(
                        overlayColor: WidgetStateProperty.resolveWith((states) =>
                          states.contains(WidgetState.hovered) ? Colors.transparent : null)),
                      child: SystemLabel(book ? '书源' : '订阅源', 12, book == widget.book ? blue : secondary,
                        book == widget.book ? surface : lightFill, weight: book == widget.book ? 600 : 500,
                        width: book ? bookWidth : rssWidth)))),
              ])),
          ])),
        Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(top: 2),
          child: DecoratedBox(decoration: BoxDecoration(color: surface, shape: BoxShape.circle, border: Border.all(color: line)),
            child: BrowserTitle(night ? '切换浅色模式' : '切换深色模式', label: true,
              child: IconButton(onPressed: () => act('主题'), padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                icon: Icon(night ? WebIcons.sunny : WebIcons.moon, size: 12, color: subtle)))))),
      ]));
  }

  Widget editor() {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width <= 900;
    // One widget tree keeps the focused textarea and its native selection in
    // place when changing orientation. Stacked panes use their natural height.
    final flex = narrow ? 0 : 1;
    final form = FutureBuilder<Json>(future: schema, builder: (_, snap) {
      if (snap.hasError) return Text('${snap.error}');
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final groups = snap.requireData;
      final fields = (groups[section]['children'] as List).cast<Json>();
      final width = fields.map(labelWidth).fold<double>(0, max);
      // Element Plus puts the fields before the selected tab in keyboard order
      // even though it displays the tab strip above them.
      Widget tabbed(Widget header, Widget contents, {int flex = 1}) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FocusTraversalOrder(order: const NumericFocusOrder(2), child: header),
          Expanded(flex: flex, child: FocusTraversalOrder(order: const NumericFocusOrder(1), child: contents)),
        ]);
      final left = tabbed(
        strip({for (final g in groups.entries) g.key: g.value['name']}, section,
          (key) => setState(() => section = key)),
        ListView(key: ValueKey(section), padding: const EdgeInsets.fromLTRB(0, 14, 5, 0),
          children: [for (final spec in fields) field(spec, width)]),
      );
      // Leave at least 360px below the header when a mobile keyboard opens.
      final height = narrow ? max(409.0, size.height) : null;
      final bottom = narrow || outputHeights.containsKey(tab) ? 0.0 : 17.0;
      final right = tabbed(strip(tabs, tab, select),
        Padding(padding: EdgeInsets.only(top: 4, bottom: bottom), child: panel(stackedHeight: height)), flex: flex);
      // Keep each pane together in accessibility traversal order as it moves.
      Widget pane(Widget child) => FocusTraversalGroup(
        policy: OrderedTraversalPolicy(secondary: WidgetOrderTraversalPolicy()),
        child: Semantics(container: true, explicitChildNodes: true, child: child));
      return Padding(padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 20),
        child: Flex(direction: narrow ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: flex, child: SizedBox(height: height == null ? null : height - 51, child: pane(left))),
            pane(tools(narrow)),
            Expanded(flex: flex, child: pane(right)),
          ]));
    });
    final page = Column(children: [
      header(size.width),
      Expanded(flex: flex, child: form),
    ]);
    return SingleChildScrollView(physics: const _SourceScrollPhysics(),
      child: SizedBox(height: narrow ? null : size.height, child: page));
  }

  @override
  Widget build(BuildContext context) => Title(title: title, color: ink,
    child: Scaffold(backgroundColor: surface,
      body: SafeArea(child: Stack(fit: StackFit.expand, children: [
        editor(),
        if (notices.isNotEmpty || pulling) IgnorePointer(ignoring: !pulling,
          child: Align(alignment: Alignment.topCenter,
            child: SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ...notices,
                if (pulling) noticeBox('加载中……', info: true, onClose: () => setState(() => pulling = false)),
              ])))),
      ]))));
}

Widget _focusRing(String name, Color color) => IgnorePointer(child: ExcludeSemantics(child: ExcludeFocus(
  child: HtmlElementView.fromTagName(tagName: 'div', key: ValueKey(color), onElementCreated: (view) {
    (view as web.HTMLDivElement)
      ..className = name
      ..style.pointerEvents = 'none'
      ..style.color = '#${color.toARGB32().toRadixString(16).substring(2)}';
  }))));

// Horizontal tab headers show one page of labels at a time on narrow screens.
// Both the form and the output pane keep their own scroll position.
class _SourceTabs extends StatefulWidget {
  const _SourceTabs(this.labels, this.active, this.select, this.ink, this.accent, this.secondary, this.surface);
  final Map<String, String> labels;
  final String active;
  final ValueChanged<String> select;
  final Color ink, accent, secondary, surface;

  @override
  State<_SourceTabs> createState() => _SourceTabsState();
}

class _SourceTabsState extends State<_SourceTabs> {
  final scroll = ScrollController(keepScrollOffset: false);
  final nodes = <String, FocusNode>{};
  bool overflow = false;
  bool measured = false;
  String? hovered;
  static const duration = Duration(milliseconds: 300);
  static const arrowWidth = 20.0;

  @override
  void dispose() {
    scroll.dispose();
    for (final node in nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(_SourceTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    // Dropping a focused tab would otherwise restore the last form field
    // even when a shortcut just switched the other pane to the JSON editor.
    nodes[oldWidget.active]?.unfocus();
    if (overflow) {
      final keys = widget.labels.keys.toList();
      reveal(keys.indexOf(widget.active) > keys.indexOf(oldWidget.active));
    }
  }

  void reveal(bool forward) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final tab = nodes[widget.active]?.context?.findRenderObject();
      if (tab == null || !tab.attached) return;
      scroll.position.ensureVisible(tab, duration: duration, curve: Curves.ease,
        alignmentPolicy: forward ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  void choose(String key) {
    if (key == widget.active) {
      // A delayed request here would steal focus back after a quick Tab.
      nodes[key]?.requestFocus();
      return;
    }
    widget.select(key);
    // Only the active tab is focusable. Wait until its node has been attached.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active == key) nodes[key]?.requestFocus();
    });
  }

  void move(int step) {
    final keys = widget.labels.keys.toList();
    choose(keys[(keys.indexOf(widget.active) + step) % keys.length]);
  }

  Widget arrow(int step) => Semantics(button: true, label: step < 0 ? '上一个标签' : '下一个标签',
    child: InkWell(canRequestFocus: false, onTap: () {
      final position = scroll.position;
      final page = position.pixels + position.viewportDimension * step;
      final target = page.clamp(0.0, position.maxScrollExtent).toDouble();
      if (target != position.pixels) scroll.animateTo(target, duration: duration, curve: Curves.ease);
    }, child: SizedBox(width: arrowWidth, height: 40, child: Center(child: RotatedBox(
      quarterTurns: step < 0 ? 1 : 3, child: Icon(WebIcons.arrowDown, color: widget.secondary, size: 12))))));

  @override
  Widget build(BuildContext context) {
    final keys = widget.labels.keys;
    Widget tab(String key) {
      final active = widget.active == key;
      final node = nodes.putIfAbsent(key, FocusNode.new);
      // Recreate the semantic element on deselection so the previous tab
      // does not retain Flutter web's tabindex="0".
      return Semantics(key: ValueKey((key, active)), role: SemanticsRole.tab, selected: active,
        child: InkWell(focusNode: node, canRequestFocus: active, onTap: () => choose(key),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          onHover: (value) => setState(() => hovered = value ? key : null),
          onFocusChange: (_) => setState(() {}),
          child: Stack(fit: StackFit.passthrough, children: [
            Padding(padding: EdgeInsets.only(left: key == keys.first ? 0 : 20, right: key == keys.last ? 0 : 20),
              child: Container(alignment: Alignment.center,
                foregroundDecoration: active ? BoxDecoration(border: Border(bottom: BorderSide(color: widget.accent, width: 2))) : null,
                child: SystemLabel(widget.labels[key]!, 14, active || hovered == key ? widget.accent : widget.ink,
                  widget.surface, weight: 500))),
            if (node.hasFocus) Positioned.fill(child: _focusRing('source-tab-focus', widget.accent)),
          ])));
    }
    return Row(children: [
      if (overflow) arrow(-1),
      Expanded(child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notice) {
          // Measure the space still available between the page arrows. A resize
          // preserves the current offset, while an initial selection is revealed.
          final needed = notice.metrics.maxScrollExtent > .5;
          if (needed != overflow) setState(() => overflow = needed);
          if (needed && !measured) reveal(true);
          measured = true;
          return false;
        },
        child: CallbackShortcuts(bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => move(-1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => move(1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
        }, child: SingleChildScrollView(controller: scroll, scrollDirection: Axis.horizontal,
          child: Semantics(role: SemanticsRole.tabBar, container: true, explicitChildNodes: true,
            child: Row(children: keys.map(tab).toList())))))),
      if (overflow) arrow(1),
    ]);
  }
}

// A tab or an offscreen row can be unmounted while the source stays open.
class _SourceTextSize {
  double? height;
  double? viewportWidth;
  double? contentHeight;
}

class _SourceText extends StatefulWidget {
  const _SourceText({required this.focus, required this.value, required this.color, required this.changed,
    required this.decoration, required this.size, required this.surface, this.hint});
  final FocusNode focus;
  final _SourceTextSize size;
  final String value;
  final String? hint;
  final Color color, surface;
  final ValueChanged<String> changed;
  final InputDecoration decoration;
  @override
  State<_SourceText> createState() => _SourceTextState();
}

class _SourceTextState extends State<_SourceText> {
  _SourceTextSize get size => widget.size;

  TextStyle get style => TextStyle(fontSize: 14, height: 1.5, color: widget.color);
  String? get wrappedHint => widget.hint?.replaceAll('://', '://\u2060');

  int rows(double height) {
    final lineHeight = MediaQuery.textScalerOf(context).scale(14) * 1.5;
    return max(1, (height / lineHeight).floor());
  }

  void measureContent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && size.height == null) size.contentHeight = context.size?.height;
    });
  }

  // Only a change of line count cancels a manual resize. Measure before
  // changing constraints to avoid flashing the default height on each key.
  bool keepHeight(String value) {
    final natural = size.contentHeight;
    if (natural == null || natural == size.height) return false;
    final count = rows(natural);
    final painter = TextPainter(
      text: TextSpan(text: value.isEmpty ? wrappedHint ?? ' ' : value, style: style),
      textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context),
      maxLines: count);
    painter.layout(maxWidth: max(0, context.size!.width - widget.decoration.contentPadding!.horizontal));
    final same = !painter.didExceedMaxLines && painter.computeLineMetrics().length == count;
    painter.dispose();
    return same;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.sizeOf(context).width;
    if (size.viewportWidth == null) {
      measureContent();
    } else if (width != size.viewportWidth) {
      size.height ??= size.contentHeight;
    }
    size.viewportWidth = width;
  }

  InputDecoration decoration(double width) {
    final hint = widget.hint;
    if (hint == null) return widget.decoration;
    // Match the browser's line breaks and placeholder baseline when the
    // textarea grows automatically. A manual resize clips to whole lines.
    if (size.height == null) {
      return widget.decoration.copyWith(hint: Transform.translate(offset: const Offset(0, 1),
        child: SystemLabel(hint, 14, widget.decoration.hintStyle!.color!,
          widget.surface, preWrap: true, height: 1.5,
          maxWidth: max(0.0, width - widget.decoration.contentPadding!.horizontal))));
    }
    return widget.decoration.copyWith(hint: Text(wrappedHint!,
      semanticsLabel: hint, style: widget.decoration.hintStyle?.copyWith(height: 1.5),
      maxLines: rows(size.height!), overflow: TextOverflow.clip));
  }

  @override
  Widget build(BuildContext context) => _ResizeArea(minimum: 31, resized: (value) => setState(() => size.height = value),
    child: LayoutBuilder(builder: (_, constraints) => SizedBox(height: size.height, child: TextFormField(
      focusNode: widget.focus, initialValue: widget.value, maxLines: null, expands: size.height != null, textAlignVertical: TextAlignVertical.top,
      keyboardType: TextInputType.multiline, decoration: decoration(constraints.maxWidth),
      style: style,
      onChanged: (value) {
        if (size.height != null && !keepHeight(value)) setState(() => size.height = null);
        if (size.height == null) measureContent();
        widget.changed(value);
      }))));
}

class _ResizeArea extends StatefulWidget {
  const _ResizeArea({required this.minimum, required this.resized, required this.child});
  final double minimum;
  final ValueChanged<double> resized;
  final Widget child;

  @override
  State<_ResizeArea> createState() => _ResizeAreaState();
}

class _ResizeAreaState extends State<_ResizeArea> {
  double origin = 0;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.passthrough, children: [
    widget.child,
    Positioned(right: 0, bottom: 0, child: MouseRegion(cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true,
        onVerticalDragDown: (event) => origin = context.size!.height - event.globalPosition.dy,
        onVerticalDragUpdate: (event) =>
          widget.resized((origin + event.globalPosition.dy).clamp(widget.minimum, double.infinity).toDouble()),
        child: const CustomPaint(size: Size.square(12), painter: _ResizeGrip())))),
  ]);
}

class _ResizeGrip extends CustomPainter {
  const _ResizeGrip();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff808080)..strokeWidth = 1;
    for (final inset in [5.0, 8.0]) {
      canvas.drawLine(Offset(size.width - inset, size.height - 2),
        Offset(size.width - 2, size.height - inset), paint);
    }
  }

  @override
  bool shouldRepaint(_ResizeGrip oldDelegate) => false;
}

class _SourceNumber extends StatefulWidget {
  const _SourceNumber({required this.focus, required this.title, required this.initial, required this.changed,
    required this.decoration, required this.color, required this.fill});
  final FocusNode focus;
  final String title;
  final num? initial;
  final ValueChanged<num> changed;
  final InputDecoration decoration;
  final Color color, fill;

  @override
  State<_SourceNumber> createState() => _SourceNumberState();
}

class _SourceNumberState extends State<_SourceNumber> {
  late final input = TextEditingController(text: widget.initial == null ? null : display(widget.initial!));
  bool edited = false;
  Timer? repeat;
  ValueChanged<Duration>? finishRepeat;
  int? pointer;

  String display(num value) => value <= 0 ? '0' : value.toString();
  num get value {
    final parsed = _numberValue(input.text);
    return parsed == null || parsed < 0 ? 0 : parsed;
  }
  bool get canDecrease => input.text.isEmpty || value > 0;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(commitOnBlur);
  }

  void commitOnBlur() {
    if (!mounted || widget.focus.hasFocus || !edited) return;
    edited = false;
    setState(() => input.text = display(value));
  }

  @override
  void dispose() {
    repeat?.cancel();
    widget.focus.removeListener(commitOnBlur);
    input.dispose();
    super.dispose();
  }

  // As in the web editor, step on press and repeat while the mouse is held,
  // including when the pointer leaves the button before it is released.
  void press(PointerDownEvent event, int delta) {
    if (event.buttons != kPrimaryButton || pointer != null) return;
    pointer = event.pointer;
    step(delta);
    const delay = Duration(milliseconds: 600);
    const interval = Duration(milliseconds: 100);
    final start = event.timeStamp;
    var repeated = 0;
    // A busy frame may delay timer callbacks. Apply each interval only once,
    // using the pointer timestamps to account for any missed ticks on release.
    void advance(Duration elapsed) {
      final count = (elapsed - delay).inMilliseconds ~/ interval.inMilliseconds;
      if (count <= repeated) return;
      step(delta * (count - repeated));
      repeated = count;
    }
    repeat = Timer.periodic(interval, (timer) => advance(interval * timer.tick));
    finishRepeat = (end) => advance(end - start);
  }

  void release(PointerEvent event) {
    if (event.pointer != pointer) return;
    repeat?.cancel();
    if (mounted && event is PointerUpEvent) finishRepeat?.call(event.timeStamp);
    finishRepeat = null;
    // Ignore the pointer's tap until its up event has finished dispatching.
    scheduleMicrotask(() => pointer = null);
  }

  void step(int delta) {
    if (delta < 0 && !canDecrease) return;
    final current = value;
    // Keep the decimal precision of the input when stepping, e.g. 1.1 minus 1.
    final parts = current.toString().split('.');
    final decimals = parts.length == 2 ? parts.last.length : 0;
    final next = current + delta;
    final rounded = decimals <= 20 ? num.parse(next.toStringAsFixed(decimals)) : next;
    setState(() => input.text = display(rounded));
    widget.changed(value);
  }

  @override
  Widget build(BuildContext context) {
    const bounds = BoxConstraints.tightFor(width: 34, height: 32);
    final edge = widget.decoration.enabledBorder!.borderSide;
    Widget button(int delta) {
      final label = '${delta < 0 ? '减小' : '增大'}${widget.title}';
      final tap = delta < 0 && !canDecrease ? null : () => step(delta);
      final decrease = delta < 0;
      const corner = Radius.circular(3);
      return Semantics(button: true, container: true, enabled: tap != null, label: label,
        excludeSemantics: true, onTap: tap, child: Padding(
          padding: EdgeInsets.fromLTRB(decrease ? 1 : 0, 1, decrease ? 0 : 1, 1),
          child: Material(color: widget.fill, clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.horizontal(left: decrease ? corner : Radius.zero, right: decrease ? Radius.zero : corner),
            child: Listener(onPointerDown: tap == null ? null : (event) => press(event, delta),
              onPointerUp: release, onPointerCancel: release,
              // The spin field is one Tab stop. Its arrow keys and the
              // accessible increase/decrease actions use the same step logic.
              child: InkWell(canRequestFocus: false, onTap: tap == null ? null : () { if (pointer == null) tap(); },
                child: DecoratedBox(
                  decoration: BoxDecoration(border: decrease ? Border(right: edge) : Border(left: edge)),
                  child: Icon(decrease ? WebIcons.minus : WebIcons.plus, size: 14, color: tap == null ? edge.color : widget.color)))))));
    }
    return SizedBox(width: 150, height: 32, child: CallbackShortcuts(bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => step(1),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => step(-1),
    }, child: TextField(controller: input, focusNode: widget.focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.eE+-]'))],
      textAlign: TextAlign.center, style: TextStyle(color: widget.color, fontSize: 14),
      decoration: widget.decoration.copyWith(contentPadding: EdgeInsets.zero,
        prefixIcon: button(-1), prefixIconConstraints: bounds, suffixIcon: button(1), suffixIconConstraints: bounds),
      onChanged: (_) => setState(() {
        edited = true;
        widget.changed(value);
      }))));
  }
}
