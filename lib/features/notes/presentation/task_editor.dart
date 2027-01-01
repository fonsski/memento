import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';
import '../domain/quick_entry.dart';
import 'task_steps.dart';

const repeatNames = {
  Repeat.daily: 'Каждый день',
  Repeat.weekly: 'Каждую неделю',
  Repeat.monthly: 'Каждый месяц',
  Repeat.yearly: 'Каждый год',
};
String dateLabel(DateTime d) =>
    '${d.day} ${monthNames[d.month - 1]}${d.year == DateTime.now().year ? "" : " ${d.year}"}';
DateTime todayDate() => DateUtils.dateOnly(DateTime.now());

String stepSchedule(TaskStep step) => [
  if (step.start case final DateTime d) 'С ${dateLabel(d)}',
  if (step.due case final DateTime d) 'До ${dateLabel(d)}',
  if (step.reminder case final DateTime d)
    'Напомнить ${dateLabel(d)}, ${clockLabel(d)}',
].join('  ·  ');

Future<TaskStep?> editStep(
  BuildContext context,
  TaskStep? original, {
  required bool checklist,
}) async {
  if (checklist) {
    final name = await editCheckItem(context, original?.title ?? '');
    return name == null ? null : TaskStep(name, done: original?.done ?? false);
  }
  final plan = await editTask(
    context,
    Plan(
      original?.title ?? '',
      start: original?.start,
      due: original?.due,
      reminder: original?.reminder,
    ),
    fresh: original == null,
    child: true,
  );
  return plan == null
      ? null
      : TaskStep(
          plan.title,
          done: original?.done ?? false,
          start: plan.start,
          due: plan.due,
          reminder: plan.reminder,
        );
}

Future<Plan?> editTask(
  BuildContext context,
  Plan plan, {
  bool fresh = false,
  bool child = false,
  TaskCatalog? catalog,
}) async {
  var title = plan.title;
  var note = plan.note;
  final subtasks = [...plan.subtasks], checklist = [...plan.checklist];
  var start = plan.start, due = plan.due;
  var someday = plan.someday;
  var area = plan.area, project = plan.project, tags = plan.tags.join(', ');
  var section = plan.section;
  var sectionRevision = 0;
  var reminder = plan.reminder;
  var repeat = plan.repeat;
  int areaRevision = 0, projectRevision = 0, tagsRevision = 0;
  final library = catalog ?? TaskCatalog();

  return showDialog<Plan>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        void save() {
          if (reminder != null &&
              reminder != plan.reminder &&
              !reminder!.isAfter(DateTime.now())) {
            return;
          }
          if (title.trim().isEmpty) return;
          Navigator.pop(
            context,
            Plan(
              title.trim(),
              note: note.trim(),
              subtasks: subtasks,
              checklist: checklist,
              start: start,
              due: due,
              someday: someday,
              area: area.trim(),
              project: project.trim(),
              section: project.trim().isEmpty ? '' : section.trim(),
              order: plan.order,
              tags: tags
                  .split(',')
                  .map((t) => t.trim().replaceFirst(RegExp(r'^#+'), ''))
                  .where((t) => t.isNotEmpty)
                  .toSet()
                  .toList(),
              repeat: repeat,
              reminder: reminder,
              anchorDay:
                  repeat == plan.repeat &&
                      start == plan.start &&
                      due == plan.due
                  ? plan.anchorDay
                  : null,
            ),
          );
        }

        Future<void> pick(bool deadline) async {
          final date = await showDialog<DateTime>(
            context: context,
            builder: (_) => _Calendar((deadline ? due : start) ?? todayDate()),
          );
          if (date == null || !context.mounted) return;
          change(() {
            if (deadline) {
              due = date;
            } else {
              start = date;
              someday = false;
            }
          });
        }

        Future<void> chooseReminder() async {
          final initial = reminder ?? start ?? due ?? todayDate();
          final day = await showDialog<DateTime>(
            context: context,
            builder: (_) => _Calendar(initial),
          );
          if (day == null || !context.mounted) return;
          final time = await showTimePicker(
            context: context,
            initialTime: reminder == null
                ? const TimeOfDay(hour: 9, minute: 0)
                : TimeOfDay.fromDateTime(reminder!),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(alwaysUse24HourFormat: true),
              child: child!,
            ),
            helpText: 'Время напоминания',
            cancelText: 'Отмена',
            confirmText: 'Готово',
            hourLabelText: 'Часы',
            minuteLabelText: 'Минуты',
          );
          if (time == null || !context.mounted) return;
          change(
            () => reminder = DateTime(
              day.year,
              day.month,
              day.day,
              time.hour,
              time.minute,
            ),
          );
        }

        Widget field(
          String label,
          String value,
          int revision,
          Iterable<String> options,
          ValueChanged<String> write,
          VoidCallback bump, {
          bool multiple = false,
        }) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFormField(
              key: ValueKey('$label-$revision'),
              initialValue: value,
              onChanged: write,
              decoration: InputDecoration(
                labelText: label,
                isDense: true,
                suffixIcon: options.isEmpty
                    ? null
                    : PopupMenuButton<String>(
                        tooltip: 'Выбрать из списка · $label',
                        icon: const Icon(Icons.expand_more, size: 18),
                        onSelected: (v) => change(() {
                          write(
                            multiple && value.trim().isNotEmpty
                                ? '$value, $v'
                                : v,
                          );
                          bump();
                        }),
                        itemBuilder: (_) => [
                          for (final option in options)
                            PopupMenuItem(value: option, child: Text(option)),
                        ],
                      ),
              ),
            ),
          );
        }

        final expired =
            reminder != null &&
            reminder != plan.reminder &&
            !reminder!.isAfter(DateTime.now());
        final theme = Theme.of(context);
        final wide = !child && MediaQuery.sizeOf(context).width >= 810;
        Widget stepSection(List<TaskStep> steps, bool check) {
          Future<void> edit([int? index]) async {
            final value = await editStep(
              context,
              index == null ? null : steps[index],
              checklist: check,
            );
            if (value == null || !context.mounted) return;
            change(() {
              if (index == null) {
                steps.add(value);
              } else {
                steps[index] = value;
              }
            });
          }

          return StepSection(
            steps: steps,
            checklist: check,
            add: () => edit(),
            edit: edit,
            toggle: (i) => change(() => steps[i] = steps[i].toggle()),
            remove: (i) => change(() => steps.removeAt(i)),
            schedule: stepSchedule,
          );
        }

        final details = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              autofocus: true,
              style: theme.textTheme.titleMedium,
              initialValue: title,
              decoration: const InputDecoration(hintText: 'Что нужно сделать?'),
              onChanged: (v) => change(() => title = v),
              onFieldSubmitted: (_) => save(),
            ),

            if (!child) ...[
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('task-note'),
                initialValue: note,
                minLines: wide ? 3 : 1,
                maxLines: 6,
                onChanged: (v) => note = v,
                decoration: const InputDecoration(
                  hintText: 'Заметки к задаче',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 18),
              stepSection(subtasks, false),
              const SizedBox(height: 16),
              stepSection(checklist, true),
            ],
          ],
        );
        void resetSection() {
          section = '';
          sectionRevision++;
        }

        final properties = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!child) ...[
              field(
                'Область',
                area,
                areaRevision,
                library.areas,
                (v) => change(() {
                  area = v;
                  resetSection();
                }),
                () => areaRevision++,
              ),
              field(
                'Проект',
                project,
                projectRevision,
                library.projects
                    .where((g) => g.area == area.trim())
                    .map((g) => g.project),
                (v) => change(() {
                  project = v;
                  resetSection();
                }),
                () => projectRevision++,
              ),
              if (project.trim().isNotEmpty)
                field(
                  'Раздел',
                  section,
                  sectionRevision,
                  library.sections[(
                        area: area.trim(),
                        project: project.trim(),
                      )] ??
                      const <String>{},
                  (v) => section = v,
                  () => sectionRevision++,
                ),
              field(
                'Теги через запятую',
                tags,
                tagsRevision,
                library.tags,
                (v) => change(() => tags = v),
                () => tagsRevision++,
                multiple: true,
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final i in [0, 1, if (!child) 2])
                  ChoiceChip(
                    label: Text(['Сегодня', 'Завтра', 'Когда-нибудь'][i]),
                    selected: i == 2
                        ? someday
                        : start == DateUtils.addDaysToDate(todayDate(), i),
                    onSelected: (selected) => change(() {
                      someday = i == 2 && selected;
                      start = i == 2 || !selected
                          ? null
                          : DateUtils.addDaysToDate(todayDate(), i);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (final e in [
              (false, start, 'Начало', Icons.calendar_today_outlined),
              (true, due, 'Срок', Icons.flag_outlined),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(e.$4, size: 19),
                title: Text(e.$3),
                onTap: () => pick(e.$1),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e.$2 == null ? 'Выбрать дату' : dateLabel(e.$2!),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    if (e.$2 != null)
                      Tool(
                        Icons.close,
                        'Убрать дату',
                        () => change(() {
                          if (e.$1) {
                            due = null;
                          } else {
                            start = null;
                          }
                        }),
                      ),
                  ],
                ),
              ),

            if (!child)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.repeat_rounded, size: 19),
                title: const Text('Повтор'),
                trailing: DropdownButton<int>(
                  key: const ValueKey('repeat-rule'),
                  value: repeat?.index ?? -1,
                  underline: const SizedBox.shrink(),
                  style: Theme.of(context).textTheme.labelMedium,
                  items: [
                    const DropdownMenuItem(
                      value: -1,
                      child: Text('Без повтора'),
                    ),
                    for (final r in Repeat.values)
                      DropdownMenuItem(
                        value: r.index,
                        child: Text(repeatNames[r]!),
                      ),
                  ],
                  onChanged: (i) => change(
                    () => repeat = i == null || i < 0 ? null : Repeat.values[i],
                  ),
                ),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notifications_none_rounded, size: 19),
              title: const Text('Напоминание'),
              subtitle: Text(
                expired
                    ? 'Укажите будущее время'
                    : reminder == null
                    ? 'Выбрать дату и время'
                    : '${dateLabel(reminder!)} · ${clockLabel(reminder!)}',
                style: TextStyle(
                  color: expired ? Theme.of(context).colorScheme.error : null,
                ),
              ),
              onTap: chooseReminder,
              trailing: reminder == null
                  ? null
                  : Tool(
                      Icons.close,
                      'Убрать напоминание',
                      () => change(() => reminder = null),
                    ),
            ),
          ],
        );
        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          title: Text(
            child
                ? (fresh ? 'Новая подзадача' : 'Изменить подзадачу')
                : (fresh ? 'Новая задача' : 'Изменить задачу'),
            style: theme.textTheme.titleLarge,
          ),
          content: SizedBox(
            width: wide ? 840 : 410,
            child: SingleChildScrollView(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: details),
                        const SizedBox(width: 28),
                        Expanded(child: properties),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [details, properties],
                    ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: title.trim().isEmpty || expired ? null : save,
              child: Text(fresh ? 'Добавить' : 'Сохранить'),
            ),
          ],
        );
      },
    ),
  );
}

class _Calendar extends StatefulWidget {
  const _Calendar(this.value);
  final DateTime value;
  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  late DateTime month = DateTime(widget.value.year, widget.value.month);
  @override
  Widget build(BuildContext context) {
    const names = [
      'Январь',
      'Февраль',
      'Март',
      'Апрель',
      'Май',
      'Июнь',
      'Июль',
      'Август',
      'Сентябрь',
      'Октябрь',
      'Ноябрь',
      'Декабрь',
    ];
    final theme = Theme.of(context);
    final start = month.weekday - 1;
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    void move(int i) =>
        setState(() => month = DateUtils.addMonthsToMonthDate(month, i));
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: SizedBox(
        width: 346,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Tool(Icons.chevron_left, 'Предыдущий месяц', () => move(-1)),
                  Text(
                    '${names[month.month - 1]} ${month.year}',
                    style: theme.textTheme.titleSmall,
                  ),
                  Tool(Icons.chevron_right, 'Следующий месяц', () => move(1)),
                ],
              ),
              const SizedBox(height: 12),
              Table(
                children: [
                  TableRow(
                    children: [
                      for (final d in [
                        'Пн',
                        'Вт',
                        'Ср',
                        'Чт',
                        'Пт',
                        'Сб',
                        'Вс',
                      ])
                        Center(
                          child: Text(d, style: theme.textTheme.labelSmall),
                        ),
                    ],
                  ),
                  for (int row = 0; row * 7 < start + count; row++)
                    TableRow(
                      children: [
                        for (
                          int i = row * 7 - start + 1;
                          i <= row * 7 - start + 7;
                          i++
                        )
                          if (i < 1 || i > count)
                            const SizedBox.shrink()
                          else
                            Builder(
                              builder: (context) {
                                final date = DateTime(
                                  month.year,
                                  month.month,
                                  i,
                                );
                                final active = date == widget.value;
                                return InkWell(
                                  onTap: () => Navigator.pop(context, date),
                                  child: Container(
                                    height: 36,
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: active
                                          ? theme.colorScheme.primary
                                          : null,
                                      border: date == todayDate()
                                          ? Border.all(
                                              color: theme.colorScheme.primary,
                                            )
                                          : null,
                                    ),
                                    child: Text(
                                      '$i',
                                      style: TextStyle(
                                        color: active
                                            ? theme.colorScheme.onPrimary
                                            : null,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                      ],
                    ),
                ],
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, todayDate()),
                child: const Text('Сегодня'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
