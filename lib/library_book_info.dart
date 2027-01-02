import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'app_labels.dart';
import 'book_info.dart';
import 'change_cover.dart';
import 'change_source.dart' show SourcePick;
import 'library_contents.dart';
import 'library_offline.dart' show privateBookFile, updateOnlineDirectory;
import 'library_sources.dart' show editSourceVariable, editVariable;
import 'local_book_files.dart' show bookFileSize;
import 'pdf_chapters.dart';
import 'diagnostics.dart';
import 'logs.dart' show DiagnosticLog;
import 'reader_theme.dart';
import 'source_login.dart';
import 'source_reader.dart';
import 'web_file.dart';

Future<bool?> confirmRemoveBook(BuildContext context, Map colors, {required bool privateCopy, int count = 1}) {
  var removeFile = false;
  return showDialog<bool>(
    context: context,
    barrierColor: const Color(0x99000000),
    builder: (dialog) => StatefulBuilder(builder: (_, update) => readerAlert(
      colors, context.label('draw', '提醒'),
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(count > 1 ? '确定将选中的 $count 本书移出书架？' : context.label('sure_del', '是否确认删除？')),
        if (privateCopy) CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(context.label('delete_book_file', '删除源文件')),
          subtitle: const Text('仅删除应用内的副本'),
          value: removeFile,
          onChanged: (value) => update(() => removeFile = value == true),
        ),
      ]),
      [
        TextButton(onPressed: () => Navigator.pop(dialog), child: Text(context.label('no', '否'))),
        TextButton(onPressed: () => Navigator.pop(dialog, removeFile), child: Text(context.label('yes', '是'))),
      ],
    )),
  );
}

// Consume the reader's back action, including toolbar back, after its own menus have closed.
void attachPreviewPrompt(ModalRoute<void> route, String name, Future<void> Function() save, Map colors) {
  route.addLocalHistoryEntry(LocalHistoryEntry(onRemove: () {
    scheduleMicrotask(() async {
      final context = route.subtreeContext;
      if (!route.isCurrent || context == null) return;
      var saving = false;
      String? error;
      final keep = await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x99000000),
        builder: (dialog) => StatefulBuilder(builder: (_, update) => PopScope(
          canPop: !saving,
          child: readerAlert(
            colors, context.label('add_to_bookshelf', '放入书架'),
            Text(error ?? context.label('check_add_bookshelf', '是否将《%s》放入书架？').replaceFirst('%s', name)),
            [
              TextButton(onPressed: saving ? null : () => Navigator.pop(dialog, false), child: Text(context.label('no', '否'))),
              TextButton(onPressed: saving ? null : () async {
                if (saving) return;
                update(() => saving = true);
                try {
                  await save();
                  if (dialog.mounted) Navigator.pop(dialog, true);
                } catch (e) {
                  if (dialog.mounted) update(() { saving = false; error = '入架失败，请重试。\n$e'; });
                }
              }, child: Text(context.label('dialog_confirm', '确定'))),
            ],
          ),
        )),
      );
      if (!route.isCurrent || !context.mounted) return;
      if (keep == false) {
        Navigator.pop(context);
      } else if (keep == null) {
        attachPreviewPrompt(route, name, save, colors);
      }
    });
  }));
}

class LibraryBookInfo extends StatefulWidget {
  LibraryBookInfo({
    super.key, required this.library, required this.matches, required this.colors, required this.cover,
    required this.search, required this.read, required this.savedAction, required this.editOrigin,
    required this.pickGroups, required this.pickSource, required this.loadCover, this.ink = false,
    this.saved, this.groups = const [], this.hasToc = true, this.deleteAlert = true, this.bookFolder, this.findCover,
    this.linkPreview = false,
  }) : assert(saved != null || matches.isNotEmpty);

  final Map? saved;
  final Future<Uri?> Function()? bookFolder;
  final List<Map> groups;
  final bool hasToc, deleteAlert, linkPreview;
  final Library library;
  final List<(Map, Map)> matches;
  final Map colors;
  final Widget Function(Map, {bool background}) cover;
  final Future<Uint8List>? Function(Map) loadCover;
  final Future<String> Function(String)? findCover;
  final Future<void> Function(String) search, editOrigin;
  final Future<void> Function(String, {int? chapter, int? position, Future<void> Function()? keepPreview,
      ValueChanged<String>? changed}) read;
  final Future<String?> Function(Map, String) savedAction;
  final Future<(List<Map>, int, bool)?> Function(int) pickGroups;
  final Future<SourcePick?> Function(Map) pickSource;
  final bool ink;

  @override
  State<LibraryBookInfo> createState() => _LibraryBookInfoState();
}

class _LibraryBookInfoState extends State<LibraryBookInfo> {
  int _request = 0, _mask = 0;
  List<Map> _groups = const [];
  List<Map>? _chapters;
  Map? _saved, _details, _source;
  WebFileChoices? _files;
  final _covers = SourceRequestGroup(), _requests = SourceRequestGroup();
  Future<void>? _loadingFiles;
  late Map _match = widget.matches.first.$2;
  String? _error, _fileSize;
  bool _busy = false;
  bool _loadingDirectory = false;
  late bool _deleteAlert = widget.deleteAlert;
  Library get db => widget.library;
  bool get _webFile {
    if (_saved != null) return savedWebFile(_saved!);
    return _source?['bookSourceType'] == 3 || _source == null && _details?['downloadUrls'] != null;
  }
  Map get _book => _saved ?? _details ?? _match;
  bool get _needsDirectory => _saved?['totalChapterNum'] == 0 && _saved?['origin'] != 'loc_book' && !_webFile;
  bool get _splitLong {
    try {
      final config = jsonDecode(_book['readConfig'] ?? 'null');
      return config is! Map || config['splitLongChapter'] != false;
    } on FormatException {
      return true;
    }
  }

  @override
  void initState() {
    super.initState();
    _saved = widget.saved;
    _groups = widget.groups;
    _mask = _saved?['group'] ?? 0;
    if (_saved == null) {
      _load(widget.matches.first.$1, linkPreview: widget.linkPreview);
    } else if (_webFile) {
      _loadingFiles = _loadSavedFile(_saved!);
    } else if (_needsDirectory) {
      unawaited(_loadSavedDirectory(_saved!));
    } else {
      unawaited(_fillCover());
      _readSource();
    }
  }

  @override
  void dispose() {
    _cancelRequests();
    super.dispose();
  }

  void _cancelRequests() {
    _request++;
    _loadingDirectory = false;
    _requests.cancel();
    _covers.cancel();
    _files?.cancel();
    _files = null;
  }

  Future<void> _fillCover() async {
    _covers.cancel();
    final lookup = widget.findCover, book = _book;
    if (lookup == null || (book['name'] ?? '').trim().isEmpty ||
        (book['coverUrl'] ?? '').trim().isNotEmpty || (book['customCoverUrl'] ?? '').trim().isNotEmpty) {
      return;
    }
    final request = _request;
    bool current() => mounted && request == _request && identical(book, _book) && ModalRoute.of(context)?.isActive == true;
    try {
      final cover = (await _covers.run(() => lookup(book['name']), timeout: const Duration(seconds: 6))).trim();
      if (cover.isEmpty || !current() || _busy) return;
      if (_saved != null) {
        await db.saveBookCover(book, cover, automatic: true);
        if (!current()) return;
        setState(() => _saved = {...book, 'customCoverUrl': cover});
      } else {
        _draftCover(cover);
      }
    } catch (_) {
      if (mounted && current() && !_busy) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('封面规则未能获取图片，继续显示默认封面')));
      }
    }
  }

  void _draftCover(String cover) {
    setState(() {
      _match = {..._match, 'customCoverUrl': cover};
      if (_details != null) _details = {..._details!, 'customCoverUrl': cover};
    });
  }

  void _prepareFiles(Map source, Map book) {
    final choices = _files = WebFileChoices(source, book);
    unawaited(choices.prepare(db));
  }

  Future<void> _loadSavedFile(Map book) async {
    final old = _files?.book;
    if (old?['bookUrl'] == book['bookUrl'] && old?['fromExplore'] == true) {
      book = {...book, 'fromExplore': true};
    }
    _cancelRequests();
    final request = _request;
    setState(() { _error = null; _details = null; });
    try {
      final (source, details) = await _requests.run(() => savedWebFileDetails(db, book));
      if (!mounted || request != _request) return;
      setState(() {
        _source = source;
        _details = details;
        _saved = {
          ..._saved!,
          for (final key in ['intro', 'coverUrl', 'kind', 'wordCount']) key: ?details[key],
        };
      });
      unawaited(_fillCover());
      _prepareFiles(source, details);
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() => _error = '$error');
      await _readSource();
    }
  }

  Future<void> _loadSavedDirectory(Map book) async {
    _cancelRequests();
    final request = _request;
    bool current() => mounted && request == _request && _saved?['origin'] == book['origin'] &&
        _saved?['bookUrl'] == book['bookUrl'];
    setState(() { _loadingDirectory = true; _error = null; });
    try {
      final source = await db.runtimeSource(await db.source(false, book['origin']));
      if (!current()) return;
      setState(() => _source = source);
      if (source['enabled'] != 1 || source['bookSourceType'] == 3) {
        throw const FormatException('书源不可用');
      }
      await _requests.run(() => updateOnlineDirectory(db, {...book}, source: source, guard: () {
        if (!current()) throw const FormatException('已取消');
      }));
      if (!current()) return;
      final saved = await db.book(book['bookUrl']);
      if (!current() || saved == null) return;
      setState(() {
        _saved = saved;
        _mask = saved['group'] ?? 0;
      });
    } on Exception {
      if (current()) setState(() => _error = context.label('error_load_toc', '加载目录失败'));
    } finally {
      if (current()) {
        setState(() => _loadingDirectory = false);
        unawaited(_fillCover());
      }
    }
  }

  Future<void> _readSource() async {
    final book = _saved;
    if (book == null) return;
    final origin = book['origin'];
    if (origin == 'loc_book') {
      String? label;
      try {
        final file = await privateBookFile(Directory(db.directoryPath), book['bookUrl']);
        final size = await file?.length() ?? 0;
        if (size > 0) label = bookFileSize(size);
      } on FileSystemException {
        // Missing or inaccessible copies should not prevent viewing the saved metadata.
      }
      if (mounted && _saved?['bookUrl'] == book['bookUrl'] && label != _fileSize) setState(() => _fileSize = label);
      return;
    }
    if (origin == null) return;
    try {
      final source = await db.source(false, origin);
      if (mounted && _saved?['origin'] == origin) setState(() => _source = source);
    } on FormatException {
      if (mounted && _saved?['origin'] == origin) setState(() => _source = null);
    }
  }

  Future<void> _refreshOrigin() async {
    if (_needsDirectory) return _loadSavedDirectory(_saved!);
    if (_saved != null && _webFile) {
      await (_loadingFiles = _loadSavedFile(_saved!));
      return;
    }
    if (_saved != null) return _readSource();
    if (widget.linkPreview && _details == null && identical(_match, widget.matches.first.$2)) {
      return _load(widget.matches.first.$1, linkPreview: true);
    }
    final raw = await db.findSource(false, _match['origin']);
    if (!mounted) return;
    if (raw == null) {
      _cancelRequests();
      setState(() {
        _source = null;
        _chapters = null;
        _error = '书源不存在';
      });
      return;
    }
    final source = await db.runtimeSource(raw, session: _source?[#session] == true);
    if (mounted) await _load(source);
  }

  Future<void> _bookVariable(Map source) async {
    final book = _book;
    final String? raw = book['variable'];
    final values = raw == null || raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
    final changed = await editVariable(
      context, widget.colors, context.label('set_book_variable', '设置书籍变量'), values['custom'] ?? '',
      source['variableComment'], '书籍变量可在js中通过book.getVariable("custom")获取',
      (value) async {
        if (_saved != null) return db.saveBookVariable(book, value);
        if (value.isEmpty) {
          values.remove('custom');
        } else {
          values['custom'] = value;
        }
        final encoded = jsonEncode(values);
        if (utf8.encode(encoded).length > 1024 * 1024) throw const FormatException('书籍变量过大');
        _match = {..._match, 'variable': encoded};
      },
    );
    if (!mounted || !changed) return;
    if (_saved == null) {
      await _load(source);
    } else {
      await _reloadSaved(book['bookUrl']);
      if (mounted && _webFile) await _refreshOrigin();
    }
  }

  Future<({Map source, Map match, Map details})?> _linkedDetails(int request) async {
    // Try only confirmed candidates. Keep the first valid book even when its
    // directory later fails to load.
    for (final (candidate, match) in widget.matches) {
      if (!mounted || request != _request) return null;
      try {
        Future<Map?> current() => db.findSource(false, candidate['bookSourceUrl']);
        final row = await current();
        if (row == null || row['enabled'] != 1 || row['lastUpdateTime'] != candidate['lastUpdateTime']) continue;
        final source = await db.runtimeSource(row, session: false);
        if (!mounted || request != _request) return null;
        final root = Uri.tryParse(row['bookSourceUrl']);
        if (root == null || root.host.isEmpty || root.userInfo.isNotEmpty ||
            !const {'http', 'https'}.contains(root.scheme) || root.origin != sourceUri(match['bookUrl']).origin) {
          source.remove('header');
        }
        final details = await _requests.run(() => onlineDetails(source, match));
        if (!mounted || request != _request) return null;
        if ((details['name'] ?? '').trim().isEmpty) continue;
        final latest = await current();
        if (latest != null && latest['enabled'] == 1 && latest['lastUpdateTime'] == candidate['lastUpdateTime']) {
          return (source: source, match: match, details: details);
        }
      } on Exception {
        continue;
      }
    }
    throw const FormatException('未找到匹配书源');
  }

  Future<void> _load(Map source, {bool linkPreview = false}) async {
    _cancelRequests();
    final request = _request;
    setState(() {
      _source = source;
      _error = null;
      _chapters = null;
      _details = null;
    });
    try {
      final Map data;
      if (linkPreview) {
        final link = await _linkedDetails(request);
        if (!mounted || request != _request || link == null) return;
        _source = source = link.source;
        _match = link.match;
        data = link.details;
      } else {
        data = await _requests.run(() => onlineDetails(source, _match));
      }
      if (!mounted || request != _request) return;
      if ((data['name'] ?? '').trim().isEmpty) throw const FormatException('未识别到书名');
      if (_match['customCoverUrl'] != null) data['customCoverUrl'] = _match['customCoverUrl'];
      setState(() => _details = data);
      unawaited(_fillCover());
      if (_webFile) return _prepareFiles(source, data);
      final entries = await _requests.run(() => onlineDirectory(source, data));
      if (mounted && request == _request) setState(() => _chapters = entries);
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = '$error');
    }
  }

  Future<void> _origin() async {
    final selection = await widget.pickSource(_book);
    if (!mounted || selection == null) return;
    _cancelRequests();
    setState(() {
      _error = null;
      _source = selection.source;
      _match = selection.book;
      _details = selection.book;
      _chapters = _webFile ? null : selection.chapters;
    });
    unawaited(_fillCover());
    if (_webFile) _prepareFiles(selection.source, selection.book);
  }

  Future<void> _open(String action) async {
    if (_webFile && _saved != null) await _loadingFiles;
    if (!mounted) return;
    final data = _details, source = _source;
    if (data == null || source == null) throw FormatException(_error ?? context.label('loading', '加载中…'));
    if (_webFile && action != 'group') {
      final files = _files!;
      final path = await importWebFile(context, db, files.source, data,
        bookFolder: widget.bookFolder, choices: files, previous: _saved, colors: widget.colors, groups: {
          if (_saved == null) for (final row in _groups)
            if ((row['groupId'] > 0 || row['groupId'] == -9223372036854775808) &&
                _mask & (row['groupId'] as int) != 0) row['groupId']: row['groupName'],
        },
      );
      if (!mounted || path == null) return;
      await _reloadSaved(path);
      if (mounted && _saved != null && action == 'read') {
        await widget.read(path);
        await _reloadSaved(path);
      }
      return;
    }
    // Setting a group adds the online record without selecting or downloading a file.
    final chapters = _webFile ? await shelfDirectory(source, data) : _chapters;
    if (!mounted) return;
    if (chapters == null) {
      throw FormatException(_error ?? context.label('loading', '加载中…'));
    }
    (int, int)? jump;
    if (action == 'toc') {
      jump = await chooseChapter(context, db, data, [
        for (final (i, chapter) in chapters.indexed) {...chapter, 'index': i, 'isVolume': chapter['volume'] == true ? 1 : 0},
      ], 0, persistOrder: false);
      if (!mounted || jump == null) return;
    }
    var url = data['bookUrl'] as String;
    final preview = action != 'shelf' && action != 'group';
    final existing = await db.book(url);
    if (!mounted) return;
    if (existing == null) {
      if (preview) {
        await db.previewOnline(data, chapters, source['lastUpdateTime']);
      } else {
        await db.onlineBook(data, chapters, source['lastUpdateTime']);
      }
    } else if (existing['origin'] != data['origin'] || existing['name'] != data['name'] || existing['author'] != data['author']) {
      throw const FormatException('书籍已变更，请重新打开');
    }
    Map book = existing ?? await db.book(url) ?? (throw const FormatException('书籍已删除'));
    final temporary = (book['type'] as int) & 1024 != 0;
    var kept = false;
    var switched = false;
    Future<void> current() async {
      if (switched) {
        book = await db.book(url) ?? (throw const FormatException('试读书籍已变更'));
        switched = false;
      }
    }
    Future<void> save() async {
      await current();
      await db.finishPreview(book, true);
      kept = true;
    }
    if (preview) {
      try {
        if (mounted) {
          await widget.read(url, chapter: jump?.$1, position: jump?.$2,
            keepPreview: temporary ? save : null, changed: (next) {
              url = next;
              switched = true;
            });
        }
      } finally {
        await current();
        if (temporary && !kept) await db.finishPreview(book, false);
      }
      if (temporary && !kept) {
        if (mounted && data['bookUrl'] != url) {
          final source = await db.runtimeSource(await db.source(false, book['origin']));
          if (!mounted) return;
          _match = book;
          await _load(source);
        }
        return;
      }
    } else if (temporary) {
      await save();
    }
    if (_mask != 0 && (existing == null || temporary)) await db.assignGroups([book], _groups, _mask, false);
    await _reloadSaved(url);
  }

  Future<void> _reloadSaved(String url) async {
    if (!mounted) return;
    final book = await db.book(url);
    if (!mounted) return;
    if (book == null) {
      Navigator.pop(context);
      return;
    }
    final groups = await db.groups(all: true);
    if (!mounted) return;
    final changed = _saved?['bookUrl'] != url;
    final keepFiles = savedWebFile(book) && _files?.book['bookUrl'] == url && _files?.book['origin'] == book['origin'];
    setState(() {
      if (keepFiles) {
        _source = _files!.source;
      } else if (_saved?['origin'] != book['origin']) {
        _source = null;
      }
      if (changed) _fileSize = null;
      if (changed || book['variable'] != _saved?['variable']) _error = null;
      _saved = book;
      if (!_needsDirectory) _error = null;
      _groups = groups;
      _mask = book['group'] ?? 0;
    });
    if (keepFiles) return;
    if (_needsDirectory && _error == null) {
      unawaited(_loadSavedDirectory(book));
      return;
    }
    if (_webFile) {
      await (_loadingFiles = _loadSavedFile(book));
      return;
    }
    _cancelRequests();
    _loadingFiles = null;
    _details = null;
    if (changed) unawaited(_fillCover());
    await _readSource();
  }

  Future<void> _act(String action) async {
    if (_busy) return;
    if (_loadingDirectory && const {'read', 'toc', 'shelf', 'source', 'origin'}.contains(action)) {
      _cancelRequests();
    }
    setState(() => _busy = true);
    try {
      final book = _book;
      switch (action) {
        case 'name':
        case 'author':
          if ((book[action] ?? '').isNotEmpty) await widget.search(book[action]);
        case 'origin':
          await widget.editOrigin(book['origin']);
          if (mounted) await _refreshOrigin();
        case '登录':
        case '设置源变量':
        case '设置书籍变量':
          final source = _source;
          if (source == null) throw const FormatException('书源不存在');
          if (action == '设置书籍变量') {
            await _bookVariable(source);
          } else {
            if (action == '登录') {
              await showSourceLogin(context, source);
            } else if (!await editSourceVariable(context, widget.colors, db, source)) {
              return;
            }
            if (mounted) await _refreshOrigin();
          }
        case '拆分超长章节':
          final entries = await db.directory(book['bookUrl']);
          if (entries.isEmpty) throw const FormatException('目录为空');
          await db.splitLongChapter(entries.first, !_splitLong);
          await _reloadSaved(book['bookUrl']);
        case 'cover':
          final cover = await chooseCover(context, db, book, widget.colors, widget.cover);
          if (!mounted || cover == null || cover == book['customCoverUrl']) return;
          if (_saved != null) {
            await db.saveBookCover(book, cover);
            await _reloadSaved(book['bookUrl']);
          } else {
            _draftCover(cover);
          }
        case 'photo':
          final image = widget.loadCover(book);
          if (image != null) await showCoverPhoto(context, widget.colors, image);
        case '分享':
          await SharePlus.instance.share(ShareParams(text: [
            book['name'], book['author'] ?? '',
            if (book['origin'] == 'loc_book') book['customIntro'] ?? book['intro'] ?? '' else book['bookUrl'],
          ].where((v) => v != '').join('\n')));
        case '删除提醒':
          await widget.savedAction(book, action);
          if (mounted) setState(() => _deleteAlert = !_deleteAlert);
        case '日志':
          await Navigator.push<void>(context, MaterialPageRoute(
            builder: (_) => DiagnosticLog(crash: false, log: diagnostics),
          ));
        case '拷贝书籍 URL':
        case '拷贝目录 URL':
          final value = action == '拷贝书籍 URL' ? book['bookUrl'] : book['tocUrl'];
          if (value == null || value.isEmpty) throw const FormatException('地址为空');
          await Clipboard.setData(ClipboardData(text: value));
        case '刷新':
        case '更新目录':
          if (_needsDirectory) {
            _cancelRequests();
            setState(() => _error = null);
            await _reloadSaved(book['bookUrl']);
          } else if (_saved == null || _webFile) {
            await _refreshOrigin();
          } else {
            await widget.savedAction(book, '更新目录');
            await _reloadSaved(book['bookUrl']);
          }
        case 'toc' when _webFile:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.label('chapter_list_empty', '目录列表为空'))));
        default:
          if (action == 'read' && _webFile) {
            await _open(action);
          } else if (_saved != null) {
            final next = await widget.savedAction(book, action);
            await _reloadSaved(next ?? book['bookUrl']);
          } else if (action == 'source') {
            await _origin();
          } else if (action == 'group') {
            final choice = await widget.pickGroups(_mask);
            if (choice != null && mounted) {
              setState(() { _groups = choice.$1; _mask = choice.$2; });
              if (_mask > 0) await _open('group');
            }
          } else {
            await _open(action);
          }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final chapters = _chapters;
    final local = book['origin'] == 'loc_book';
    final progress = PdfChapters.isPdf(book) && book['totalChapterNum'] is int &&
        (book['latestChapterTitle'] as String? ?? '').startsWith('第 ')
        ? PdfChapters(book['totalChapterNum']).book(book) : book;
    final source = _source;
    final String url = book['bookUrl'];
    final int type = book['type'] ?? 0;
    final toc = _error != null ? context.label('error_load_toc', '加载目录失败')
        : chapters == null ? context.label('loading', '加载中…') : chapters.first['title'];
    return PopScope(
      canPop: !_busy || _chapters == null && _saved == null,
      child: BookInfoScreen(
        book: {
          'name': book['name'] ?? '', 'author': book['author'] ?? '', 'by': book['author'] ?? '',
          'intro': book['customIntro'] ?? book['intro'] ?? '',
          'shelf': _saved != null, 'from': book['originName'] ?? '',
          'local': local, 'webFile': _webFile, 'hasToc': (!local || widget.hasToc) && !_webFile,
          '允许更新': book['canUpdate'] == 1, '删除提醒': _deleteAlert,
          '拆分超长章节': _splitLong,
          'latest': _saved == null ? chapters?.last['title'] ?? book['latestChapterTitle'] ?? ''
              : progress['latestChapterTitle'] ?? '',
          'group': [for (final group in _groups)
            if ((group['groupId'] > 0 || group['groupId'] == -9223372036854775808) &&
                _mask & (group['groupId'] as int) != 0) group['groupName']].join(','),
          'toc': _saved == null || _webFile || _needsDirectory ? toc : progress['durChapterTitle'] ?? '',
          'kinds': [...bookKinds(book), if (local) ?_fileSize],
          'error': _error,
        },
        colors: widget.colors, ink: widget.ink, cover: (_) => widget.cover(book),
        backgroundCover: (_) => widget.cover(book, background: true),
        actions: [
          if (_saved != null && local) '上传 WebDav',
          if (!local) '刷新',
          if ((source?['loginUrl'] ?? '').trim().isNotEmpty) '登录',
          if (_saved != null) '置顶',
          if (source != null) ...['设置源变量', '设置书籍变量'],
          '拷贝书籍 URL', if (!local && !_webFile) '拷贝目录 URL',
          if (_saved != null && source != null && !_webFile) '允许更新',
          if (local && widget.hasToc && url.endsWith('.txt')) '拆分超长章节',
          '删除提醒',
          if (_saved != null && !local && !_webFile) '清理缓存',
          '日志',
        ],
        offlineAction: _saved == null || _webFile ? null : type & 96 != 0 ? '媒体离线'
            : type & 8 != 0 && !url.endsWith('.pdf') ? '离线、搜索与导出' : null,
        onAction: _act,
      ),
    );
  }
}
