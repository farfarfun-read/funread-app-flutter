// SQLite LIKE '%key%' on an in-memory directory, including unsaved books.
bool Function(String) tocSearch(String query) {
  if (query.trim().isEmpty) return (_) => true;
  final upper = RegExp('[A-Z]');
  String fold(String text) => text.replaceAllMapped(upper, (m) => m[0]!.toLowerCase());
  final key = fold(query);
  if (!key.contains('%') && !key.contains('_')) return (text) => fold(text).contains(key);
  // Match each fixed-width part once so repeated '%' cannot cause backtracking.
  final parts = [
    for (final part in key.split('%'))
      if (part.isNotEmpty) RegExp(RegExp.escape(part).replaceAll('_', '.'), unicode: true, dotAll: true),
  ];
  return (text) {
    final value = fold(text);
    var start = 0;
    for (final part in parts) {
      final match = part.allMatches(value, start).firstOrNull;
      if (match == null) return false;
      start = match.end;
    }
    return true;
  };
}
