import 'document_layout.dart';
import 'block_parser.dart';
import 'insert.dart';
import 'note_repository.dart';
import 'note_search.dart';
import 'plan.dart';
import 'periodic_notes.dart';
export 'plan.dart';

enum TaskList { inbox, today, upcoming, someday, done }

class NoteTask {
  const NoteTask(this.path, this.index, this.line, this.plan, this.done);
  final String path, line;
  final int index;
  final Plan plan;
  final bool done;

  DateTime? get nextDate {
    DateTime? earliest;
    void consider(DateTime? start, DateTime? due, DateTime? reminder) {
      final date = start == null && due == null && reminder != null
          ? DateTime(reminder.year, reminder.month, reminder.day)
          : (due == null || start != null && start.isBefore(due) ? start : due);
      if (date != null && (earliest == null || date.isBefore(earliest!))) {
        earliest = date;
      }
    }

    consider(plan.start, plan.due, plan.reminder);
    for (final child in plan.subtasks) {
      if (!child.done) consider(child.start, child.due, child.reminder);
    }
    return earliest;
  }

  TaskList list(DateTime now) {
    if (done) return TaskList.done;
    final date = nextDate;
    if (date != null && !date.isAfter(DateTime(now.year, now.month, now.day))) {
      return TaskList.today;
    }
    if (plan.someday) return TaskList.someday;
    return date == null ? TaskList.inbox : TaskList.upcoming;
  }
}

final _check = RegExp(r'^([ \t]*[-*+][ \t]+\[)([xX ])(\][ \t]+)(.*)$');
String? updateTaskLine(String line, {Plan? plan, bool? checked}) {
  final m = _check.firstMatch(line.trimRight());
  if (m == null) return null;
  final pos = m[1]!.length;
  final revised = plan == null
      ? line
      : line.replaceRange(pos + 1 + m[3]!.length, m.end, plan.markdown);
  if (checked == null) return revised;
  return revised.replaceRange(pos, pos + 1, checked ? 'x' : ' ');
}

Iterable<(int, String)> _lines(String content) sync* {
  String? fence;
  for (final (i, line) in DocumentLayout.searchable(
    content,
  ).split('\n').indexed) {
    final trimmed = line.trim();
    if (fence != null) {
      if (trimmed.startsWith(fence)) fence = null;
      continue;
    }
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fence = trimmed.substring(0, 3);
      continue;
    }
    yield (i, line);
  }
}

Iterable<NoteTask> tasksIn(String path, String content) sync* {
  if (NotePeriod.isTemplate(path)) return;
  for (final (i, line) in _lines(content)) {
    final m = _check.firstMatch(line.trimRight());
    if (m != null && m[4]!.trim().isNotEmpty) {
      yield NoteTask(path, i, line, Plan.parse(m[4]!), m[2] != ' ');
    }
  }
}

Iterable<NoteTask> countdownReminders(String path, String content) sync* {
  if (NotePeriod.isTemplate(path) || !content.contains(Insert.marker)) return;
  for (final (index, block) in parseBlocks(
    DocumentLayout.searchable(content),
  ).indexed) {
    if (!Insert.matches(block)) continue;
    final item = Insert.read(block.text);
    if (item == null || !item.notify) continue;
    final title = item.title.isEmpty ? item.kind.label : item.title;
    yield NoteTask(
      path,
      -1 - index,
      '',
      Plan(title, reminder: DateTime.parse(item.value)),
      false,
    );
  }
}

class Planner {
  const Planner(this.repository, {this.written});
  final void Function(String)? written;
  Future<void> _write(String path, String content) async {
    await repository.writeNote(path, content);
    written?.call(path);
  }

  final NoteRepository repository;
  static const inbox = 'Задачи';

  Future<List<NoteTask>> load({
    TaskCatalog? catalog,
    void Function(String path, String content)? onDocument,
    bool includeCountdownReminders = false,
  }) async {
    final tasks = <NoteTask>[];
    for (final note in flattenNotes(await repository.loadTree())) {
      if (NotePeriod.isTemplate(note.id)) continue;
      catalog?.notePaths.add(note.id);
      final raw = await repository.readNote(note.id);
      onDocument?.call(note.id, raw);
      if (includeCountdownReminders) {
        tasks.addAll(countdownReminders(note.id, raw));
      }
      if (catalog != null && note.id == inbox) {
        for (final (_, line) in _lines(raw)) {
          if (line.startsWith('- @area(') || line.startsWith('- @project(')) {
            final entry = Plan.parse(line);
            if (entry.title == '-') catalog.include(entry);
          }
        }
      }
      for (final task in tasksIn(note.id, raw)) {
        catalog?.include(task.plan);
        tasks.add(task);
      }
    }
    tasks.sort((a, b) {
      final order = (a.nextDate?.millisecondsSinceEpoch ?? 0).compareTo(
        b.nextDate?.millisecondsSinceEpoch ?? 0,
      );
      if (order != 0) return order;
      return a.path == b.path
          ? a.index.compareTo(b.index)
          : a.path.compareTo(b.path);
    });
    return tasks;
  }

  Future<void> update(NoteTask task, {Plan? plan, DateTime? now}) async {
    final lines = (await repository.readNote(task.path)).split('\n');
    if (task.index >= lines.length || lines[task.index] != task.line) {
      throw StateError('Заметка изменилась. Обновите список.');
    }
    final next = plan == null && !task.done
        ? task.plan.next(now ?? DateTime.now())
        : null;
    final revised = updateTaskLine(
      task.line,
      plan: plan ?? next,
      checked: plan == null && next == null ? !task.done : null,
    );
    if (revised == null) throw StateError('Строка задачи изменилась.');
    lines[task.index] = revised;
    if (next != null) {
      final updated = lines.join('\n');
      final body = DocumentLayout.searchable(updated);
      final separator = body.contains('\r\n') ? '\r\n' : '\n';
      final result =
          '$body$separator- [x] ${task.plan.archived.markdown}${updated.substring(body.length)}';
      if (!tasksIn(
        task.path,
        result,
      ).any((t) => t.index == body.split('\n').length)) {
        throw StateError('Закройте блок кода в конце заметки.');
      }
      await _write(task.path, result);
      return;
    }
    await _write(task.path, lines.join('\n'));
  }

  Future<void> add(Plan plan) => _append('- [ ] ${plan.markdown}');

  Future<void> createSection(ProjectKey group, String name) {
    if (group.project.isEmpty || name.trim().isEmpty) {
      throw ArgumentError('Укажите проект и название раздела');
    }
    return _append(
      Plan(
        '-',
        area: group.area,
        project: group.project,
        section: name.trim(),
      ).markdown,
    );
  }

  Future<void> createGroup(ProjectKey group) {
    if (group.area.isEmpty && group.project.isEmpty) {
      throw ArgumentError('Укажите название');
    }
    return _append(
      Plan('-', area: group.area, project: group.project).markdown,
    );
  }

  Future<void> _append(String line) async {
    final tree = await repository.loadTree();
    if (!tree.any((n) => n.id == inbox && !n.isFolder)) {
      await repository.createNote('', inbox);
    }
    final original = await repository.readNote(inbox);
    final body = DocumentLayout.searchable(original);
    final newline = body.contains('\r\n') ? '\r\n' : '\n';
    final separator = body.isEmpty || body.endsWith('\n') ? '' : newline;
    final next = '$body$separator$line${original.substring(body.length)}';
    final index = body.split('\n').length - (separator.isEmpty ? 1 : 0);
    if (!_lines(next).any((entry) => entry.$1 == index)) {
      throw StateError('Закройте блок кода в заметке «Задачи».');
    }
    await _write(inbox, next);
  }
}
