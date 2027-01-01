import '../notes/domain/document_layout.dart';
import '../notes/domain/note_repository.dart';
import '../notes/domain/note_search.dart';
import '../notes/domain/periodic_notes.dart';
import '../notes/domain/planner.dart';
import '../notes/domain/task_schedule.dart';
import 'extension_manifest.dart';

class ExtensionData {
  ExtensionData(this.tasks, this.notes, this.days);
  final List<NoteTask> tasks;
  final Map<String, String> notes;
  final Set<String> days;

  static Future<ExtensionData> load(
    NoteRepository repo, {
    required bool includeNotes,
  }) async {
    final notes = <String, String>{};
    final days = <String>{};
    final tasks = await Planner(repo).load(
      onDocument: (path, raw) {
        if (includeNotes) notes[path] = DocumentLayout.searchable(raw);
        if (path.startsWith('${NotePeriod.day.folder}/') &&
            path.split('/').length == 2) {
          days.add(path.split('/').last);
        }
      },
    );
    return ExtensionData(tasks, notes, days);
  }

  Map<String, Object> input(Set<ExtensionAccess> access) {
    final canReadCalendar = access.contains(ExtensionAccess.calendarRead);
    final calendar = canReadCalendar
        ? {
            for (final entry in calendarDays(tasks).entries)
              dayKey(entry.key): entry.value.length,
          }
        : const <String, int>{};
    return {
      'access': access.map((a) => a.id).toList(),
      if (access.contains(ExtensionAccess.notesRead)) 'notes': notes,
      if (access.contains(ExtensionAccess.tasksRead))
        'items': [
          for (final task in tasks.take(500))
            {
              'title': task.plan.title,
              'project': task.plan.project,
              'done': task.done,
              if (task.plan.start case final start?) 'start': dayKey(start),
              if (task.plan.due case final due?) 'due': dayKey(due),
              if (task.plan.reminder case final time?)
                'reminder': minuteKey(time),
            },
        ],
      if (canReadCalendar)
        'calendar': {
          for (final day in {...days, ...calendar.keys})
            day: {'count': calendar[day] ?? 0, 'daily': days.contains(day)},
        },
    };
  }
}

enum ActionKind {
  open('notes.open', ExtensionAccess.notesRead, 'Открыть заметку'),
  create('notes.create', ExtensionAccess.notesWrite, 'Создать заметку'),
  append('notes.append', ExtensionAccess.notesWrite, 'Дополнить заметку'),
  add('tasks.create', ExtensionAccess.tasksWrite, 'Добавить задачу'),
  complete('tasks.complete', ExtensionAccess.tasksWrite, 'Завершить задачу'),
  calendar('calendar.open', ExtensionAccess.calendarRead, 'Открыть календарь'),
  daily('calendar.daily', ExtensionAccess.calendarRead, 'Открыть заметку дня');

  const ActionKind(this.id, this.access, this.label);
  final String id, label;
  final ExtensionAccess access;
}

class ExtensionAction {
  const ExtensionAction(this.kind, this.target, this.text);
  final ActionKind kind;
  final String target, text;

  factory ExtensionAction.decode(Object? raw) {
    if (raw is! Map) throw const FormatException();
    final kind = ActionKind.values
        .where((a) => a.id == raw['kind'])
        .firstOrNull;
    final target = raw['target'] ?? '', text = raw['text'] ?? '';
    if (kind == null ||
        target is! String ||
        text is! String ||
        target.length > 1024 ||
        text.length > 4096 ||
        RegExp(r'[\x00-\x1f]').hasMatch(target) ||
        text.contains('\x00')) {
      throw const FormatException('Неверный формат действия');
    }
    return ExtensionAction(kind, target, text);
  }

  ExtensionRequest prepare(ExtensionData data, Set<ExtensionAccess> grants) {
    void require(ExtensionAccess a) {
      if (!grants.contains(a)) {
        throw FormatException('Требуется разрешение «${a.label}»');
      }
    }

    require(kind.access);
    DateTime date() {
      final day = DateTime.tryParse(target);
      if (day == null ||
          dayKey(day) != target ||
          day.year < 1 ||
          day.year > 9999) {
        throw const FormatException('Неверная дата');
      }
      return day;
    }

    const invalid = FormatException('Проверьте данные действия');
    switch (kind) {
      case ActionKind.open:
      case ActionKind.append:
        require(ExtensionAccess.notesRead);
        if (!data.notes.containsKey(target) ||
            kind == ActionKind.append && text.trim().isEmpty) {
          throw invalid;
        }
        return ExtensionRequest(this, target, original: data.notes[target]);
      case ActionKind.create:
        if (target.trim() != target ||
            target.isEmpty ||
            target == '.' ||
            target == '..' ||
            target.length > 150 ||
            RegExp(r'[/\\:]').hasMatch(target)) {
          throw invalid;
        }
        return ExtensionRequest(this, target);
      case ActionKind.add:
        if (text.trim().isEmpty ||
            text.length > 500 ||
            RegExp(r'[\r\n]').hasMatch(text) ||
            Plan.parse(text.trim()).title != text.trim()) {
          throw invalid;
        }
        return ExtensionRequest(
          this,
          Planner.inbox,
          day: target.isEmpty ? null : date(),
        );
      case ActionKind.complete:
        require(ExtensionAccess.tasksRead);
        final index = int.tryParse(target);
        if (index == null ||
            index < 1 ||
            index > 500 ||
            index > data.tasks.length) {
          throw invalid;
        }
        final task = data.tasks[index - 1];
        if (task.done) throw invalid;
        return ExtensionRequest(this, task.path, task: task);
      case ActionKind.calendar:
        return ExtensionRequest(this, target, day: date());
      case ActionKind.daily:
        final day = date();
        final create = !data.days.contains(target);
        if (create) require(ExtensionAccess.notesWrite);
        return ExtensionRequest(
          this,
          NotePeriod.day.path(day),
          day: day,
          createDaily: create,
        );
    }
  }
}

class ExtensionRequest {
  const ExtensionRequest(
    this.action,
    this.path, {
    this.day,
    this.task,
    this.original,
    this.createDaily = false,
    this.dailyContent,
  });
  final ExtensionAction action;
  final String path;
  final DateTime? day;
  final NoteTask? task;
  final String? original;
  final bool createDaily;
  final String? dailyContent;
  Future<ExtensionRequest> withDailyContent(NoteRepository repo) async {
    if (!createDaily) return this;
    const period = NotePeriod.day;
    final template =
        await PeriodicNotes(repo).template(period) ?? period.defaultTemplate;
    return ExtensionRequest(
      action,
      path,
      day: day,
      createDaily: true,
      dailyContent: period.render(template, day!, DateTime.now()),
    );
  }

  bool get writes =>
      createDaily ||
      const {
        ActionKind.create,
        ActionKind.append,
        ActionKind.add,
        ActionKind.complete,
      }.contains(action.kind);
  String get label => createDaily ? 'Создать заметку дня' : action.kind.label;
  String get preview => [
    path,
    if (action.kind == ActionKind.add && day != null)
      'Начало · ${dayKey(day!)}',
    if (createDaily)
      dailyContent ?? 'Шаблон дня'
    else if (task != null)
      task!.plan.title
    else if (action.text.isNotEmpty)
      action.text,
    if (task?.plan.repeat != null) 'Будет запланирован следующий повтор.',
  ].join('\n\n');

  Future<void> apply(NoteRepository repo) async {
    final planner = Planner(repo);
    switch (action.kind) {
      case ActionKind.calendar:
        return;
      case ActionKind.create:
        await repo.createNote('', path, initialContent: action.text);
      case ActionKind.add:
        await planner.add(Plan(action.text.trim(), start: day));
      case ActionKind.complete:
        await planner.update(task!);
      case ActionKind.daily when createDaily:
        await PeriodicNotes(
          repo,
        ).open(NotePeriod.day, day!, initialContent: dailyContent);
      case ActionKind.daily:
      case ActionKind.open:
      case ActionKind.append:
        if (!flattenNotes(await repo.loadTree()).any((n) => n.id == path)) {
          throw StateError('Заметка больше не существует');
        }
        if (action.kind != ActionKind.append) return;
        final raw = await repo.readNote(path);
        final body = DocumentLayout.searchable(raw);
        if (body != original) {
          throw StateError('Заметка изменилась. Повторите действие.');
        }
        final separator = body.isEmpty || body.endsWith('\n')
            ? ''
            : body.contains('\r\n')
            ? '\r\n'
            : '\n';
        await repo.writeNote(
          path,
          '$body$separator${action.text}${raw.substring(body.length)}',
        );
    }
  }
}
