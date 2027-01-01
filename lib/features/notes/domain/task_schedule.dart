import 'planner.dart';

DateTime dateOnly(DateTime day) => DateTime(day.year, day.month, day.day);

Map<DateTime, List<NoteTask>> calendarDays(Iterable<NoteTask> tasks) {
  final days = <DateTime, List<NoteTask>>{};
  for (final task in tasks) {
    if (task.done) continue;
    final p = task.plan;
    final dates = <DateTime?>[
      p.start,
      p.due,
      p.reminder,
      for (final step in p.subtasks)
        if (!step.done) ...[step.start, step.due, step.reminder],
    ];
    for (final d in dates.whereType<DateTime>().map(dateOnly).toSet()) {
      (days[d] ??= []).add(task);
    }
  }
  return days;
}

// Unranked tasks follow the existing date, note and line order. Only the
// dragged task needs a persisted key, even across separate Markdown files.
String taskOrder(NoteTask task) {
  final date = task.nextDate;
  final day = date == null ? '00000000' : dayKey(date).replaceAll('-', '');
  final path = task.path.codeUnits
      .map((n) => n.toRadixString(16).padLeft(4, '0'))
      .join();
  // Different sections can generate equal ranks before a combined view.
  final prefix = task.plan.order.isEmpty ? '8$day' : task.plan.order;
  return '$prefix${path}0000${task.index.toRadixString(16).padLeft(8, '0')}8';
}

String betweenOrders(String? lower, String? upper) {
  if (lower != null && upper != null && lower.compareTo(upper) >= 0) {
    throw StateError('Порядок задач изменился. Обновите список.');
  }
  const digits = '0123456789abcdef';
  final key = StringBuffer();
  for (int i = 0; ; i++) {
    final left = lower != null && i < lower.length
        ? digits.indexOf(lower[i])
        : 0;
    final right = upper != null && i < upper.length
        ? digits.indexOf(upper[i])
        : 16;
    if (right - left > 1) return '$key${digits[(left + right) ~/ 2]}';
    key.write(digits[left]);
    if (left < right) upper = null;
  }
}

List<NoteTask> orderedTasks(
  Iterable<NoteTask> tasks, {
  bool chronological = false,
}) {
  final list = tasks.toList();
  if (!list.any((t) => t.plan.order.isNotEmpty)) return list;
  final keys = {for (final task in list) task: taskOrder(task)};
  list.sort((a, b) {
    if (chronological) {
      final byDay = (a.nextDate?.millisecondsSinceEpoch ?? 0).compareTo(
        b.nextDate?.millisecondsSinceEpoch ?? 0,
      );
      if (byDay != 0) return byDay;
    }
    final rank = keys[a]!.compareTo(keys[b]!);
    if (rank != 0) return rank;
    return a.path == b.path
        ? a.index.compareTo(b.index)
        : a.path.compareTo(b.path);
  });
  return list;
}

Plan insertTask(
  NoteTask task,
  List<NoteTask> group,
  int index, {
  String? section,
}) {
  final others = group.where((t) => t != task).toList();
  final position = group.take(index).where((t) => t != task).length;
  final before = position == 0 ? null : taskOrder(others[position - 1]);
  final after = position == others.length ? null : taskOrder(others[position]);
  return task.plan.revise(
    section: section,
    order: betweenOrders(before, after),
  );
}
