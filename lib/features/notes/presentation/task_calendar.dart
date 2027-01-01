import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';
import '../domain/periodic_notes.dart';
import 'task_editor.dart';

const calendarMonths = [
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

class TaskCalendar extends StatelessWidget {
  const TaskCalendar({
    super.key,
    required this.day,
    required this.notePaths,
    required this.actions,
    required this.days,
    required this.select,
  });
  final DateTime day;
  final Set<String> notePaths;
  final Widget actions;
  final Map<DateTime, List<NoteTask>> days;
  final ValueChanged<DateTime> select;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), accent = theme.colorScheme.primary;
    final today = todayDate();
    final month = DateTime(day.year, day.month);
    final first = month.weekday - 1;
    final length = DateUtils.getDaysInMonth(day.year, day.month);
    final height = MediaQuery.textScalerOf(context).scale(18) + 24;
    void move(int delta) {
      final next = DateUtils.addMonthsToMonthDate(month, delta);
      select(
        DateTime(
          next.year,
          next.month,
          math.min(day.day, DateUtils.getDaysInMonth(next.year, next.month)),
        ),
      );
    }

    Widget cell(int n) {
      if (n < 1 || n > length) return SizedBox(height: height);
      final date = DateTime(day.year, day.month, n);
      final count = days[date]?.length ?? 0;
      final active = date == day;
      final hasNote = notePaths.contains(NotePeriod.day.path(date));
      final dot = active ? theme.colorScheme.onPrimary : accent;
      return Semantics(
        button: true,
        selected: active,
        label:
            '${dateLabel(date)}, задач $count${hasNote ? ', есть заметка дня' : ''}',
        excludeSemantics: true,
        onTap: () => select(date),
        child: InkWell(
          onTap: () => select(date),
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            key: ValueKey(date),
            height: height,
            duration: motion(context, 160),
            margin: const EdgeInsets.all(2),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              color: active
                  ? accent
                  : count > 0
                  ? accent.withValues(alpha: .065)
                  : Colors.transparent,
              border: Border.all(
                color: today == date ? accent : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$n',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: active
                        ? theme.colorScheme.onPrimary
                        : today == date
                        ? accent
                        : null,
                    fontWeight: count > 0 || active
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 7,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (hasNote)
                        Icon(
                          Icons.article_rounded,
                          size: 9,
                          color: dot,
                          key: ValueKey('journal-${dayKey(date)}'),
                        ),
                      for (int i = 0; i < math.min(count, 3); i++)
                        Container(
                          width: 4,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: dot,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${calendarMonths[day.month - 1]} ${day.year}',
                style: theme.textTheme.titleMedium,
              ),
            ),
            Tool(
              Icons.today_outlined,
              'К сегодняшнему дню',
              () => select(today),
            ),
            Tool(Icons.chevron_left, 'Предыдущий месяц', () => move(-1)),
            Tool(Icons.chevron_right, 'Следующий месяц', () => move(1)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final name in ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'])
              Expanded(
                child: Center(
                  child: Text(name, style: theme.textTheme.labelSmall),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedSize(
          duration: motion(context),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: motion(context, 170),
            child: Table(
              key: ValueKey(month),
              children: [
                for (int row = 0; row * 7 < first + length; row++)
                  TableRow(
                    children: [
                      for (int col = 0; col < 7; col++)
                        cell(row * 7 + col - first + 1),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        actions,
        const SizedBox(height: 16),
        Text(
          '${dateLabel(day)}  ·  ${days[day]?.length ?? 0}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
