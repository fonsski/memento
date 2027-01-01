import 'package:flutter/services.dart';
import 'package:memento/features/notes/data/mac_reminders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/core/theme/app_theme.dart';
import 'package:memento/features/notes/domain/diagram.dart';
import 'package:memento/features/notes/domain/document_layout.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/note_tree_node.dart';
import 'package:memento/features/notes/domain/planner.dart';
import 'package:memento/features/notes/presentation/block_editor.dart';

class _Repo extends Fake implements NoteRepository {
  _Repo(this.source);
  String source;
  @override
  Future<String> readNote(String path) async => source;
  @override
  Future<void> writeNote(String path, String content) async {
    source = content;
  }

  @override
  Future<List<NoteTreeNode>> loadTree() async => const [
    NoteTreeNode(id: Planner.inbox, title: Planner.inbox),
  ];
}

void main() {
  test('scheduled tasks surface on their earliest date until completed', () {
    final list = tasksIn(
      'a',
      '- [ ] План @start(2027-03-01) @due(2027-03-10)\n- [ ] Позже @someday\n- [x] Архив @due(2027-02-14)\n- [ ] Мысль\n- [ ] Отложено @someday @due(2027-02-28)',
    ).toList();
    final now = DateTime(2027, 2, 28, 21);
    expect(list.map((t) => t.list(now)), [
      TaskList.upcoming,
      TaskList.someday,
      TaskList.done,
      TaskList.inbox,
      TaskList.today,
    ]);
    expect(list.first.list(DateTime(2027, 3, 1)), TaskList.today);
    expect(list.first.list(DateTime(2027, 4, 1)), TaskList.today);
    expect(list.first.plan.due, DateTime(2027, 3, 10));
    expect(
      Plan.parse('Проверить @due(2027-02-30)').title,
      'Проверить @due(2027-02-30)',
    );
  });
  test(
    'changing tasks preserves other lines, code examples and layout',
    () async {
      const tail = '\n\n<!-- memento-layout:v1 [[80,90]] -->';
      const code = '~~~\r\n- [ ] Пример\r\n~~~\r\n';
      final repo = _Repo('$code  * [ ] Первый\r\n$tail');
      final planner = Planner(repo);
      final task = (await planner.load()).single;
      await planner.update(task);
      expect(repo.source, '$code  * [x] Первый\r\n$tail');
      await expectLater(planner.update(task), throwsStateError);
      await planner.add(const Plan('Второй', someday: true));
      expect(repo.source, '$code  * [x] Первый\r\n- [ ] Второй @someday$tail');
      repo.source = '~~~';
      await expectLater(planner.add(const Plan('Третий')), throwsStateError);
      expect(repo.source, '~~~');
    },
  );
  test(
    'reordering updates link targets and removal clears only attached edges',
    () {
      final doc = DocumentLayout.read('Один\n\nДва');
      const drawing = Diagram(
        shapes: [
          Shape(
            's1',
            Rect.fromLTWH(-50000, 70000, 180, 100),
            Figure.oval,
            0xff555555,
            '<> --> Подпись',
          ),
        ],
        links: [
          Connector(Anchor.node('b1'), Anchor.node('s1')),
          Connector(
            Anchor.free(Offset(-12500, 30000)),
            Anchor.node('b0'),
            arrow: false,
          ),
        ],
      );
      final raw = DocumentLayout(
        doc.blocks.reversed.toList(),
        {},
        diagram: drawing,
      ).markdown();
      final loaded = DocumentLayout.read(raw);
      expect(loaded.diagram.links.first.start.id, 'b0');
      expect(loaded.diagram.links.last.end.id, 'b1');
      expect(loaded.diagram.shapes.single.label, drawing.shapes.single.label);
      expect(loaded.diagram.remove('s1').links.single.arrow, isFalse);
      expect(DocumentLayout.searchable(raw), 'Два\n\nОдин');
      const malformed = 'Текст\n\n<!-- memento-layout:v2 [[],[123],[]] -->';
      expect(DocumentLayout.searchable(malformed), malformed);
    },
  );
  test('connector endpoint tracks shape boundary', () {
    const r = Rect.fromLTWH(0, 0, 100, 100);
    expect(
      edgePoint(r, Figure.diamond, const Offset(0, 0)),
      const Offset(25, 25),
    );
    expect(
      edgePoint(r, Figure.oval, const Offset(500, 50)),
      const Offset(100, 50),
    );
    expect(
      edgePoint(
        r.shift(const Offset(300, 0)),
        Figure.rectangle,
        const Offset(0, 50),
      ),
      const Offset(300, 50),
    );
  });
  testWidgets('pan beyond the old bounds, draw a free arrow and remove it', (
    tester,
  ) async {
    var raw = 'Текст';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: BlockEditor(
            initialContent: raw,
            title: 'Документ',
            onChanged: (s) => raw = s,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Холст'));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(const Offset(480, 250));
    await drag.moveBy(const Offset(0, 30));
    await drag.moveBy(const Offset(35000, -16000));
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Стрелка или связь'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(210, 330), const Offset(240, 0));
    await tester.pumpAndSettle();
    final link = DocumentLayout.read(raw).diagram.links.single;
    expect(link.start.point!.dx, lessThan(-20000));
    expect(link.end.point!.dy, greaterThan(10000));
    expect((link.end.point! - link.start.point!).dx, closeTo(240, 1));
    await tester.tapAt(const Offset(340, 330));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить связь'));
    await tester.pumpAndSettle();
    expect(raw, 'Текст');
    await tester.tap(find.byTooltip('К началу'));
    await tester.pumpAndSettle();
    expect(find.text('Текст').hitTestable(), findsOneWidget);
  });

  test(
    'monthly anchor, leap days, due dates and notification time persist',
    () {
      final plan = Plan(
        'Позвонить',
        start: DateTime(2027, 1, 31),
        due: DateTime(2027, 2, 2),
        area: 'Личное',
        project: 'Дом (ремонт)',
        tags: ['смеси', '50%'],
        repeat: Repeat.monthly,
        reminder: DateTime(2027, 1, 31, 13, 45),
      );
      final feb = Plan.parse(plan.markdown).next(DateTime(2027, 1, 31))!;
      expect(feb.start, DateTime(2027, 2, 28));
      expect(feb.due, DateTime(2027, 3, 2));
      expect(feb.reminder, DateTime(2027, 2, 28, 13, 45));
      final march = Plan.parse(feb.markdown).next(DateTime(2027, 2, 28))!;
      expect(march.start, DateTime(2027, 3, 31));
      expect(march.project, plan.project);
      expect(march.tags, plan.tags);
      final leap = Plan(
        'Дата',
        start: DateTime(2024, 2, 29),
        repeat: Repeat.yearly,
      );
      expect(leap.next(DateTime(2027, 3, 1))!.start, DateTime(2028, 2, 29));
      expect(
        const Plan(
          'День',
          repeat: Repeat.daily,
        ).next(DateTime(2027, 1, 1))!.start,
        DateTime(2027, 1, 2),
      );
      expect(
        Plan.parse('Оставить @repeat(unknown)').title,
        'Оставить @repeat(unknown)',
      );
    },
  );

  test(
    'planner rolls over exactly once and keeps completed entry and diagram',
    () async {
      const trailer = '\n\n<!-- memento-layout:v1 [[20,30]] -->';
      final repo = _Repo(
        '- [ ] Ревью @tag(Код) @start(2027-01-01) @repeat(weekly) @remind(2027-01-01T10:00)$trailer',
      );
      final planner = Planner(repo);
      final task = (await planner.load()).single;
      await planner.update(task, now: DateTime(2027, 1, 10));
      await expectLater(planner.update(task), throwsStateError);
      final all = await planner.load();
      expect(all, hasLength(2));
      expect(all.singleWhere((t) => t.done).plan.repeat, isNull);
      expect(
        all.singleWhere((t) => !t.done).plan.reminder,
        DateTime(2027, 1, 15, 10),
      );
      expect(repo.source, endsWith(trailer));
      expect(
        DocumentLayout.read(repo.source).positions['b0'],
        const Offset(20, 30),
      );
    },
  );

  test('catalog includes empty groups and groups from other tasks', () async {
    final repo = _Repo(
      '~~~\n- @area(Пример)\n~~~\n- [ ] Письмо @area(Дом) @tag(Почта)',
    );
    final planner = Planner(repo);
    await planner.createGroup((area: 'Работа', project: 'Релиз'));
    final catalog = TaskCatalog();
    final tasks = await planner.load(catalog: catalog);
    expect(tasks.single.plan.title, 'Письмо');
    expect(catalog.areas, {'Дом', 'Работа'});
    expect(catalog.tags, {'Почта'});
    expect(catalog.projects.single.project, 'Релиз');
  });

  testWidgets(
    'notifications omit expired and done tasks and replace pending requests',
    (tester) async {
      const channel = MethodChannel('memento/reminders');
      final messenger = tester.binding.defaultBinaryMessenger;
      final requests = <List>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'replace');
        requests.add(call.arguments as List);
        if (requests.length == 1) throw PlatformException(code: 'denied');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repo = _Repo(
        '- [ ] Тест @remind(2090-12-31T10:30)\n- [x] Готово @remind(2090-01-01T09:00)\n- [ ] Вчера @remind(2020-05-12T01:00)',
      );
      final queue = MacReminders();
      await expectLater(queue.refresh(repo), throwsA(isA<PlatformException>()));
      await queue.refresh(repo, path: Planner.inbox, content: '- [x] Тест');
      expect(requests.first.single['title'], 'Тест');
      expect(requests.last, isEmpty);
    },
  );

  testWidgets(
    'repeating checkbox on the page creates history in one undo step',
    (tester) async {
      var raw = '- [ ] Тренировка @repeat(daily)';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: BlockEditor(
              title: 'План',
              initialContent: raw,
              onChanged: (v) => raw = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(tasksIn('a', raw).where((t) => t.done), hasLength(1));
      expect(tasksIn('a', raw).first.plan.start, isNotNull);
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      expect(raw, '- [ ] Тренировка @repeat(daily)');
    },
  );

  testWidgets(
    'selection moves shapes and text as one operation, aligns and zooms smoothly',
    (tester) async {
      final doc = DocumentLayout.read('Текст');
      var raw = DocumentLayout(
        doc.blocks,
        {'b0': const Offset(50, 115)},
        diagram: const Diagram(
          shapes: [
            Shape(
              's1',
              Rect.fromLTWH(440, 182, 150, 96),
              Figure.rectangle,
              0xff477cef,
              'Этап',
            ),
          ],
          links: [Connector(Anchor.node('b0'), Anchor.node('s1'))],
        ),
      ).markdown();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: BlockEditor(
              title: 'Тест',
              initialContent: raw,
              onChanged: (v) => raw = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Холст'));
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_handle_rounded);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(handle);
      await tester.pump();
      await tester.tap(find.text('Этап'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Выбрано · 2'), findsOneWidget);
      await tester.drag(handle, const Offset(75, 58));
      await tester.pumpAndSettle();
      final moved = DocumentLayout.read(raw);
      expect(moved.positions['b0']!.dx, greaterThan(70));
      expect(
        moved.diagram.shapes.single.bounds.left - moved.positions['b0']!.dx,
        closeTo(390, 1),
      );
      expect(moved.diagram.links, hasLength(1));
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      expect(DocumentLayout.read(raw).diagram.shapes.single.bounds.left, 440);
      expect(DocumentLayout.read(raw).positions['b0']!.dx, 50);
      await tester.tap(find.byTooltip('Снять выделение'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Выделить рамкой'));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(18, 140), const Offset(656, 286));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('По верхнему краю'));
      await tester.pumpAndSettle();
      expect(DocumentLayout.read(raw).diagram.shapes.single.bounds.top, 115);
      await tester.tap(find.byTooltip('Увеличить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('120%'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('120%'), findsOneWidget);
    },
  );

  test(
    'task details keep punctuation, newlines, order and malformed metadata',
    () {
      const plan = Plan(
        'Встреча',
        note: 'Текст (пример)\n100% %0A %7C\r\n@start(дата)',
        checklist: [TaskStep('A | (B) %7C', done: true), TaskStep('Ещё один')],
        subtasks: [TaskStep('Позвонить (вечером)')],
      );
      expect(plan.markdown, isNot(contains('\n')));
      final parsed = Plan.parse(plan.markdown);
      expect(parsed.note, plan.note);
      expect(parsed.checklist.first.title, plan.checklist.first.title);
      expect(parsed.checklist.first.done, isTrue);
      expect(parsed.subtasks.single.title, plan.subtasks.single.title);
      expect(parsed.markdown, plan.markdown);
      for (final raw in [
        'A @check([ ] )',
        'A @sub([ ] x|due=2027-02-31)',
        'А @sub([ ] x|remind=2027-10-01)',
        'Б @check([ ] x|due=2027-10-01)',
      ]) {
        expect(Plan.parse(raw).title, raw);
      }
    },
  );

  test(
    'moving a task keeps steps, note, dates, and layout in one guarded write',
    () async {
      const tail = '\n\n<!-- memento-layout:v1 [[100,50]] -->';
      final repo = _Repo(
        '- [ ] Встреча @area(Дом) @project(Ремонт) @note(А%0AБ) @sub([ ] Звонок|due=2030-01-01) @check([x] Договор) @repeat(monthly:31)$tail',
      );
      final planner = Planner(repo);
      final task = (await planner.load()).single;
      final assigned = task.plan.revise(
        group: (area: 'Работа', project: 'Выставка'),
      );
      await planner.update(task, plan: assigned);
      expect(repo.source, endsWith(tail));
      expect(
        (await planner.load()).single.plan.markdown,
        task.plan.markdown.replaceFirst(
          '@area(Дом) @project(Ремонт)',
          '@area(Работа) @project(Выставка)',
        ),
      );
      await expectLater(planner.update(task, plan: assigned), throwsStateError);
    },
  );

  test(
    'repeating tasks reset steps, shift child reminders and preserve history',
    () {
      final p = Plan(
        'Сдать',
        note: 'План',
        start: DateTime(2027, 1, 1),
        repeat: Repeat.weekly,
        subtasks: [
          TaskStep(
            'Печать',
            done: true,
            start: DateTime(2027, 1, 1),
            due: DateTime(2027, 1, 3),
            reminder: DateTime(2027, 1, 2, 10, 30),
          ),
        ],
        checklist: const [TaskStep('Подпись', done: true)],
      );
      final next = Plan.parse(p.markdown).next(DateTime(2027, 1, 2))!;
      expect(next.checklist.single.done, isFalse);
      expect(next.subtasks.single.done, isFalse);
      expect(next.subtasks.single.start, DateTime(2027, 1, 8));
      expect(next.subtasks.single.due, DateTime(2027, 1, 10));
      expect(next.subtasks.single.reminder, DateTime(2027, 1, 9, 10, 30));
      expect(next.note, p.note);
      expect(p.archived.hasReminder, isFalse);
      expect(p.archived.subtasks.single.done, isTrue);
      expect(p.archived.checklist.single.done, isTrue);
    },
  );

  testWidgets(
    'subtasks affect schedule and replace only their pending notifications',
    (tester) async {
      final repo = _Repo('- [ ] Отчёт @remind(2099-03-09T10:00)');
      const channel = MethodChannel('memento/reminders');
      final messenger = tester.binding.defaultBinaryMessenger;
      final entries = <List>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        entries.add(call.arguments as List);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final queue = MacReminders();
      const child =
          ' @sub([ ] Отправить|start=2099-03-01|remind=2099-03-02T11:00)';
      final raw = repo.source + child;
      final task = tasksIn('Дела', raw).single;
      expect(task.nextDate, DateTime(2099, 3, 1));
      expect(task.list(DateTime(2099, 3, 1)), TaskList.today);
      await queue.refresh(repo);
      await queue.refresh(repo, path: Planner.inbox, content: raw);
      expect(entries.last.map((e) => e['title']), ['Отправить', 'Отчёт']);
      expect(entries.last.first['note'], 'Отчёт');
      expect(entries.last.first['id'], isNot(entries.last.last['id']));
      final checked = raw.replaceFirst('@sub([ ]', '@sub([x]');
      await queue.refresh(repo, path: Planner.inbox, content: checked);
      expect(entries.last.single['title'], 'Отчёт');
      expect(tasksIn('Дела', checked).single.nextDate, DateTime(2099, 3, 9));
      await queue.refresh(
        repo,
        path: Planner.inbox,
        content: raw.replaceFirst('- [ ]', '- [x]'),
      );
      expect(entries.last, isEmpty);
      await queue.refresh(
        repo,
        path: Planner.inbox,
        content: '- [ ] Проект$child',
      );
      expect(entries.last.single['title'], 'Отправить');
      await queue.refresh(repo, path: Planner.inbox, content: '- [ ] Проект');
      expect(entries.last, isEmpty);
    },
  );
}
