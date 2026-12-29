import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/search_scope.dart';

void main() {
  const sources = [
    {
      'bookSourceUrl': 'https://one',
      'bookSourceName': 'Duplicate',
      'bookSourceGroup': '雪；文学',
      'enabled': 1,
      'searchUrl': '/s',
    },
    {
      'bookSourceUrl': 'https://two',
      'bookSourceName': 'Duplicate',
      'bookSourceGroup': 'Rain',
      'enabled': 1,
      'searchUrl': '/s',
    },
  ];

  test('单个检索分组同步到换源，单书源和多组重置换源分组，删除书源后回到全部', () {
    final group = const SearchScope(groups: ['雪']).save({'checkAuthor': true});
    expect(group['group'], '雪');
    expect(SearchScope.saved(group).groups, ['雪']);
    final many = const SearchScope(groups: ['雪', 'Rain']).save(group);
    expect(many['group'], '');
    expect(SearchScope.saved(many).available([sources.first]).groups, ['雪']);
    final one = const SearchScope(url: 'https://two').save(group);
    expect(one['group'], '');
    expect(one['checkAuthor'], isTrue);
    final single = SearchScope.saved(one);
    expect(single.available(sources).url, 'https://two');
    expect(single.available([sources.first]).url, isNull);
    expect(sources.where(single.available([sources.first]).accepts), sources);
  });

  testWidgets('scope retains group order and the selected URL when filtering duplicate names', (tester) async {
    final calls = <SearchScope?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScopePanel(scope: const SearchScope(), sources: sources, finish: calls.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('全部书源')).dx, 22);
    expect(find.byIcon(Icons.search), findsNothing);
    await tester.tap(find.text('Rain'));
    await tester.tap(find.text('雪'));
    await tester.tap(find.text('书源'));
    await tester.pumpAndSettle();
    expect(find.text('Duplicate'), findsNWidgets(2));
    await tester.tap(find.text('Duplicate').last);
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    for (final term in ['one', 'no match', 'one']) {
      await tester.enterText(find.byType(TextField), term);
      await tester.pump();
      expect(find.text('Duplicate'), term == 'one' ? findsOneWidget : findsNothing);
    }
    await tester.tap(find.text('确认'));
    expect(calls.last!.url, 'https://two');
    expect(sources.where(calls.last!.accepts), [sources.last]);
    await tester.tap(find.text('分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    expect(calls.last!.groups, ['Rain', '雪']);
    expect(sources.where(calls.last!.accepts), sources);
    expect(calls.last!.accepts({...sources.first, 'enabled': 0}), isFalse);
    await tester.tap(find.text('全部书源'));
    expect(calls.last!.url, isNull);
    expect(calls.last!.groups, isEmpty);
    await tester.tap(find.text('取消'));
    expect(calls.last, isNull);
  });
}
