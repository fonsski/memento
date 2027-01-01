import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/data/file_system_note_repository.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/planner.dart';
import 'package:memento/features/notes/domain/periodic_notes.dart';
import 'package:memento/features/workspace/desk.dart';
import 'package:memento/features/workspace/extension_data.dart';
import 'package:memento/features/workspace/extension_manifest.dart';

void main() {
  const source =
      '-- @id today\n-- @name Мой день\n-- @version 1.2.0\n-- @permissions notes.read, tasks.write\nreturn {}';
  final all = ExtensionAccess.values.toSet();
  test(
    'manifest supports plain scripts, rejects invalid metadata and oversized code',
    () {
      expect(ExtensionManifest.parse('return {}', 'plain').requested, isEmpty);
      final manifest = ExtensionManifest.parse(source, 'file');
      expect(manifest.name, 'Мой день');
      expect(manifest.version, '1.2.0');
      expect(manifest.requested, {
        ExtensionAccess.notesRead,
        ExtensionAccess.tasksWrite,
      });
      for (final code in [
        '',
        'x' * 16001,
        '\x00',
        '-- @id ../bad',
        '-- @version latest',
        '-- @id a\n-- @id b',
        '-- @permissions disk',
      ]) {
        expect(
          () => ExtensionManifest.parse(code, 'test'),
          throwsFormatException,
        );
      }
      expect(
        ExtensionManifest.parse(
          File('examples/today.lua').readAsStringSync(),
          'file',
        ).requested,
        all,
      );
    },
  );

  test(
    'permission grants are scoped, persisted and revoked across changes',
    () {
      final d = Desk();
      expect(
        () => d.install('overview', 'return {}', update: true),
        throwsFormatException,
      );
      d.install('today', source);
      expect(d.extensions, isEmpty);
      expect(
        () => d.enable('today', {ExtensionAccess.tasksRead}),
        throwsFormatException,
      );
      d.enable('today', {ExtensionAccess.tasksWrite});
      d.open('/lua/today', at: Dock.right);
      d.create('Копия', copy: true);
      final next = Desk.read(d.encode(), {});
      expect(next.grants['today'], {ExtensionAccess.tasksWrite});
      next.states['today'] = {'count': 2};
      next.install(
        'today',
        source.replaceFirst('1.2.0', '1.3.0'),
        update: true,
      );
      expect(next.grants, isEmpty);
      expect(next.extensions, isEmpty);
      expect(next.states, isEmpty);
      next.enable('today', {ExtensionAccess.notesRead});
      next.disable('today');
      expect(next.grants, isEmpty);
      next.uninstall('today');
      expect(next.spaces.values.every((s) => s.tabs.isEmpty), isTrue);
    },
  );

  group('vault actions', () {
    late Directory root;
    late FileSystemNoteRepository repo;
    late ExtensionData data;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('memento-extension-');
      repo = FileSystemNoteRepository(root);
      await repo.createNote(
        '',
        'Alpha',
        initialContent: 'Идея\n\n<!-- memento-layout:v1 [] -->',
      );
      await repo.createNote(
        '',
        'План',
        initialContent: '- [ ] Встреча @start(2032-01-03) @due(2032-01-03)',
      );
      await PeriodicNotes(
        repo,
      ).saveTemplate(NotePeriod.day, null, 'Запись {{date}}');
      data = await ExtensionData.load(repo, includeNotes: true);
    });
    tearDown(() async => root.delete(recursive: true));
    ExtensionRequest prepare(String kind, String target, [String text = '']) =>
        ExtensionAction.decode({
          'kind': kind,
          'target': target,
          'text': text,
        }).prepare(data, all);
    test(
      'only authorized data enters channel and calendar counts each task once',
      () async {
        expect(data.input({}).keys, ['access']);
        final calendar = data.input({ExtensionAccess.calendarRead});
        expect(calendar.keys, containsAll(['access', 'calendar']));
        expect((calendar['calendar'] as Map)['2032-01-03'], {
          'count': 1,
          'daily': false,
        });
        expect(calendar.containsKey('items'), isFalse);
        final read = data.input({ExtensionAccess.notesRead});
        expect((read['notes'] as Map)['Alpha'], 'Идея');
        expect((read['notes'] as Map).length, 2);
        expect(read.containsKey('calendar'), isFalse);
        expect(
          (await ExtensionData.load(repo, includeNotes: false)).notes,
          isEmpty,
        );
      },
    );
    test('permission boundaries and invalid targets fail closed', () {
      for (final kind in ActionKind.values) {
        expect(
          () => ExtensionAction(kind, 'Alpha', 'x').prepare(data, {}),
          throwsFormatException,
        );
      }
      expect(
        () => const ExtensionAction(
          ActionKind.complete,
          '1',
          '',
        ).prepare(data, {ExtensionAccess.tasksWrite}),
        throwsFormatException,
      );
      expect(
        () => const ExtensionAction(
          ActionKind.daily,
          '2032-01-03',
          '',
        ).prepare(data, {ExtensionAccess.calendarRead}),
        throwsFormatException,
      );
      for (final k in [
        'notes.delete',
        'calendar.open',
        'tasks.complete',
        'notes.create',
        'notes.append',
        'tasks.create',
      ]) {
        expect(() => prepare(k, '../path', 'x'), throwsFormatException);
      }
      expect(
        () => prepare('tasks.create', '', 'test\n- [ ] next'),
        throwsFormatException,
      );
      expect(
        () => prepare('calendar.open', '2027-02-29'),
        throwsFormatException,
      );
      expect(() => prepare('tasks.complete', '2'), throwsFormatException);
    });
    test(
      'create is exclusive, append preserves layout and rejects stale text',
      () async {
        final create = prepare('notes.create', 'Beta', 'Новый текст');
        await create.apply(repo);
        await expectLater(
          create.apply(repo),
          throwsA(isA<NoteAlreadyExists>()),
        );
        expect(await repo.readNote('Beta'), 'Новый текст');
        final open = prepare('notes.open', 'Alpha');
        expect(open.writes, isFalse);
        await open.apply(repo);
        final append = prepare('notes.append', 'Alpha', 'Строка');
        await append.apply(repo);
        expect(
          await repo.readNote('Alpha'),
          'Идея\nСтрока\n\n<!-- memento-layout:v1 [] -->',
        );
        await expectLater(append.apply(repo), throwsStateError);
      },
    );
    test(
      'complete uses original line, create sets start and daily uses saved template',
      () async {
        final complete = prepare('tasks.complete', '1');
        expect(complete.preview, contains('Встреча'));
        await complete.apply(repo);
        expect(
          tasksIn('План', await repo.readNote('План')).single.done,
          isTrue,
        );
        await expectLater(complete.apply(repo), throwsStateError);
        await prepare('tasks.create', '2032-01-04', 'Отчёт').apply(repo);
        expect(
          (await Planner(repo).load()).firstWhere((t) => !t.done).plan.start,
          DateTime(2032, 1, 4),
        );
        final daily = await prepare(
          'calendar.daily',
          '2032-01-03',
        ).withDailyContent(repo);
        expect(daily.preview, contains('Запись 2032-01-03'));
        await PeriodicNotes(
          repo,
        ).saveTemplate(NotePeriod.day, 'Запись {{date}}', 'Изменённый шаблон');
        expect(daily.writes, isTrue);
        await daily.apply(repo);
        expect(await repo.readNote(daily.path), 'Запись 2032-01-03');
        data = await ExtensionData.load(repo, includeNotes: false);
        expect(prepare('calendar.daily', '2032-01-03').writes, isFalse);
        expect(
          prepare('calendar.open', '2032-01-04').day,
          DateTime(2032, 1, 4),
        );
      },
    );
  });
}
