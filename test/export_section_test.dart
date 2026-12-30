import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/export_section.dart';

void main() {
  testWidgets('EPUB preview, invalid scope, switches and selection', (tester) async {
    final calls = <(String, Object?)>[];
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(
      width: 320, height: 444, child: ExportSectionPanel(
        config: {
          'filename': 'name + epubIndex', 'background': 0xffffffff, 'text': 0xff000000,
          'checkFill': 0xffffffff, 'checkBorder': 0x30000000,
          'secondary': 0xff444444, 'accent': 0xff0000ff,
          'labels': {'title': 'Export', 'all': 'All', 'custom': 'Custom', 'filename': 'Filename',
            'size': 'Size', 'scope': 'Range', 'ok': 'OK', 'cancel': 'Cancel', 'error': 'Invalid range'},
        },
        preview: (rule) async { calls.add(('preview', rule)); return 'Book1.epub'; },
        save: (rule) async => calls.add(('blur', rule)),
        export: (scope, size) async {
          calls.add(('export', scope == null ? {} : {'scope': scope, 'size': size}));
          return scope != '';
        },
        cancel: () => calls.add(('cancel', null)),
      )))));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    final dialog = tester.getRect(find.byType(ExportSectionPanel));
    expect(tester.getTopLeft(find.text('Export')).dx, dialog.left + 24);
    expect(tester.getTopLeft(find.text('All')).dx, dialog.left + 58);
    expect(tester.getSize(find.byType(TextField).first).width, 280);
    expect(tester.getCenter(find.text('OK')).dx, dialog.right - 44);
    expect(tester.widget<TextField>(find.byType(TextField).first).decoration!.labelStyle!.color,
      const Color(0xff0000ff));
    await tap('Custom');
    expect(tester.widgetList<TextField>(find.byType(TextField)).every((field) => field.enabled!), isTrue);
    final scope = tester.widget<TextField>(find.byType(TextField).last).decoration!;
    expect(scope.labelText, 'Range');
    expect(scope.hintText, '1-5,8,10-18');
    await tester.tap(find.byTooltip('Execute script'));
    await tester.pumpAndSettle();
    expect(calls.single.$2, 'name + epubIndex');
    expect(find.text('Book1.epub'), findsOneWidget);
    await tap('OK');
    expect(find.text('Invalid range'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Execute script'), findsOneWidget);
    await tap('All');
    expect(find.byTooltip('Execute script'), findsNothing);
    expect(tester.widgetList<TextField>(find.byType(TextField)).every((field) => field.enabled == false), isTrue);
    await tap('All');
    expect(tester.widgetList<TextField>(find.byType(TextField)).every((field) => field.enabled == false), isTrue);
    await tap('All');
    await tap('OK');
    expect(calls.last.$2, isEmpty);
    await tap('Custom');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'author');
    await tester.enterText(fields.at(1), '12a34567');
    await tester.pumpAndSettle();
    expect(calls.last.$1, 'blur');
    expect(calls.last.$2, 'author');
    await tester.enterText(fields.last, '4,1-2');
    await tap('OK');
    expect(calls.last.$2, {'size': 123456, 'scope': '4,1-2'});
    await tester.enterText(fields.last, '4，1－3');
    await tap('OK');
    expect(calls.last.$2, {'size': 123456, 'scope': '4,1-3'});
    await tap('CANCEL');
    expect(calls.last.$1, 'cancel');
  });
}
