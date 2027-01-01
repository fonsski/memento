import 'package:memento/features/notes/domain/planner.dart';
import 'package:memento/features/notes/data/mac_reminders.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/workspace/desk.dart';
import 'package:memento/features/workspace/desk_store.dart';
import 'package:memento/features/workspace/widget_engine.dart';
import 'package:memento/features/notes/domain/insert.dart';
import 'package:memento/features/notes/domain/block_parser.dart';
import 'package:memento/features/notes/domain/block_serializer.dart';

void main() {
  test(
    'legacy layout migrates, copies are independent, paths track all spaces',
    () {
      final d = Desk.read(
        {
          'schema': 1,
          'center': {
            'tabs': ['A/1', 'B'],
          },
          'hidden': true,
        },
        {'A/1', 'B'},
      );
      expect(d.active, 'Основное');
      d.open('/lua/$focusId', at: Dock.right);
      d.states[focusId] = {'count': 2};
      d.create('Работа', copy: true);
      d.close('B');
      d.sizes[Dock.right] = 500;
      d.changePath('A', 'C', folder: true);
      d.renameSpace('Работа', 'Фокус');
      expect(() => d.create('фокус'), throwsArgumentError);
      expect(() => d.create('  '), throwsArgumentError);
      final next = Desk.read(d.encode(), {'B', 'C/1'});
      expect(next.active, 'Фокус');
      expect(next.hidden, isTrue);
      expect(next.sizes[Dock.right], 500);
      expect(next.tabs, ['C/1', '/lua/$focusId']);
      expect(next.states[focusId], {'count': 2});
      next.activate('Основное');
      expect(next.sizes[Dock.right], 400);
      expect(next.tabs, ['C/1', 'B', '/lua/$focusId']);
      next.changePath('C', null, folder: true);
      next.removeSpace('Основное');
      expect(next.active, 'Фокус');
      expect(next.tabs, ['/lua/$focusId']);
      expect(() => next.removeSpace('Фокус'), throwsArgumentError);
      next.restore = false;
      final blank = Desk.read(next.encode(), {});
      expect(blank.tabs, isEmpty);
      blank.open(Desk.graph);
      expect(blank.encode().containsKey('temporary'), isFalse);
      final copy = blank.copyForChange({});
      copy.create('Временная копия', copy: true);
      expect(copy.current, Desk.graph);
      blank.activate('Фокус');
      expect(blank.current, '/lua/$focusId');
    },
  );

  test('reject invalid local state and malformed or duplicate controls', () {
    const button = {'id': 'ok', 'kind': 'button', 'label': 'OK'};
    for (final data in [
      {
        'controls': [button, button],
      },
      {
        'controls': [
          {...button, 'kind': 'toggle'},
        ],
      },
      {
        'controls': [
          {...button, 'id': '%'},
        ],
      },
      {'controls': List.filled(13, button)},
      {
        'state': {'bad': double.infinity},
      },
      {
        'state': {'k': 'x'},
      },
      {
        'state': {for (var i = 0; i < 17; i++) 'k$i': 1},
      },
    ]) {
      expect(
        () => WidgetSpec.decode({'kind': 'text', 'title': 'yes', ...data}),
        throwsFormatException,
      );
    }
  });

  test(
    'countdown preserves local minutes, schedules only on opt in and never adds tasks',
    () {
      const item = Insert(
        InsertKind.countdown,
        '2031-04-04T15:15',
        title: 'Встреча',
        notify: true,
      );
      final now = DateTime(2031, 4, 4, 14, 10, 31);
      expect(countdownLabel(item, now), contains('1 ч 5 мин'));
      expect(
        countdownLabel(item, DateTime(2031, 4, 4, 15, 15)),
        contains('Завершено'),
      );
      expect(Insert.read(item.resize(200).encode())?.notify, isTrue);
      for (final bad in [
        '2031-02-29T11:00',
        '2031-04-04T24:00',
        '2031-04-04T10:60',
        '2031-04-04T10:00Z',
      ]) {
        expect(Insert.read(Insert(InsertKind.countdown, bad).encode()), isNull);
      }
      final md = '```${Insert.marker}\n${item.encode()}\n```';
      expect(tasksIn('A', md), isEmpty);
      final requests = MacReminders.scheduled(countdownReminders('A', md), now);
      expect(
        requests.single['time'],
        DateTime(2031, 4, 4, 15, 15).millisecondsSinceEpoch,
      );
      expect(requests.single['title'], 'Встреча');
      expect(
        countdownReminders('A', md.replaceFirst('true', 'false')),
        isEmpty,
      );
      expect(
        MacReminders.scheduled(countdownReminders('A', md), DateTime(2032)),
        isEmpty,
      );
    },
  );

  test(
    'moving and renaming tabs preserves active neighbours and keeps one copy',
    () {
      final d = Desk()
        ..open('A')
        ..open('B')
        ..open(Desk.tasks);
      d.move(Desk.tasks, Dock.right);
      expect(d.selected[Dock.center], 'B');
      d.move('B', Dock.center, before: 'A');
      expect(d.groups[Dock.center], ['B', 'A']);
      d.move('A', Dock.left);
      d.rename('A', 'A1');
      d.open('A1');
      expect(d.current, 'A1');
      expect(d.tabs.toSet().length, 3);
      d.close('A1');
      expect(d.current, isNotNull);
      d.reset();
      expect(d.groups[Dock.center], containsAll(['B', Desk.tasks]));
      expect(d.groups[Dock.right], isEmpty);
    },
  );
  test(
    'restore only existing notes, preferences are independent of session restore',
    () {
      final d = Desk()
        ..open('Missing')
        ..open('Keep')
        ..open(Desk.graph, at: Dock.bottom)
        ..railRight = true
        ..mode = 'dark';
      d.sizes[Dock.bottom] = 330;
      d.scripts['demo'] = 'return {}';
      d.extensions.add('demo');
      final loaded = Desk.read(d.encode(), {'Keep'});
      expect(loaded.tabs, ['Keep', Desk.graph]);
      expect(loaded.current, Desk.graph);
      expect(loaded.sizes[Dock.bottom], 330);
      expect(loaded.railRight, isTrue);
      expect(loaded.extensions, {'demo'});
      d.restore = false;
      final next = Desk.read(d.encode(), {'Keep'});
      expect(next.tabs, isEmpty);
      expect(next.mode, 'dark');
      expect(
        Desk.read({
          'schema': 1,
          'center': {
            'tabs': [null, Desk.tasks, Desk.tasks, '/bad'],
          },
        }, {}).tabs,
        [Desk.tasks],
      );
    },
  );
  test('serializes workspace updates per vault outside notes', () async {
    final root = await Directory.systemTemp.createTemp('desk-');
    addTearDown(() => root.delete(recursive: true));
    final a = DeskStore(root, 'a');
    final b = DeskStore(root, 'b');
    await Future.wait([
      a.write({'mode': 'dark'}),
      a.write({'mode': 'light'}),
    ]);
    expect((await a.read())['mode'], 'light');
    expect(await b.read(), isEmpty);
    await a.file.writeAsString('[]');
    await expectLater(a.read(), throwsFormatException);
  });
  test(
    'inserts round trip through Markdown including nested HTML and malformed data',
    () {
      const source = '<div>Пример\n```\n</div>';
      final md =
          '```${Insert.marker}\n${const Insert(InsertKind.html, source).encode()}\n```';
      final block = parseBlocks(md).single;
      expect(Insert.matches(block), isTrue);
      expect(serializeBlocks([block]), md);
      expect(Insert.read(block.text)?.value, source);
      expect(Insert.read('bad'), isNull);
      expect(
        Insert.read(const Insert(InsertKind.progress, '101').encode()),
        isNull,
      );
      expect(
        Insert.read(const Insert(InsertKind.countdown, '2025-02-29').encode()),
        isNull,
      );
      expect(
        Insert.read(
          const Insert(InsertKind.countdown, '2024-02-29').encode(),
        )?.resize(5000).height,
        900,
      );
      expect(remainingDays(DateTime(2024, 3), DateTime(2024, 2, 28, 21)), 2);
      expect(remainingDays(DateTime(2024, 3), DateTime(2024, 3, 2)), -1);
    },
  );
  test('only HTTPS URLs and valid iframe sources can be embedded', () {
    for (final text in [
      'file:///tmp',
      'javascript:alert(1)',
      'http://a',
      'https://user:pass@a.com',
      'https://a.com text',
      '<script>bad</script>',
    ]) {
      expect(embedAddress(text), isNull);
    }
    expect(
      embedAddress(
        '<iframe src="https://example.org/a?x=1&amp;y=2"></iframe>',
      )?.queryParameters['y'],
      '2',
    );
    expect(
      playerAddress(Uri.parse('https://youtu.be/abcdef12345')).host,
      'www.youtube-nocookie.com',
    );
    expect(
      playerAddress(Uri.parse('https://vimeo.com/123')).path,
      '/video/123',
    );
  });
  test(
    'native widget responses validate type, sizes, range and user labels',
    () {
      expect(
        WidgetSpec.decode({
          'kind': 'progress',
          'title': 'x',
          'value': .4,
        }).progress,
        .4,
      );
      expect(WidgetSpec.decode({'kind': 'text', 'title': 'x'}).title, 'x');
      for (final json in [
        null,
        {},
        {'title': 'x', 'kind': 'html'},
        {'title': 'x', 'kind': 'progress', 'value': double.nan},
        {'title': 'x', 'kind': 'progress', 'value': 2},
      ]) {
        expect(() => WidgetSpec.decode(json), throwsFormatException);
      }
    },
  );
  test('release number matches settings', () {
    final release = RegExp(
      r'version: ([\d.]+)\+(\d+)',
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!;
    expect(
      File('lib/features/workspace/preferences.dart').readAsStringSync(),
      contains('Версия ${release[1]} · сборка ${release[2]}'),
    );
    expect(
      utf8.decode(File('macos/Lua/LICENSE.txt').readAsBytesSync()),
      contains('PUC-Rio'),
    );
  });
}
