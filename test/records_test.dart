import 'dart:async';

import 'package:flutter/material.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/records.dart';

import 'store.dart';

void main() {
  testWidgets('reading records actions, stale queries, confirmation and cancellation', (tester) async {
    final calls = <String>[];
    final slow = Completer<int>();
    var delayNext = false;

    var sort = 0;
    final titles = ['甲', '乙'];
    final stores = [
      for (var count = 0; count <= titles.length; count++)
        testStore('readRecord', [
          for (final title in titles.take(count)) ['phone', title, title == '乙' ? 59000 : 1000, 0],
        ]),
    ];
    final screen = RecordsScreen(
      config: {
        'sort': 0,
        'enabled': true,
        'text': 0xff000000,
        'primary': 0xff239940,
        'secondary': 0xff555555,
        'background': 0xffffffff,
        'labels': {
          'total': '总阅读时间',
          'time': '阅读时长',
          'date': '最后阅读时间',
          'sort': '排序',
          'byName': '名称排序',
          'byTime': '阅读时长排序',
          'byDate': '阅读时间排序',
          'search': '搜索',
          'clear': '清除',
          'yes': '是',
          'no': '否',
          'delete': '删除',
          'confirm': '是否确认删除？',
          'confirmName': '是否确认删除 %s？',
          'enable': '开启记录',
          'retry': '重试',
        },
      },
      load: (sort, term) async {
        var handle = stores[titles.length];
        if (delayNext) {
          delayNext = false;
          handle = await slow.future;
        }
        return recordPage((handle, sort, term));
      },
      open: (title) async {
        calls.add(title);
      },
      enable: (_) async {},
      onSort: (value) async {
        sort = value;
      },
      remove: (name) async {
        if (name == null) {
          titles.clear();
        } else {
          titles.remove(name);
        }
      },
    );

    Future<void> settle() async {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(home: screen));
    await settle();
    expect(find.text('1分钟'), findsOneWidget);
    await tester.tap(find.text('甲'));
    await tester.pump();
    expect(calls.single, '甲');
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<int>).at(1));
    await settle();
    expect(sort, 1);
    expect(
      tester.getTopLeft(find.widgetWithText(InkWell, '乙').first).dy,
      lessThan(tester.getTopLeft(find.text('甲')).dy),
    );

    delayNext = true;
    await tester.enterText(find.byType(TextField), '慢');
    await tester.pump();
    await tester.enterText(find.byType(TextField), '乙');
    await settle();
    slow.complete(stores[1]);
    await settle();
    expect(find.text('甲'), findsNothing);
    expect(find.widgetWithText(InkWell, '乙').first, findsOneWidget);
    await tester.tap(find.text('清除').last);
    await tester.pumpAndSettle();
    expect(find.text('是否确认删除 乙？'), findsOneWidget);
    await tester.tap(find.text('否'));
    await tester.pumpAndSettle();
    expect(titles, ['甲', '乙']);
    await tester.tap(find.text('清除').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('是'));
    await settle();
    expect(titles, ['甲']);
    expect(find.widgetWithText(InkWell, '乙'), findsNothing);
    await tester.tap(find.text('清除').first);
    await tester.pumpAndSettle();
    expect(find.text('是否确认删除？'), findsOneWidget);
    await tester.tap(find.text('是'));
    await settle();
    expect(titles, isEmpty);
  });
}
