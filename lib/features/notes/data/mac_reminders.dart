import '../domain/insert.dart';
import 'package:flutter/services.dart';
import '../domain/planner.dart';
import '../domain/note_repository.dart';

typedef ReminderRequest = Map<String, Object>;

class MacReminders {
  MacReminders({this.channel = const MethodChannel('memento/reminders')});
  final MethodChannel channel;
  Future<void> _pending = Future.value();
  final _byNote = <String, List<NoteTask>>{};

  Future<void> refresh(NoteRepository repo, {String? path, String? content}) {
    final operation = _pending.then((_) async {
      if (path == null) {
        final all = await Planner(repo).load(includeCountdownReminders: true);
        _byNote.clear();
        for (final t in all) {
          if (t.plan.hasReminder) (_byNote[t.path] ??= []).add(t);
        }
      } else {
        if (!(content!.contains('@remind(') ||
                content.contains('@sub(') ||
                content.contains(Insert.marker)) &&
            !_byNote.containsKey(path)) {
          return;
        }
        final updated = tasksIn(path, content)
            .followedBy(countdownReminders(path, content))
            .where((t) => t.plan.hasReminder)
            .toList();
        if (updated.isEmpty) {
          _byNote.remove(path);
        } else {
          _byNote[path] = updated;
        }
      }
      final requests = scheduled(
        _byNote.values.expand((v) => v),
        DateTime.now(),
      );
      await channel.invokeMethod<void>('replace', requests);
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  static List<ReminderRequest> scheduled(
    Iterable<NoteTask> tasks,
    DateTime now,
  ) {
    final requests = <ReminderRequest>[];
    for (final task in tasks) {
      if (task.done) continue;
      final id = 'memento.${task.path}:${task.index}';
      void add(String key, String title, String note, DateTime? when) {
        if (when == null || !when.isAfter(now)) return;
        requests.add({
          'id': key,
          'title': title,
          'note': note,
          'time': when.millisecondsSinceEpoch,
        });
      }

      add(id, task.plan.title, task.path, task.plan.reminder);
      for (final (i, step) in task.plan.subtasks.indexed) {
        if (!step.done) {
          add('$id/sub/$i', step.title, task.plan.title, step.reminder);
        }
      }
    }
    requests.sort((a, b) => (a['time'] as int).compareTo(b['time'] as int));
    return requests;
  }
}
