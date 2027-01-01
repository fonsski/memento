import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/core/theme/app_theme.dart';
import 'package:memento/features/notes/domain/document_layout.dart';
import 'package:memento/features/notes/domain/table_data.dart';
import 'package:memento/features/notes/presentation/block_editor.dart';
import 'package:memento/features/notes/presentation/editor_actions.dart';

void main() {
  test(
    'layout survives reordering, special table characters and empty paragraphs',
    () {
      const source = r'''Идея

| Задача | Статус |
| --- | --- |
| Лево \| право | В работе |
| Текст |''';
      final doc = DocumentLayout.read(source);
      doc.positions['b0'] = const Offset(30, 77);
      doc.boards.add('b1');
      expect(doc.blocks.last.tableRows[1].first, 'Лево | право');
      expect(doc.blocks.last.tableRows.last, ['Текст', '']);
      final reordered = DocumentLayout(
        doc.blocks.reversed.toList(),
        doc.positions,
        boards: doc.boards,
      );
      final loaded = DocumentLayout.read(reordered.markdown());
      expect(loaded.blocks.first.tableRows, doc.blocks.last.tableRows);
      expect(loaded.boards, {'b0'});
      expect(loaded.positions, {'b1': const Offset(30, 77)});
      expect(
        DocumentLayout.searchable(loaded.markdown()),
        isNot(contains('memento-layout')),
      );
      expect(DocumentLayout.read('original').markdown(), 'original');
    },
  );

  test('invalid layout comments do not discard user text', () {
    const source = 'Исходник\n\n<!-- memento-layout:v1 [abc] -->';
    expect(DocumentLayout.read(source).markdown(), source);
    expect(DocumentLayout.searchable(source), source);
  });

  test('code language and image descriptions survive serialization', () {
    const source =
        '```dart\nfinal value = 2;\n```\n\n![Схема](attachments/a.png)';
    expect(DocumentLayout.read(source).markdown(), source);
  });

  test('filtering and numeric sort keep original row identifiers', () {
    final rows = [
      ['Имя', 'Вес'],
      ['Бирюза', '12'],
      ['Роза', '5'],
      ['Берёза', '1,2'],
    ];
    expect(visibleRows(rows, sort: 1), [3, 2, 1]);
    expect(visibleRows(rows, sort: 1, descending: true, query: 'Б'), [1, 3]);
    expect(groupRows(rows, [2], 0)['Роза'], [2]);
  });

  test('markers can be applied and removed without losing the selection', () {
    const value = TextEditingValue(
      text: 'До и после',
      selection: TextSelection(baseOffset: 3, extentOffset: 4),
    );
    for (final marker in inlineFormats.keys) {
      final marked = toggleMark(value, marker);
      expect(marked.selection.textInside(marked.text), 'и');
      expect(toggleMark(marked, marker), value);
    }
  });

  String last = '';
  Future<void> open(WidgetTester tester, String content) async {
    last = content;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: BlockEditor(
            title: 'Тест',
            initialContent: content,
            onChanged: (v) => last = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('format bar, keyboard shortcuts and history change Markdown', (
    tester,
  ) async {
    await open(tester, 'Слово');
    final field = find.byType(TextField);
    await tester.tap(field);
    tester.widget<TextField>(field).controller!.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Полужирный'));
    await tester.pumpAndSettle();
    expect(last, '**Слово**');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(last, 'Слово');
    tester.widget<TextField>(field).controller!.selection =
        const TextSelection.collapsed(offset: 0);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Отменить'));
    await tester.pumpAndSettle();
    expect(last, '**Слово**');
    await tester.tap(find.byTooltip('Повторить действие'));
    await tester.pumpAndSettle();
    expect(last, 'Слово');
  });

  testWidgets('the block handle supports click and drag', (tester) async {
    await open(tester, 'Один\n\nДва');
    final handle = find.byIcon(Icons.drag_indicator_rounded);
    await tester.tap(handle.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Дублировать'));
    await tester.pumpAndSettle();
    expect(last, 'Один\n\nОдин\n\nДва');
    final gesture = await tester.startGesture(tester.getCenter(handle.last));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    await gesture.moveTo(tester.getTopLeft(handle.first) - const Offset(0, 38));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(last, 'Два\n\nОдин\n\nОдин');
  });

  testWidgets('dragging a canvas tile persists its location', (tester) async {
    await open(tester, 'Один\n\nДва');
    await tester.tap(find.byTooltip('Холст'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byIcon(Icons.drag_handle_rounded).first,
      const Offset(102, 60),
    );
    await tester.pumpAndSettle();
    final position = DocumentLayout.read(last).positions['b0'];
    expect(position, isNotNull);
    expect(position!.dx, greaterThan(70));
    await tester.tap(find.byTooltip('Страница'));
    await tester.pumpAndSettle();
    expect(find.text('Один'), findsOneWidget);
  });

  testWidgets(
    'board cards update the corresponding Markdown row by drag and edit',
    (tester) async {
      await open(
        tester,
        '| Задача | Статус |\n| --- | --- |\n| Один | В работе |\n| Два | Готово |',
      );
      await tester.tap(find.byTooltip('Канбан'));
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Один')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await drag.moveTo(tester.getCenter(find.text('Готово')));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(last, contains('| Один | Готово |'));
      await tester.tap(find.text('Один'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'Новая задача',
      );
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(last, contains('| Новая задача | Готово |'));
      expect(last, contains('| Два | Готово |'));
      expect(DocumentLayout.read(last).boards, isNotEmpty);
    },
  );
  testWidgets('slash menu inserts a board from the keyboard', (tester) async {
    await open(tester, '');
    await tester.enterText(find.byType(TextField), '/kanban');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Готово'), findsOneWidget);
    expect(last, contains('| Задача | Статус | Срок |'));
    await tester.tap(find.byTooltip('Карточка в «В работе»'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      'Релиз',
    );
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(last, contains('| Релиз | В работе |'));
  });

  testWidgets('editing a filtered row updates the original data', (
    tester,
  ) async {
    await open(tester, '| Имя | Цена |\n| --- | --- |\n| А | 12 |\n| Б | 20 |');
    await tester.tap(find.byTooltip('Фильтр'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Б');
    await tester.pumpAndSettle();
    expect(find.text('А'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, '20'), '32');
    await tester.pumpAndSettle();
    expect(last, contains('| А | 12 |\n| Б | 32 |'));
  });

  testWidgets('changing views preserves the original Markdown body', (
    tester,
  ) async {
    const source = '5. Пункт\n\n|Имя|Статус|\n|:--|--:|\n|Тест|Готово|\n';
    await open(tester, source);
    await tester.tap(find.byTooltip('Канбан'));
    await tester.pumpAndSettle();
    expect(DocumentLayout.searchable(last), source);
    expect(DocumentLayout.read(last).boards, isNotEmpty);
    await tester.tap(find.byTooltip('Таблица'));
    await tester.pumpAndSettle();
    expect(last, source);
  });

  testWidgets('a filtered delete cannot remove a hidden row', (tester) async {
    await open(tester, '| Имя | Цена |\n| --- | --- |\n| А | 12 |\n| Б | 20 |');
    await tester.tap(find.byTooltip('Фильтр'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '12');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Удалить строку'));
    await tester.pumpAndSettle();
    expect(last, isNot(contains('| А | 12 |')));
    expect(last, contains('| Б | 20 |'));
  });

  testWidgets('arrow navigation reveals the last slash command', (
    tester,
  ) async {
    await open(tester, '');
    await tester.enterText(find.byType(TextField), '/');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('Канбан').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(DocumentLayout.read(last).boards, isNotEmpty);
  });

  testWidgets(
    'arrows cross paragraphs and backspace joins them in one undo step',
    (tester) async {
      await open(tester, 'Лето\n\n на Волге');
      final fields = find.byType(TextField);
      await tester.tap(fields.first);
      tester.widget<TextField>(fields.first).controller!.selection =
          const TextSelection.collapsed(offset: 4);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.last).focusNode!.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(last, 'Лето на Волге');
      expect(fields, findsOneWidget);
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      expect(last, 'Лето\n\n на Волге');
      expect(fields, findsNWidgets(2));
    },
  );

  testWidgets('a paragraph added on the canvas remains editable', (
    tester,
  ) async {
    await open(tester, 'Один');
    await tester.tap(find.byTooltip('Холст'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Один\n');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'Два');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Страница'));
    await tester.pumpAndSettle();
    expect(last, 'Один\n\nДва');
    expect(find.text('Два'), findsOneWidget);
  });
}
