import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/domain/planner.dart';
import 'package:memento/features/notes/domain/task_schedule.dart';
import 'package:memento/features/notes/domain/task_search.dart';
import 'package:memento/features/notes/domain/quick_entry.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/note_tree_node.dart';

class _Notes extends Fake implements NoteRepository {
  final Map<String, String> data;
  _Notes(this.data);
  @override
  Future<List<NoteTreeNode>> loadTree() async => [
    for (final name in data.keys) NoteTreeNode(id: name, title: name),
  ];
  @override
  Future<String> readNote(String path) async => data[path]!;
  @override
  Future<void> writeNote(String path, String content) async =>
      data[path] = content;
}

void main() {
  final now = DateTime(2027, 12, 31, 12);
  QuickEntry parse(String text) => QuickEntry.parse(text, now);
  test(
    'Russian quick entry recognizes weekdays, relative days and local times',
    () {
      final call = parse('Завтра в 09:15 Позвонить');
      expect(call.title, 'Позвонить');
      expect(call.start, DateTime(2028, 1, 1));
      expect(call.reminder, DateTime(2028, 1, 1, 9, 15));
      expect(parse('Запись послезавтра').start, DateTime(2028, 1, 2));
      expect(parse('Встреча в пятницу').start, DateTime(2028, 1, 7));
      expect(parse('Сдать к пятнице').due, DateTime(2028, 1, 7));
      expect(parse('Чтение через 2 недели').start, DateTime(2028, 1, 14));
      expect(parse('Полить через 3 дня').start, DateTime(2028, 1, 3));
      expect(parse('Ревью в 11:00').reminder, DateTime(2028, 1, 1, 11));
      expect(parse('Ревью в 14:00').reminder, DateTime(2027, 12, 31, 14));
      expect(parse('План сегодня на год').title, 'План на год');
    },
  );

  test(
    'deadlines, explicit dates, leap years and no accidental conversion',
    () {
      final deadline = parse('Отдать до 29 февраля в 15:40');
      expect(deadline.start, isNull);
      expect(deadline.due, DateTime(2028, 2, 29));
      expect(deadline.reminder, DateTime(2028, 2, 29, 15, 40));
      expect(parse('Письмо 18.07').start, DateTime(2028, 7, 18));
      expect(parse('Акт 18.07.2029').start, DateTime(2029, 7, 18));
      expect(parse('Акт 2029-07-18').start, DateTime(2029, 7, 18));
      for (final text in [
        'Завтра',
        'Заметка 31.04',
        'Книга 29 февраля 2027',
        'Проект 2027-13-10',
        'Почта завтра в 27:00',
        'Кофе сегодня в 09:00',
        'Завтра или послезавтра',
        'Завтрак',
        'Цена 14.99',
      ]) {
        expect(parse(text).title, text, reason: text);
        expect(parse(text).recognized, isFalse);
      }
    },
  );

  test('calendar combines milestones and subtasks once per task and day', () {
    final tasks = tasksIn(
      'A',
      '- [ ] Первая @sub([ ] Ревью|due=2027-03-03|remind=2027-03-03T12:00) @sub([x] Убрано|start=2027-03-02) @start(2027-03-01) @due(2027-03-04) @remind(2027-03-01T10:00)\n- [x] Архив @due(2027-03-02)\n- [ ] Другая @due(2027-03-04)',
    );
    final days = calendarDays(tasks);
    expect(days.length, 3);
    expect(days[DateTime(2027, 3, 1)], hasLength(1));
    expect(days[DateTime(2027, 3, 2)], isNull);
    expect(days[DateTime(2027, 3, 3)], hasLength(1));
    expect(days[DateTime(2027, 3, 4)], hasLength(2));
  });

  test(
    'manual ordering persists across files and never moves Markdown blocks',
    () async {
      const raw =
          '- [ ] Начало\n- [ ] Конец\n\n<!-- memento-layout:v1 [[45,100],[60,10]] -->';
      final repo = _Notes({
        'А': raw,
        'Б': '- [ ] Вставка @project(План) @note(Заметка)',
      });
      final planner = Planner(repo);
      final list = await planner.load();
      await planner.update(list.last, plan: insertTask(list.last, list, 1));
      final ordered = orderedTasks(await planner.load());
      expect(ordered.map((t) => t.plan.title), ['Начало', 'Вставка', 'Конец']);
      expect(repo.data['А'], raw);
      expect(ordered[1].plan.note, 'Заметка');
      await planner.update(
        ordered[0],
        plan: insertTask(ordered[0], ordered, 3),
      );
      expect(orderedTasks(await planner.load()).last.plan.title, 'Начало');
      await expectLater(
        planner.update(list.last, plan: insertTask(list.last, list, 0)),
        throwsStateError,
      );
    },
  );

  test('fractional keys allow repeated insertion beside adjacent keys', () {
    var right = '81';
    for (int i = 0; i < 150; i++) {
      final key = betweenOrders('8', right);
      expect(key.compareTo('8'), greaterThan(0));
      expect(key.compareTo(right), lessThan(0));
      right = key;
    }
    expect(() => betweenOrders('8', '8'), throwsStateError);
  });

  test('project sections have scoped catalogs and survive rollover', () async {
    final repo = _Notes({
      Planner.inbox:
          '- @project(Дом)\n- [ ] Посев @project(Сад) @section(Май) @order(a) @repeat(daily)',
    });
    final planner = Planner(repo);
    const home = (area: '', project: 'Дом');
    await planner.createSection(home, 'Кухня (свет)');
    final catalog = TaskCatalog();
    final plan = (await planner.load(catalog: catalog)).single.plan;
    expect(catalog.sections[home], {'Кухня (свет)'});
    expect(catalog.sections[plan.group], {'Май'});
    expect(plan.next(now)!.section, 'Май');
    expect(plan.next(now)!.order, 'a');
    expect(plan.archived.section, 'Май');
    expect(plan.archived.order, isEmpty);
    expect(plan.revise(group: home).section, isEmpty);
    expect(() => planner.createSection(home, ' '), throwsArgumentError);
  });

  test('merged sections with equal ranks still allow a drop in between', () {
    final group = orderedTasks(
      tasksIn(
        'Задачи',
        '- [ ] Один @section(А) @order(4)\n- [ ] Два @section(Б) @order(4)\n- [ ] Три',
      ),
    );
    final moved = insertTask(group.last, group, 1);
    final result = orderedTasks([
      ...group.take(2),
      NoteTask('Задачи', 2, '', moved, false),
    ]);
    expect(result.map((t) => t.plan.title), ['Один', 'Три', 'Два']);
  });

  test('task search combines visible fields without leaking metadata', () {
    final task = tasksIn(
      'Документы/Идеи',
      '- [ ] Съёмка @area(Студия) @project(Волга) @section(План) @tag(Фото) @order(abcd1234) @note(Площадь) @sub([ ] Организовать встречу) @check([x] Карта)',
    ).single;
    expect(
      TaskSearch('съемка фото ПЛАН площадь карта встречу').matches(task),
      isTrue,
    );
    expect(TaskSearch('идеи волга #фото').matches(task), isTrue);
    expect(TaskSearch('  ').matches(task), isTrue);
    expect(TaskSearch('abcd1234').matches(task), isFalse);
    expect(TaskSearch('площадь пропуск').matches(task), isFalse);
    expect(TaskSearch('площадь').detail(task.plan), isNull);
  });
}
