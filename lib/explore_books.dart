import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'reader_theme.dart';
import 'reader_cover.dart';
import 'search.dart';

const _channel = MethodChannel('funread/exploreBooks');

class ExploreBooksScreen extends StatefulWidget {
  const ExploreBooksScreen({super.key});

  @override
  State<ExploreBooksScreen> createState() => _ExploreBooksScreenState();
}

class _ExploreBooksScreenState extends State<ExploreBooksScreen> {
  final _scroll = ScrollController();
  Map? _config;
  List _books = [];
  String? _error;
  int _request = 0;
  bool _loading = true;
  bool _end = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_atEnd);
    _channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      final data = call.arguments as Map;
      if (data['request'] != _request || (!_loading && call.method != 'shelf')) return;
      switch (call.method) {
        case 'books':
          final books = data['items'] as List;
          setState(() {
            _end = books.length == _books.length;
            _books = books;
            _loading = false;
            _error = null;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) => _atEnd());
        case 'shelf':
          final keys = (data['keys'] as List).toSet();
          setState(() {
            for (final book in _books) {
              book['inShelf'] = keys.contains(book['key']);
            }
          });
        case 'error':
          _showFailure(data['message']);
      }
    });
    _start();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final request = ++_request;
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final config = await coverListConfig(_channel);
      if (!mounted || request != _request) return;
      setState(() => _config = config);
      await _channel.invokeMethod('ready', request);
    } on PlatformException catch (e) {
      if (request == _request && _loading) _showFailure(e.message ?? e.code);
    }
  }

  void _showFailure(String message) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  void _atEnd() {
    if (mounted && !_end && _error == null && !_loading &&
        _scroll.hasClients && _scroll.position.extentAfter == 0) {
      _more();
    }
  }

  Future<void> _more() async {
    if (_loading) return;
    final before = _request;
    final error = _error;
    if (error != null && error.isNotEmpty) {
      final labels = _config!['labels'];
      final retry = await showDialog<bool>(
        context: context, builder: (context) => AlertDialog(
          title: Text(labels['error']),
          content: SingleChildScrollView(child: Text(error)),
          actions: [TextButton(onPressed: () => Navigator.pop(context, true), child: Text(labels['retry']))],
        ),
      );
      if (!mounted || retry != true || before != _request || _loading) return;
    }
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _channel.invokeMethod('more', request);
    } on PlatformException catch (e) {
      if (request == _request && _loading) _showFailure(e.message ?? e.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    if (config == null) {
      return Scaffold(body: Center(child: _error == null
          ? const CircularProgressIndicator()
          : IconButton(onPressed: _start, icon: const Icon(Icons.refresh))));
    }
    final labels = config['labels'];
    return ReaderTheme(config: config, child: Scaffold(
      backgroundColor: Color(config['background']),
      appBar: AppBar(
        leading: const BackButton(onPressed: SystemNavigator.pop),
        title: Text(config['title']),
      ),
      body: SafeArea(top: false, child: ListView.separated(
        controller: _scroll,
        itemCount: _books.length + 1,
        separatorBuilder: (_, _) => const ReaderDivider(),
        itemBuilder: (_, index) {
          if (index < _books.length) {
            final book = _books[index];
            return SearchResultTile(cover: ReaderCover.row(_channel, config, book), book: book, config: config,
              onTap: () => _channel.invokeMethod('open', book['key']));
          }
          return InkWell(
            onTap: _loading ? null : _more,
            child: SizedBox(height: 50, child: Center(child: _loading
                ? SizedBox.square(dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(config['accent'])))
                : Text(_error != null ? config['failure'] : _end
                    ? labels[_books.isEmpty ? 'empty' : 'end'] : '',
                    style: TextStyle(color: Color(config['secondary']))))),
          );
        },
      )),
    ));
  }
}
