import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/data/file_system_note_repository.dart';
import 'package:memento/features/notes/data/mac_reminders.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/periodic_notes.dart';
import 'package:memento/features/notes/domain/planner.dart';

void main() {
  const day = NotePeriod.day, week = NotePeriod.week, month = NotePeriod.month;
  final selected = DateTime(2024, 2, 29, 22);
  final now = DateTime(2023, 11, 2, 9, 5);

  test('template dates use the selected period, time uses the local clock', () {
    expect(
      day.render(
        '{{ weekday }} {{date:DD.MM.YYYY}} {{time}} {{date}} {{date:YYYY-MM-DD}} {{custom}}',
        selected,
        now,
      ),
      'Четверг 29.02.2024 09:05 2024-02-29 2024-02-29 {{custom}}',
    );
    expect(
      month.render('{{title}} {{start}} {{end}}', selected, now),
      '2024-02 2024-02-01 2024-02-29',
    );
    expect(
      week.render('{{start}} {{end}} {{weekday}}', DateTime(2027, 1, 1), now),
      '2026-12-28 2027-01-03 Понедельник',
    );
    expect(week.path(DateTime(2027, 1, 3)), week.path(DateTime(2026, 12, 28)));
    expect(week.path(DateTime(2027, 1, 4)), 'Недели/2027-01-04');
    expect(month.path(DateTime(2027, 12, 31)), 'Месяцы/2027-12');
  });

  group('periodic Markdown on disk', () {
    late FileSystemNoteRepository repo;
    late PeriodicNotes notes;
    late Directory vault;
    setUp(() async {
      vault = await Directory.systemTemp.createTemp('memento-journal-');
      repo = FileSystemNoteRepository(vault);
      notes = PeriodicNotes(repo);
    });
    tearDown(() async {
      await vault.delete(recursive: true);
    });

    test(
      'preview creates nothing, opening twice preserves even an empty file',
      () async {
        expect(await notes.template(day), isNull);
        expect(await repo.loadTree(), isEmpty);
        final path = await notes.open(day, selected);
        expect(path, 'Дневник/2024-02-29');
        expect(await repo.readNote(path), contains('Четверг, 29.02.2024'));
        await repo.writeNote(path, '');
        await notes.saveTemplate(day, null, 'completely different');
        expect(await notes.open(day, selected), path);
        expect(await repo.readNote(path), isEmpty);
        expect(await notes.open(day, DateTime(2024, 3)), 'Дневник/2024-03-01');
        expect(
          await repo.readNote('Дневник/2024-03-01'),
          'completely different',
        );
      },
    );

    test(
      'week and month have independent editable templates and stable paths',
      () async {
        await notes.saveTemplate(week, null, '{{start}}');
        await notes.saveTemplate(month, null, '');
        final path = await notes.open(week, selected);
        expect(await repo.readNote(path), '2024-02-26');
        await repo.writeNote(path, 'edited');
        await notes.saveTemplate(week, '{{start}}', '{{end}}');
        expect(await notes.open(week, DateTime(2024, 3, 3)), path);
        expect(await repo.readNote(path), 'edited');
        expect(await repo.readNote(await notes.open(month, selected)), isEmpty);
        expect(await notes.template(week), '{{end}}');
      },
    );

    test('rejects stale or conflicting template edits', () async {
      await notes.saveTemplate(day, null, '{{title}}');
      await repo.writeNote(day.templatePath, 'external');
      for (final before in [null, '{{title}}']) {
        await expectLater(
          notes.saveTemplate(day, before, 'lost'),
          throwsStateError,
        );
      }
      expect(await notes.template(day), 'external');
    });

    test(
      'competing requests create one note and exclusive create protects content',
      () async {
        final paths = await Future.wait([
          notes.open(day, selected),
          notes.open(day, selected),
        ]);
        expect(paths.toSet(), {'Дневник/2024-02-29'});
        expect((await repo.loadTree()).single.children, hasLength(1));
        await expectLater(
          repo.createNote(
            day.folder,
            day.title(selected),
            initialContent: 'overwrite',
          ),
          throwsA(isA<NoteAlreadyExists>()),
        );
        expect(await repo.readNote(paths.first), contains('29.02.2024'));
      },
    );

    test('refuses folder and file name collisions', () async {
      await repo.createNote('', month.folder, initialContent: 'keep');
      await expectLater(notes.open(month, selected), throwsStateError);
      expect(await repo.readNote(month.folder), 'keep');
      await repo.createFolder('', day.folder);
      await repo.createFolder(day.folder, day.title(selected));
      await expectLater(notes.open(day, selected), throwsStateError);
    });

    test('only created notes participate in task and reminder scans', () async {
      const source = '- [ ] Обзор @start({{date}}) @remind(2024-02-29T17:00)';
      for (final period in NotePeriod.values) {
        await notes.saveTemplate(period, null, source);
        expect(tasksIn(period.templatePath, source), isEmpty);
      }
      expect(await Planner(repo).load(), isEmpty);
      final path = await notes.open(day, selected);
      final tasks = await Planner(repo).load();
      expect(tasks.single.plan.start, DateTime(2024, 2, 29));
      expect(MacReminders.scheduled(tasks, now).single['note'], path);
      expect(tasksIn('Другие/День', source), hasLength(1));
    });
  });
}
