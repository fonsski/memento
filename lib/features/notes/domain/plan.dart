import 'dart:math' as math;

String dayKey(DateTime d) => d.toIso8601String().split('T').first;
String minuteKey(DateTime d) => d.toIso8601String().substring(0, 16);
String clockLabel(DateTime d) => minuteKey(d).substring(11);

enum Repeat { daily, weekly, monthly, yearly }

String _escape(String name) => name
    .replaceAll('%', '%25')
    .replaceAll('\n', '%0A')
    .replaceAll('\r', '%0D')
    .replaceAll('(', '%28')
    .replaceAll(')', '%29');
String _read(String name) => name
    .replaceAll('%0A', '\n')
    .replaceAll('%0D', '\r')
    .replaceAll('%28', '(')
    .replaceAll('%29', ')')
    .replaceAll('%25', '%');

class TaskStep {
  const TaskStep(
    this.title, {
    this.done = false,
    this.start,
    this.due,
    this.reminder,
  });
  final String title;
  final bool done;
  final DateTime? start, due, reminder;

  TaskStep toggle() =>
      TaskStep(title, done: !done, start: start, due: due, reminder: reminder);

  String get markdown => [
    '[${done ? "x" : " "}] ${_escape(title).replaceAll("|", "%7C")}',
    if (start != null) 'start=${dayKey(start!)}',
    if (due != null) 'due=${dayKey(due!)}',
    if (reminder != null) 'remind=${minuteKey(reminder!)}',
  ].join('|');

  static TaskStep? parse(String raw, {required bool checklist}) {
    final parts = raw.split('|');
    if (checklist && parts.length > 1) return null;
    final match = RegExp(r'^\[([xX ])\] (.+)$').firstMatch(parts.first);
    if (match == null || match[2]!.trim().isEmpty) return null;
    final dates = <String, DateTime>{};
    for (final field in parts.skip(1)) {
      final pair = field.split('=');
      final key = pair.first;
      if (pair.length != 2 ||
          !const {'start', 'due', 'remind'}.contains(key) ||
          dates.containsKey(key)) {
        return null;
      }
      final date = DateTime.tryParse(pair.last);
      if (date == null ||
          date.year < 1 ||
          date.year > 9999 ||
          (key == 'remind' ? minuteKey(date) : dayKey(date)) != pair.last) {
        return null;
      }
      dates[key] = date;
    }
    return TaskStep(
      _read(match[2]!.replaceAll('%7C', '|')),
      done: match[1] != ' ',
      start: dates['start'],
      due: dates['due'],
      reminder: dates['remind'],
    );
  }
}

class Plan {
  const Plan(
    this.title, {
    this.start,
    this.due,
    this.someday = false,
    this.area = '',
    this.project = '',
    this.section = '',
    this.order = '',
    this.tags = const [],
    this.note = '',
    this.subtasks = const [],
    this.checklist = const [],
    this.repeat,
    this.reminder,
    this.anchorDay,
  });
  final String title, area, project, section, order;
  final List<String> tags;
  final String note;
  final List<TaskStep> subtasks, checklist;

  final DateTime? start, due, reminder;
  final Repeat? repeat;
  final int? anchorDay;
  final bool someday;

  bool get hasReminder =>
      reminder != null || subtasks.any((s) => s.reminder != null);
  ProjectKey get group => (area: area, project: project);

  Plan revise({
    ProjectKey? group,
    String? section,
    String? order,
    List<TaskStep>? checklist,
    List<TaskStep>? subtasks,
  }) => Plan(
    title,
    start: start,
    due: due,
    reminder: reminder,
    someday: someday,
    repeat: repeat,
    anchorDay: anchorDay,
    tags: tags,
    area: group?.area ?? area,
    project: group?.project ?? project,
    section:
        section ?? (group != null && group != this.group ? '' : this.section),
    order: order ?? this.order,
    note: note,
    checklist: checklist ?? this.checklist,
    subtasks: subtasks ?? this.subtasks,
  );

  String get markdown => [
    title,
    if (area.isNotEmpty) '@area(${_escape(area)})',
    if (project.isNotEmpty) '@project(${_escape(project)})',
    if (section.isNotEmpty) '@section(${_escape(section)})',
    if (order.isNotEmpty) '@order($order)',
    for (final tag in tags) '@tag(${_escape(tag)})',
    if (note.isNotEmpty) '@note(${_escape(note)})',
    for (final step in subtasks) '@sub(${step.markdown})',
    for (final step in checklist) '@check(${step.markdown})',
    if (someday) '@someday',
    if (start != null) '@start(${dayKey(start!)})',
    if (due != null) '@due(${dayKey(due!)})',
    if (repeat != null)
      '@repeat(${repeat!.name}${anchorDay == null ? "" : ":$anchorDay"})',
    if (reminder != null) '@remind(${minuteKey(reminder!)})',
  ].join(' ');

  static final _suffix = RegExp(
    r' (?:@(start|due|area|project|section|order|tag|repeat|remind|note|sub|check)\(([^()\n]+)\)|@someday)$',
  );
  factory Plan.parse(String raw) {
    DateTime? start, due, reminder;
    bool someday = false;
    String project = '', area = '', section = '', order = '';
    Repeat? repeat;
    int? anchor;
    final tags = <String>[];
    String note = '';
    final subtasks = <TaskStep>[], checklist = <TaskStep>[];
    var title = raw.trim();
    parse:
    while (true) {
      final m = _suffix.firstMatch(title);
      if (m == null) break;
      final value = m[2] ?? '';
      switch (m[1]) {
        case null:
          someday = true;
        case 'note':
          if (note.isNotEmpty) break parse;
          note = _read(value);
        case 'sub':
        case 'check':
          final isCheck = m[1] == 'check';
          final step = TaskStep.parse(value, checklist: isCheck);
          if (step == null) break parse;
          (isCheck ? checklist : subtasks).add(step);
        case 'area':
          area = _read(value);
        case 'section':
          section = _read(value);
        case 'order':
          if (!RegExp(r'^[0-9a-f]*[1-9a-f]$').hasMatch(value)) break parse;
          order = value;
        case 'project':
          project = _read(value);
        case 'tag':
          tags.insert(0, _read(value));
        case 'repeat':
          final parts = value.split(':');
          final rule = Repeat.values
              .where((r) => r.name == parts.first)
              .firstOrNull;
          if (rule == null || parts.length > 2) break parse;
          if (parts.length == 2) {
            final n = int.tryParse(parts.last);
            if (n == null || n < 1 || n > 31) break parse;
            anchor = n;
          }
          repeat = rule;
        default:
          final date = DateTime.tryParse(value);
          if (date == null || date.year < 1 || date.year > 9999) break parse;
          if (m[1] == 'remind') {
            if (minuteKey(date) != value) break parse;
            reminder = date;
          } else {
            if (dayKey(date) != value) break parse;
            if (m[1] == 'start') {
              start = date;
            } else {
              due = date;
            }
          }
      }
      title = title.substring(0, m.start);
    }
    return Plan(
      title,
      start: start,
      due: due,
      someday: someday,
      area: area,
      project: project,
      section: section,
      order: order,
      tags: tags,
      repeat: repeat,
      reminder: reminder,
      note: note,
      subtasks: subtasks.reversed.toList(),
      checklist: checklist.reversed.toList(),
      anchorDay: anchor,
    );
  }

  Plan get archived => Plan(
    title,
    start: start,
    due: due,
    area: area,
    project: project,
    section: section,
    tags: tags,
    note: note,
    checklist: checklist,
    subtasks: [
      for (final s in subtasks)
        TaskStep(s.title, done: s.done, start: s.start, due: s.due),
    ],
  );

  static int _dayNumber(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  Plan? next(DateTime now) {
    final rule = repeat;
    if (rule == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final base = start ?? due ?? reminder ?? today;
    final first = DateTime(base.year, base.month, base.day);
    DateTime date;
    int? anchor;
    if (rule == Repeat.daily || rule == Repeat.weekly) {
      final days = rule == Repeat.daily ? 1 : 7;
      final times = math.max(
        1,
        (_dayNumber(today) - _dayNumber(first)) ~/ days + 1,
      );
      date = DateTime(first.year, first.month, first.day + times * days);
    } else {
      anchor = anchorDay ?? first.day;
      final months = rule == Repeat.monthly ? 1 : 12;
      final elapsed =
          (today.year - first.year) * 12 + today.month - first.month;
      var n = math.max(1, elapsed ~/ months);
      do {
        final month = first.month + n * months;
        final last = DateTime(first.year, month + 1, 0);
        date = DateTime(last.year, last.month, math.min(anchor, last.day));
        n++;
      } while (!date.isAfter(today));
    }
    final diff = _dayNumber(date) - _dayNumber(first);
    DateTime? shift(DateTime? d) => d == null
        ? null
        : DateTime(d.year, d.month, d.day + diff, d.hour, d.minute);
    return Plan(
      title,
      start: start == null && due != null ? null : date,
      due: shift(due),
      area: area,
      project: project,
      section: section,
      order: order,
      tags: tags,
      repeat: rule,
      anchorDay: anchor,
      reminder: shift(reminder),
      note: note,
      checklist: [for (final s in checklist) TaskStep(s.title)],
      subtasks: [
        for (final s in subtasks)
          TaskStep(
            s.title,
            start: shift(s.start),
            due: shift(s.due),
            reminder: shift(s.reminder),
          ),
      ],
    );
  }
}

typedef ProjectKey = ({String area, String project});

class TaskCatalog {
  final notePaths = <String>{};
  final areas = <String>{};
  final projects = <ProjectKey>{};
  final tags = <String>{};
  final sections = <ProjectKey, Set<String>>{};
  void include(Plan p) {
    if (p.area.isNotEmpty) areas.add(p.area);
    if (p.project.isNotEmpty) projects.add((area: p.area, project: p.project));
    if (p.project.isNotEmpty && p.section.isNotEmpty) {
      (sections[p.group] ??= {}).add(p.section);
    }
    tags.addAll(p.tags);
  }
}
