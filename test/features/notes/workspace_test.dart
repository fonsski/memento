import 'package:memento/features/notes/data/mac_reminders.dart';
import 'package:memento/features/notes/domain/insert.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memento/features/notes/domain/diagram.dart';
import 'package:memento/features/notes/domain/document_layout.dart';
import 'package:memento/features/notes/domain/planner.dart';
import 'package:memento/core/theme/app_theme.dart';
import 'package:memento/features/notes/domain/note_repository.dart';
import 'package:memento/features/notes/domain/note_tree_node.dart';
import 'package:memento/features/notes/presentation/home_screen.dart';
import 'package:memento/features/notes/presentation/workspace.dart';

const _project = '''## Концепция

Собираем путеводитель по малым городам. В первом выпуске — тихие улицы, мастерские и маршруты вдоль Волги.

- [x] Выбрать города для первого выпуска
- [ ] Согласовать маршрут с фотографом

## План выпуска

| Материал | Статус | Автор | Срок |
| --- | --- | --- | --- |
| Карта маршрутов | В работе | Алина | 12 мая |
| Интервью с гончаром | Запланировано | Лев | 16 мая |
| Набережная на рассвете | Готово | Ольга | 8 мая |
| Архитектура города | В работе | Лев | 18 мая |''';

class _Notes extends Fake implements NoteRepository {
  final folders = <String>{};
  bool failWrite = false;
  final data = {
    'Город между рек': _project,
    'Идеи для поездок': 'Кижи и Валаам',
    'Полевые записи': 'Озёра Карелии',
    'Список книг': 'Малые города',
  };
  @override
  Future<List<NoteTreeNode>> loadTree() async => [
    for (final name in ['Исследования', 'Публикации', ...folders])
      NoteTreeNode(
        id: name,
        title: name,
        type: NoteTreeNodeType.folder,
        children: [
          for (final path in data.keys.where((key) => key.startsWith('$name/')))
            NoteTreeNode(id: path, title: path.split('/').last),
        ],
      ),
    for (final name in data.keys)
      if (!folders.contains(name.split('/').first))
        NoteTreeNode(id: name, title: name),
  ];
  @override
  Future<String> readNote(String path) async => data[path]!;
  @override
  Future<void> writeNote(String path, String content) async {
    if (failWrite) throw const FileSystemException('disk full');
    data[path] = content;
  }

  @override
  Future<String> createFolder(String parentPath, String title) async {
    folders.add(title);
    return title;
  }

  @override
  Future<String> createNote(
    String parentPath,
    String title, {
    String initialContent = '',
  }) async {
    final path = parentPath.isEmpty ? title : '$parentPath/$title';
    if (data.containsKey(path)) throw NoteAlreadyExists(path);
    await writeNote(path, initialContent);
    return path;
  }
}

void main() {
  const previews = bool.fromEnvironment('PREVIEWS');
  final frame = GlobalKey();
  late _Notes repository;
  setUp(() => repository = _Notes());

  test(
    'countdown notifications survive reindexing and are withdrawn on removal',
    () async {
      final reminders = MacReminders();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final batches = <List>[];
      messenger.setMockMethodCallHandler(reminders.channel, (call) async {
        expect(call.method, 'replace');
        batches.add(call.arguments as List);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(reminders.channel, null),
      );
      final date = minuteKey(DateTime.now().add(const Duration(days: 2)));
      final item = Insert(
        InsertKind.countdown,
        date,
        title: 'Пора',
        notify: true,
      );
      final raw = '```${Insert.marker}\n${item.encode()}\n```';
      repository.data['Время'] = raw;
      await reminders.refresh(repository);
      expect(batches.single.single['title'], 'Пора');
      await reminders.refresh(repository, path: 'Время', content: raw);
      expect(batches.last, batches.first);
      await reminders.refresh(repository, path: 'Время', content: '');
      expect(batches.last, isEmpty);
      expect(batches.length, 3);
    },
  );

  Future<void> mount(WidgetTester tester, {bool dark = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 920);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (previews) {
      await tester.runAsync(() async {
        for (final font in const [
          ('Inter', 'assets/fonts/inter/Inter.ttf'),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          await (FontLoader(font.$1)..addFont(rootBundle.load(font.$2))).load();
        }
      });
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: HomeScreen(
            repository: repository,
            vaultPath: 'vault',
            onChangeVault: (_) async {},
            onChangeTheme: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!previews) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final folder = await Directory('build/previews').create(recursive: true);
      await File(
        '${folder.path}/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    });
  }

  if (const bool.fromEnvironment('MAC_ICON')) {
    testWidgets('export the workspace mark for macOS', (tester) async {
      await tester.runAsync(() async {
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Center(
            child: RepaintBoundary(
              key: frame,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: MementoMark(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        for (final size in [16, 32, 64, 128, 256, 512, 1024]) {
          final image = await boundary.toImage(pixelRatio: size / 40);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png',
          ).writeAsBytes(data!.buffer.asUint8List());
        }
      });
    });
  }

  testWidgets('document, board, canvas and compact navigation share a note', (
    tester,
  ) async {
    await mount(tester);
    await capture(tester, 'home');
    await tester.tap(find.text('Город между рек'));
    await tester.pumpAndSettle();
    await capture(tester, 'page');
    expect(find.byType(Table), findsOneWidget);
    await tester.tap(find.byTooltip('Канбан'));
    await tester.pumpAndSettle();
    await capture(tester, 'board');
    expect(find.text('Карта маршрутов'), findsOneWidget);
    await tester.tap(find.byTooltip('Холст'));
    await tester.pumpAndSettle();
    await capture(tester, 'canvas');
    expect(find.byTooltip('Увеличить'), findsOneWidget);
    await tester.tap(find.byTooltip('Увеличить'));
    await tester.pumpAndSettle();
    expect(find.text('120%'), findsOneWidget);
    await tester.tap(find.byTooltip('Страница'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Скрыть панель'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Показать панель'), findsOneWidget);
    expect(find.text('Карта маршрутов'), findsOneWidget);
    await tester.tap(find.byTooltip('Таблица'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await capture(tester, 'mobile');
    expect(find.byTooltip('Список заметок'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('full-text results open a document by its contents', (
    tester,
  ) async {
    await mount(tester, dark: true);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'гончаром');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await capture(tester, 'search');
    await tester.tap(find.textContaining('Интервью с гончаром'));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
    await capture(tester, 'dark');
  });

  testWidgets('a project template creates editable Markdown', (tester) async {
    await mount(tester);
    await tester.tap(find.text('Проект'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(repository.data['Проект'], contains('| Задача | Статус |'));
    expect(find.byType(Table), findsOneWidget);
  });

  testWidgets('quick entry, dates and completion update the Markdown source', (
    tester,
  ) async {
    final date = dayKey(DateTime.now());
    repository.data['Идеи для поездок'] =
        '- [ ] Подготовить список мест @start($date)\n- [ ] Поехать на Алтай @someday';
    repository.data['Полевые записи'] =
        '- [ ] Разобрать фотографии @due($date)';
    await mount(tester);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сегодня'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Отправить макет редактору');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      repository.data['Задачи'],
      '- [ ] Отправить макет редактору @start($date)',
    );
    await capture(tester, 'planner');
    await tester.tap(find.text('Отправить макет редактору'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Срок'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сегодня').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(repository.data['Задачи'], contains('@due($date)'));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(repository.data['Задачи'], startsWith('- [x]'));
    await tester.tap(find.text('Завершённые'));
    await tester.pumpAndSettle();
    expect(find.text('Отправить макет редактору'), findsOneWidget);
    tester.view.physicalSize = const Size(360, 700);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('diagrams connect cards and shapes and support undo', (
    tester,
  ) async {
    const drawing = Diagram(
      shapes: [
        Shape(
          's1',
          Rect.fromLTWH(402, 240, 218, 132),
          Figure.diamond,
          0xff9363eb,
          'Всё готово?',
        ),
        Shape(
          's2',
          Rect.fromLTWH(756, 249, 205, 112),
          Figure.oval,
          0xff16a57b,
          'Публикация',
        ),
        Shape(
          's3',
          Rect.fromLTWH(405, 495, 212, 103),
          Figure.rectangle,
          0xffed9943,
          'Доработка',
        ),
      ],
      links: [
        Connector(Anchor.node('b0'), Anchor.node('b1')),
        Connector(Anchor.node('b1'), Anchor.node('s1')),
        Connector(Anchor.node('s1'), Anchor.node('s3')),
        Connector(Anchor.node('s3'), Anchor.node('b2')),
        Connector(Anchor.node('b2'), Anchor.node('b1')),
      ],
    );
    final doc = DocumentLayout.read(
      '## Идея выпуска\n\nПодобрать фотографии и согласовать тексты\n\n- [ ] Сверить названия улиц',
    );
    repository.data['Полевые записи'] = DocumentLayout(doc.blocks, {
      'b0': const Offset(48, 60),
      'b1': const Offset(48, 250),
      'b2': const Offset(48, 500),
    }, diagram: drawing).markdown();
    await mount(tester);
    await tester.tap(find.text('Полевые записи'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Холст'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Стрелка или связь'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Всё готово?')));
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.text('Публикация')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    Diagram saved() =>
        DocumentLayout.read(repository.data['Полевые записи']!).diagram;
    expect(saved().links.length, 6);
    await capture(tester, 'diagram');
    await tester.tap(find.byTooltip('Выделить рамкой'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(280, 325), const Offset(1020, 148));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано · 3'), findsOneWidget);
    await capture(tester, 'selection');
    await tester.tap(find.byTooltip('Снять выделение'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Публикация'), const Offset(12, 98));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(saved().shapes.last.bounds.top, greaterThan(300));
    await tester.tap(find.byTooltip('Отменить'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(saved().shapes[1].bounds.top, 249);
    await tester.tap(find.byTooltip('Фигуры'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Овал'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Согласование');
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    expect(find.text('Согласование'), findsOneWidget);
  });

  testWidgets('create area and project, capture, assign tags and filter', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    Future<void> addGroup(String action, String name) async {
      await tester.tap(find.byTooltip('Области и проекты'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, name);
      await tester.pump();
      await tester.tap(find.text('Создать'));
      await tester.pumpAndSettle();
    }

    await addGroup('Новая область', 'Редакция');
    await addGroup('Новый проект', 'Гид по Волге');
    expect(
      repository.data['Задачи'],
      contains('@area(Редакция) @project(Гид по Волге)'),
    );
    await tester.enterText(find.byType(TextField), 'Получить фотографии');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Получить фотографии'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Фото, Интервью');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Без повтора'));
    await tester.tap(find.text('Без повтора'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Каждую неделю').last);
    await tester.pumpAndSettle();
    await capture(tester, 'task-editor');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(
      repository.data['Задачи'],
      contains('@tag(Фото) @tag(Интервью) @repeat(weekly)'),
    );
    repository.data['Задачи'] =
        '${repository.data['Задачи']}\n- [x] Написать вступление @area(Редакция) @project(Гид по Волге) @tag(Текст)\n- [ ] Отправить макет @area(Редакция) @project(Гид по Волге) @tag(Дизайн) @remind(2030-05-12T10:15)';
    await tester.tap(find.byTooltip('Обновить задачи'));
    await tester.pumpAndSettle();
    expect(find.text('1/3'), findsOneWidget);
    await capture(tester, 'project');
    await tester.tap(find.text('#Фото'));
    await tester.pumpAndSettle();
    expect(find.text('Отправить макет'), findsNothing);
    expect(find.text('Получить фотографии'), findsOneWidget);
  });

  testWidgets('set and remove reminder through date and time pickers', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Передать макет');
    await tester.tap(find.byTooltip('Указать даты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Напоминание'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Следующий месяц'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('14').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    expect(repository.data['Задачи'], contains('T09:00)'));
    await tester.tap(find.text('Передать макет'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Убрать напоминание'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(repository.data['Задачи'], '- [ ] Передать макет');
  });

  testWidgets('details save, expand, toggle, edit and cancel independently', (
    tester,
  ) async {
    repository.data['Задачи'] =
        '- [ ] Подготовить путеводитель @area(Редакция) @project(Гид по Волге) @tag(Текст)';
    await mount(tester);
    Future<void> tap(Finder f) async {
      await tester.pumpAndSettle();
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Планировщик'));
    await tap(find.text('Подготовить путеводитель'));
    const note =
        'Включить прогулку вдоль набережной.\nУточнить часы работы музея.';
    await tester.enterText(find.byKey(const ValueKey('task-note')), note);
    await tap(find.text('Добавить подзадачу'));
    await tester.enterText(
      find.byType(TextFormField).last,
      'Запросить фотографии',
    );
    await tap(find.text('Завтра').last);
    await tap(find.text('Добавить').last);
    await tap(find.text('Добавить пункт'));
    await tester.enterText(find.byType(TextFormField).last, 'Проверить ссылки');
    await tap(find.text('Готово'));
    await tap(find.byTooltip('Добавить пункт'));
    await tester.enterText(find.byType(TextFormField).last, 'Сверить цены');
    await tap(find.text('Готово'));
    await capture(tester, 'details-editor');
    await tap(find.text('Сохранить'));
    Plan stored() => tasksIn('Задачи', repository.data['Задачи']!).single.plan;
    expect(stored().note, note);
    expect(
      stored().subtasks.single.start,
      DateUtils.addDaysToDate(DateTime.now(), 1),
    );
    expect(stored().checklist.length, 2);
    await tap(find.text('Предстоящие'));
    await tap(find.byTooltip('Развернуть задачу'));
    await tap(find.byType(Checkbox).at(2));
    expect(stored().checklist.first.done, isTrue);
    await tap(find.text('Сверить цены'));
    await tester.enterText(
      find.byType(TextFormField).last,
      'Сверить цены и адреса',
    );
    await tap(find.text('Готово'));
    expect(stored().checklist.last.title, 'Сверить цены и адреса');
    await tap(find.text('Подготовить путеводитель'));
    await tap(find.byTooltip('Удалить подзадачу'));
    await tap(find.byTooltip('Удалить пункт').first);
    await tap(find.text('Отмена'));
    expect(stored().subtasks.length, 1);
    expect(stored().checklist.length, 2);
    await tap(find.byType(Checkbox).at(1));
    expect(stored().subtasks.single.done, isTrue);
    await tap(find.text('Входящие'));
    await tap(find.text('Подготовить путеводитель'));
    await tap(find.byTooltip('Удалить подзадачу'));
    await tap(find.byTooltip('Удалить пункт').first);
    await tap(find.text('Сохранить'));
    expect(stored().subtasks, isEmpty);
    expect(stored().checklist.single.title, 'Сверить цены и адреса');
  });

  for (final dark in [false, true]) {
    testWidgets('details drag between projects and preserve note (dark $dark)', (
      tester,
    ) async {
      const from = (area: 'Студия', project: 'Идеи');
      const to = (area: 'Редакция', project: 'Гид по Волге');
      const plan = Plan(
        'Подготовить маршрут',
        area: 'Студия',
        project: 'Идеи',
        note: 'Начнём у старой пристани. Уложиться в два часа.',
        tags: ['Текст'],
        subtasks: [
          TaskStep('Собрать материалы', done: true),
          TaskStep('Согласовать маршрут с гидом'),
        ],
        checklist: [
          TaskStep('Адреса и цены', done: true),
          TaskStep('Ссылки на карты'),
          TaskStep('Фото для обложки'),
        ],
      );
      repository.data['Задачи'] =
          '- @area(Студия) @project(Идеи)\n- @area(Редакция) @project(Гид по Волге)\n- @area(Редакция) @project(Рассылка)\n- [ ] ${plan.markdown}\n- [ ] Интервью с мастером @area(Редакция) @project(Гид по Волге) @tag(Люди) @remind(2090-05-11T09:30)\n- [x] Выбрать города @area(Редакция) @project(Гид по Волге)';
      await mount(tester, dark: dark);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      Finder target(ProjectKey key) => find.byKey(ValueKey(('project', key)));
      await tester.tap(target(from));
      await tester.pumpAndSettle();
      final handle = find.byTooltip('Перетащить в проект');
      final drag = await tester.startGesture(
        tester.getCenter(handle),
        kind: ui.PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(35, 0));
      await tester.pump();
      await drag.moveTo(tester.getCenter(target(to)));
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();
      final moved = tasksIn('Задачи', repository.data['Задачи']!).first.plan;
      expect(moved.markdown, plan.revise(group: to).markdown);
      expect(find.text('Интервью с мастером'), findsOneWidget);
      await tester.tap(find.byTooltip('Развернуть задачу'));
      await tester.pumpAndSettle();
      expect(find.text('Адреса и цены'), findsOneWidget);
      await capture(tester, dark ? 'details-dark' : 'details');
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Подготовить маршрут'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('details child schedule can be set and cleared independently', (
    tester,
  ) async {
    repository.data['Задачи'] = '- [ ] Встреча @sub([ ] Заказать столик)';
    await mount(tester);
    Future<void> press(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await press(find.text('Планировщик'));
    await press(find.byTooltip('Развернуть задачу'));
    await press(find.text('Заказать столик'));
    await press(find.text('Срок'));
    await press(find.text('Сегодня').last);
    await press(find.byTooltip('Напомнить в день срока'));
    expect(find.text('Время напоминания'), findsOneWidget);
    await press(find.text('Отмена').last);
    await press(find.text('Напоминание'));
    await press(find.byTooltip('Следующий месяц'));
    await press(find.text('15').last);
    await press(find.text('Готово'));
    await press(find.text('Сохранить'));
    Plan saved() => tasksIn('Задачи', repository.data['Задачи']!).single.plan;
    expect(saved().reminder, isNull);
    expect(saved().subtasks.single.due, DateUtils.dateOnly(DateTime.now()));
    expect(saved().subtasks.single.reminder?.hour, 9);
    await press(find.text('Сегодня'));
    await press(find.byTooltip('Развернуть задачу'));
    await press(find.text('Заказать столик'));
    await press(find.byTooltip('Убрать напоминание'));
    await press(find.text('Сохранить'));
    expect(saved().hasReminder, isFalse);
    expect(saved().subtasks.single.due, isNotNull);
  });

  testWidgets('agenda quick dates preview and literal fallback', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    await tester.enterText(input, 'Сдать отчёт завтра в 14:30');
    await tester.pumpAndSettle();
    expect(find.textContaining('· 14:30'), findsOneWidget);
    await capture(tester, 'quick-dates');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final tomorrow = dayKey(DateUtils.addDaysToDate(DateTime.now(), 1));
    expect(
      repository.data['Задачи'],
      '- [ ] Сдать отчёт @start($tomorrow) @remind(${tomorrow}T14:30)',
    );
    await tester.tap(find.text('Входящие'));
    await tester.pumpAndSettle();
    await tester.enterText(input, 'Обсудить завтра');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Оставить дату в тексте'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(repository.data['Задачи'], endsWith('- [ ] Обсудить завтра'));
  });

  testWidgets(
    'agenda month navigation, selected day, quick add and compact layout',
    (tester) async {
      final now = DateTime.now();
      final month = DateTime(now.year, now.month + 1);
      String day(int i) => dayKey(DateTime(month.year, month.month, i));
      repository.data['Задачи'] =
          '- [ ] Выбрать маршрут @project(Путеводитель) @due(${day(6)})\n- [ ] Записать интервью @project(Путеводитель) @tag(Редакция) @start(${day(14)}) @remind(${day(14)}T10:30)\n- [ ] Согласовать текст @project(Путеводитель) @due(${day(14)})\n- [ ] Отправить в печать @project(Путеводитель) @start(${day(21)}) @due(${day(24)})';
      await mount(tester);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Календарь'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Следующий месяц'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey(DateTime(month.year, month.month, 14))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Записать интервью'), findsOneWidget);
      expect(find.text('Согласовать текст'), findsOneWidget);
      expect(find.text('Выбрать маршрут'), findsNothing);
      await capture(tester, 'agenda');
      await tester.enterText(find.byType(TextField), 'Проверить макет');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        repository.data['Задачи'],
        endsWith('- [ ] Проверить макет @start(${day(14)})'),
      );
      await tester.tap(find.byTooltip('К сегодняшнему дню'));
      await tester.pumpAndSettle();
      expect(find.text('На этот день задач нет'), findsOneWidget);
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await capture(tester, 'agenda-compact');
    },
  );

  testWidgets('agenda drag reorders rows and moves into empty project section', (
    tester,
  ) async {
    const key = (area: 'Редакция', project: 'Гид по Волге');
    repository.data['Задачи'] =
        '- @area(Редакция) @project(Гид по Волге) @section(Подготовка)\n- [ ] Выбрать города @area(Редакция) @project(Гид по Волге) @section(Подготовка)\n- [ ] Уточнить маршрут @area(Редакция) @project(Гид по Волге) @section(Подготовка)\n- [ ] Отдать текст @area(Редакция) @project(Гид по Волге) @section(Подготовка) @tag(Текст)';
    await mount(tester, dark: true);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(('project', key))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Новый раздел'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'подготовка');
    await tester.pumpAndSettle();
    expect(find.text('Уже существует'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Публикация');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    Future<void> drag(int number, String destination) async {
      final origin = find.byTooltip('Перетащить в проект').at(number);
      final target = tester.getCenter(find.text(destination));
      final gesture = await tester.startGesture(
        tester.getCenter(origin),
        kind: ui.PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(32, 0));
      await tester.pump();
      await gesture.moveTo(target);
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await drag(1, 'Выбрать города');
    expect(
      tester.getTopLeft(find.text('Уточнить маршрут')).dy,
      lessThan(tester.getTopLeft(find.text('Выбрать города')).dy),
    );
    await drag(2, 'Публикация');
    final moved = tasksIn('Задачи', repository.data['Задачи']!).last;
    expect(moved.plan.section, 'Публикация');
    expect(moved.plan.tags, ['Текст']);
    await tester.tap(find.byTooltip('Обновить задачи'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Публикация')).dy,
      lessThan(tester.getTopLeft(find.text('Отдать текст')).dy),
    );
    await capture(tester, 'agenda-sections');
    await tester.tap(find.byTooltip('Добавить задачу · Публикация'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Сверить данные');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    expect(
      tasksIn('Задачи', repository.data['Задачи']!).last.plan.section,
      'Публикация',
    );
  });

  testWidgets(
    'agenda auto-scrolls long lists and leaves cancelled drags unchanged',
    (tester) async {
      final source = List.generate(42, (i) => '- [ ] Шаг $i').join('\n');
      repository.data.clear();
      repository.data['Задачи'] = source;
      await mount(tester);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      final start = tester.getCenter(
        find.byTooltip('Изменить порядок задач').first,
      );
      final initial = tester.getTopLeft(find.text('Шаг 1')).dy;
      final drag = await tester.startGesture(
        start,
        kind: ui.PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      await drag.moveTo(const Offset(520, 917));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(find.text('Шаг 1')).dy, lessThan(initial));
      await drag.moveTo(const Offset(16, 420));
      await drag.up();
      await tester.pumpAndSettle();
      expect(repository.data['Задачи'], source);
    },
  );

  const bridgeTask =
      '- [ ] Согласовать фотографии @area(Редакция) @project(Гид по Волге) @section(Подготовка) @order(a) @tag(Фото) @note(Уточнить условия съёмки на пристани) @sub([ ] Запросить оригиналы) @check([x] Обложка) @check([ ] Подпись) @due(2032-07-25)';
  const bridgeNote =
      '## На набережной\n\nЗдесь начинается прогулка по старому городу.\n\n$bridgeTask\n- [ ] Подготовить карту @tag(Маршрут) @check([x] Легенда) @due(2032-07-30)\n\n## Следующий выпуск\n\nРазговор с местными мастерами.';

  testWidgets(
    'bridge search opens exact task, saves inline and keeps filters',
    (tester) async {
      repository.data['Полевые записи'] = bridgeNote;
      await mount(tester);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey((
            'project',
            (area: 'Редакция', project: 'Гид по Волге'),
          )),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Поиск по задачам'));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('task-search'));
      await tester.enterText(search, 'СЪЕМКИ оригиналы обложка');
      await tester.pumpAndSettle();
      expect(find.text('Согласовать фотографии'), findsOneWidget);
      expect(find.text('Подготовить карту'), findsNothing);
      expect(
        find.textContaining('Подзадача · Запросить оригиналы'),
        findsOneWidget,
      );
      await capture(tester, 'task-search');
      await tester.tap(find.byTooltip('Открыть заметку'));
      await tester.pumpAndSettle();
      final target = find.byKey(const ValueKey('task-location'));
      expect(target.hitTestable(), findsOneWidget);
      expect(find.textContaining('@order('), findsNothing);
      expect(find.text('1/2'), findsOneWidget);
      await capture(tester, 'task-source');
      await tester.tap(find.text('Согласовать фотографии'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Согласовать снимки',
      );
      await tester.pump();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Вернуться к задачам'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(search).controller!.text,
        'СЪЕМКИ оригиналы обложка',
      );
      expect(find.text('Согласовать снимки'), findsOneWidget);
      expect(
        repository.data['Полевые записи'],
        bridgeNote.replaceFirst('фотографии', 'снимки'),
      );
      await tester.enterText(search, 'нет совпадений');
      await tester.pumpAndSettle();
      expect(find.text('Задачи не найдены'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Подготовить карту'), findsNothing);
      expect(find.text('Подготовка'), findsOneWidget);
    },
  );

  testWidgets(
    'bridge canvas shows details, edits with undo and preserves catalog entries',
    (tester) async {
      repository.data['Задачи'] =
          '- @area(Редакция) @project(Гид по Волге)\n\n$bridgeTask';
      await mount(tester, dark: true);
      await tester.tap(find.text('Задачи'));
      await tester.pumpAndSettle();
      expect(find.text('Редакция  /  Гид по Волге'), findsOneWidget);
      await tester.tap(find.text('Холст'));
      await tester.pumpAndSettle();
      expect(find.text('#Фото'), findsOneWidget);
      expect(find.textContaining('@area('), findsNothing);
      await capture(tester, 'task-canvas');
      await tester.tap(find.byTooltip('Изменить задачу'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('task-note')),
        'Проверить договор',
      );
      await tester.pump();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(find.text('Проверить договор'), findsOneWidget);
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      expect(find.text('Уточнить условия съёмки на пристани'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(repository.data['Задачи'], endsWith(bridgeTask));
    },
  );

  testWidgets(
    'bridge locates duplicate title in long note and preserves scroll on return',
    (tester) async {
      final intro = List.generate(
        160,
        (i) => '## Раздел $i\n\nМатериал $i',
      ).join('\n\n');
      repository.data
        ..clear()
        ..['Очерк'] =
            '- [ ] Проверить @tag(Первый)\n\n$intro\n\n- [ ] Проверить @tag(Второй)\n\n$intro'
        ..['А'] = List.generate(32, (i) => '- [ ] Работа $i').join('\n');
      await mount(tester);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      final marker = find.text('#Второй');
      final y = tester.getTopLeft(marker).dy;
      await tester.tap(find.byTooltip('Открыть заметку').last);
      await tester.pumpAndSettle();
      expect(marker.hitTestable(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('task-location')),
          matching: marker,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Вернуться к задачам'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(marker).dy, closeTo(y, 1));
    },
  );

  testWidgets('bridge refuses stale target and blocks return on failed save', (
    tester,
  ) async {
    repository.data
      ..clear()
      ..['Очерк'] = '- [ ] Задача';
    await mount(tester);
    await tester.tap(find.text('Планировщик'));
    await tester.pumpAndSettle();
    repository.data['Очерк'] = '- [ ] Другая';
    await tester.tap(find.byTooltip('Открыть заметку'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Строка задачи изменилась'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-location')), findsNothing);
    repository.failWrite = true;
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byTooltip('Вернуться к задачам'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Вернуться к задачам'), findsOneWidget);
    repository.failWrite = false;
    await tester.tap(find.byTooltip('Вернуться к задачам'));
    await tester.pumpAndSettle();
    expect(repository.data['Очерк'], '- [x] Другая');
  });

  testWidgets(
    'bridge converts plain checkbox without touching surrounding Markdown',
    (tester) async {
      const original =
          'Введение\r\n\r\n\r\n  * [ ]   Позвонить  \r\n\r\nОкончание';
      repository.data['Личное'] = original;
      await mount(tester);
      await tester.tap(find.text('Личное'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Изменить задачу'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('task-note')),
        'Спросить о встрече',
      );
      await tester.pump();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 650));
      expect(
        repository.data['Личное'],
        original.replaceFirst(
          '[ ]   Позвонить',
          '[x]   Позвонить @note(Спросить о встрече)',
        ),
      );
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Отменить'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 650));
      expect(repository.data['Личное'], original);
    },
  );

  testWidgets(
    'bridge shortcut finds a completed task and preserves the capture draft',
    (tester) async {
      repository.data['Проекты'] =
          '- [x] Сверить адреса @tag(Гид) @check([x] Подъезд)';
      await mount(tester);
      await tester.tap(find.text('Планировщик'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Черновик');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('task-search')),
        '#гид подъезд',
      );
      await tester.pumpAndSettle();
      expect(find.text('Сверить адреса'), findsOneWidget);
      expect(find.text('Чек-лист · Подъезд'), findsOneWidget);
      await tester.tap(find.byTooltip('Закрыть поиск задач'));
      await tester.pumpAndSettle();
      expect(find.text('Сверить адреса'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Черновик',
      );
    },
  );

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'spaces keep drafts on failure and switch between independent layouts',
    (tester) async {
      await mount(tester);
      await press(tester, find.text('Полевые записи'));
      await press(tester, find.text('Основное'));
      await press(tester, find.text('Новое'));
      await tester.enterText(find.byType(TextFormField), 'Исследование');
      await tester.pump();
      await press(tester, find.text('Создать'));
      expect(find.text('Исследование'), findsOneWidget);
      expect(find.text('Озёра Карелии'), findsNothing);
      await press(tester, find.text('Город между рек'));
      await press(tester, find.text('Исследование'));
      await capture(tester, 'spaces');
      await press(tester, find.text('Основное'));
      expect(find.text('Озёра Карелии'), findsOneWidget);
      repository.failWrite = true;
      await tester.enterText(
        find.widgetWithText(TextField, 'Озёра Карелии'),
        'Черновик',
      );
      await tester.pump();
      await press(tester, find.text('Основное'));
      await press(tester, find.text('Исследование'));
      expect(find.text('Основное'), findsOneWidget);
      expect(find.text('Черновик'), findsOneWidget);
      repository.failWrite = false;
      await press(tester, find.text('Основное'));
      await press(tester, find.text('Исследование'));
      expect(repository.data['Полевые записи'], 'Черновик');
      expect(find.text('Исследование'), findsOneWidget);
    },
  );

  testWidgets(
    'extension manager installs, searches, grants, updates and removes',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('memento/widgets');
      const code =
          '-- @id today\n-- @name Мой день\n-- @version 1.0.0\n-- @permissions calendar.read, notes.read, notes.write, tasks.read, tasks.write\nreturn memento.panel {kind="text", title="Мой день"}';
      String? source;
      var runs = 0;
      var reads = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pickExtension') {
          return source == null ? null : {'source': source, 'name': 'today'};
        }
        if (call.method == 'validate') return call.arguments != 'bad';
        runs++;
        reads = call.arguments['notes'] != null;
        expect(call.arguments['items'], isNull);
        return {
          'kind': 'text',
          'title': 'План на сегодня',
          'detail': 'На сегодня · 2',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester);
      await press(tester, find.byTooltip('Вкладки и панели'));
      await press(tester, find.text('Виджеты'));
      Future<void> pick() => press(tester, find.text('Установить из файла'));
      await pick();
      expect(find.text('Установить'), findsNothing);
      source = 'bad';
      await pick();
      expect(find.textContaining('Ошибка синтаксиса'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      source = code;
      await pick();
      expect(find.text('Установить расширение?'), findsOneWidget);
      await press(tester, find.text('Установить'));
      expect(runs, 0);
      await press(tester, find.byTooltip('Поиск расширений'));
      await tester.enterText(find.byType(TextField).first, 'time');
      await tester.pumpAndSettle();
      expect(find.text('Расширения не найдены'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'мой');
      await tester.pumpAndSettle();
      expect(find.text('Мой день'), findsOneWidget);
      await press(tester, find.byTooltip('Поиск расширений'));
      await press(tester, find.byTooltip('Включить today'));
      await press(tester, find.text('Читать и искать заметки'));
      await capture(tester, 'extension-access');
      await press(tester, find.text('Включить'));
      expect(reads, isTrue);
      expect(find.text('На сегодня · 2'), findsOneWidget);
      await capture(tester, 'extension-manager');
      await press(tester, find.text('Разрешения · 1 из 5'));
      await press(tester, find.text('Читать и искать заметки'));
      await press(tester, find.text('Сохранить'));
      expect(reads, isFalse);
      source = code.replaceFirst('1.0.0', '1.1.0');
      await pick();
      await press(tester, find.text('Отмена'));
      expect(find.text('План на сегодня'), findsOneWidget);
      await pick();
      await press(tester, find.text('Обновить'));
      expect(find.text('План на сегодня'), findsNothing);
      expect(find.textContaining('1.1.0'), findsOneWidget);
      await press(tester, find.byTooltip('Удалить расширение'));
      await press(tester, find.text('Удалить'));
      expect(find.text('Мой день'), findsNothing);
    },
    skip: !Platform.isMacOS,
  );

  testWidgets(
    'extension action requires approval before writing and can navigate to a calendar date',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('memento/widgets');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pickExtension') {
          return {
            'source': '-- @permissions tasks.write calendar.read\nreturn {}',
            'name': 'agenda',
          };
        }
        if (call.method == 'validate') return true;
        final event = call.arguments['event'];
        return {
          'kind': 'text',
          'title': 'Расписание',
          'controls': [
            {'kind': 'button', 'id': 'add', 'label': 'Запланировать обзор'},
            {'kind': 'button', 'id': 'show', 'label': 'Показать день'},
          ],
          if (event == 'add')
            'action': {
              'kind': 'tasks.create',
              'target': '2032-04-04',
              'text': 'Подвести итоги дня',
            },
          if (event == 'show')
            'action': {'kind': 'calendar.open', 'target': '2032-04-04'},
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester, dark: true);
      await press(tester, find.byTooltip('Вкладки и панели'));
      await press(tester, find.text('Виджеты'));
      await press(tester, find.text('Установить из файла'));
      await press(tester, find.text('Установить'));
      await press(tester, find.byTooltip('Включить agenda'));
      await press(tester, find.text('Создавать и завершать задачи'));
      await press(
        tester,
        find.text('Смотреть расписание и открывать календарь'),
      );
      await press(tester, find.text('Включить'));
      await press(tester, find.text('Запланировать обзор'));
      expect(repository.data['Задачи'], isNull);
      await capture(tester, 'extension-confirm');
      await press(tester, find.text('Отмена'));
      expect(repository.data['Задачи'], isNull);
      await press(tester, find.text('Запланировать обзор'));
      await press(tester, find.text('Подтвердить'));
      expect(
        repository.data['Задачи'],
        contains('Подвести итоги дня @start(2032-04-04)'),
      );
      await press(tester, find.text('Показать день'));
      expect(find.byKey(ValueKey(DateTime(2032, 4, 4))), findsOneWidget);
      expect(find.text('Подвести итоги дня'), findsWidgets);
    },
    skip: !Platform.isMacOS,
  );

  testWidgets(
    'interactive Lua panel shares state with the gallery and handles events',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('memento/widgets');
      final events = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final event = call.arguments['event'] as String;
        if (event.isNotEmpty) events.add(event);
        final state = call.arguments['state'] as Map;
        final n =
            ((state['count'] as num?) ?? 0).toInt() + (event == 'add' ? 1 : 0);
        final active = event == 'pause' || state['pause'] == 1;
        return {
          'kind': 'progress',
          'title': 'Фокус',
          'detail': 'Сессии · $n из 4',
          'value': n / 4,
          'controls': [
            {'id': 'add', 'kind': 'button', 'label': '+ Сессия'},
            {'id': 'reset', 'kind': 'button', 'label': 'Сбросить'},
            {
              'id': 'pause',
              'kind': 'toggle',
              'label': 'Перерыв',
              'active': active,
            },
          ],
          'state': {'count': n, 'pause': active ? 1 : 0},
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester, dark: true);
      await press(tester, find.byTooltip('Вкладки и панели'));
      await press(tester, find.text('Виджеты'));
      await press(tester, find.byType(Switch).last);
      await press(tester, find.text('Открыть панель'));
      await press(tester, find.text('+ Сессия').last);
      expect(find.text('25%'), findsNWidgets(2));
      await press(tester, find.text('Перерыв').first);
      expect(events, ['add', 'pause']);
      expect(
        tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .every((chip) => chip.selected),
        isTrue,
      );
      await press(tester, find.text('Город между рек'));
      await capture(tester, 'focus-panel');
      expect(find.text('25%'), findsOneWidget);
    },
    skip: !Platform.isMacOS,
  );

  testWidgets('countdown can set or clear a time and opt into reminders', (
    tester,
  ) async {
    repository.data['Вставки'] = '';
    await mount(tester);
    await press(tester, find.text('Вставки'));
    await tester.enterText(find.byType(TextField).last, '/countdown');
    await tester.pumpAndSettle();
    await press(tester, find.text('Обратный отсчёт'));
    await press(tester, find.text('Добавить время'));
    await press(tester, find.text('Готово'));
    await press(tester, find.text('Напомнить в конце'));
    await press(tester, find.byTooltip('Убрать время'));
    expect(find.text('Напомнить в конце'), findsNothing);
    await press(tester, find.text('Добавить время'));
    await press(tester, find.text('Готово'));
    await press(tester, find.text('Напомнить в конце'));
    await capture(tester, 'countdown-time');
    await press(tester, find.text('Вставить'));
    expect(find.textContaining('09:00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(
      countdownReminders(
        'Вставки',
        repository.data['Вставки']!,
      ).single.plan.reminder?.hour,
      9,
    );
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isMacOS);

  testWidgets(
    'journal preview and day template create one real task and a reusable note',
    (tester) async {
      await mount(tester);
      await press(tester, find.text('Планировщик'));
      await press(tester, find.text('Календарь'));
      await press(tester, find.byTooltip('Следующий месяц'));
      final now = DateTime.now();
      final date = DateTime(now.year, now.month + 1, 14);
      final iso = dayKey(date);
      final path = 'Дневник/$iso';
      await press(tester, find.byKey(ValueKey(date)));
      expect(repository.folders, isEmpty);
      await press(tester, find.text('Шаблоны календаря'));
      await press(tester, find.text('Шаблон дня'));
      final field = find.byKey(const ValueKey('template-source'));
      const source =
          '## {{weekday}}, {{date:DD.MM.YYYY}}\n\n### Главное\n- [ ] Составить план @start({{date}})\n\n### Дневник\nМаршрут на ';
      await tester.enterText(field, source);
      await tester.pumpAndSettle();
      await press(tester, find.text('{{title}}'));
      expect(find.textContaining('Маршрут на $iso'), findsOneWidget);
      await capture(tester, 'journal-template');
      await press(tester, find.text('Сохранить шаблон'));
      expect(repository.data['Шаблоны Memento/День'], '$source{{title}}');
      expect(repository.data.containsKey(path), isFalse);
      expect(find.text('Составить план'), findsNothing);
      await press(tester, find.text('Создать заметку дня'));
      expect(repository.data[path], contains('Маршрут на $iso'));
      expect(find.text(path), findsOneWidget);
      await capture(tester, 'journal-page');
      await press(tester, find.byTooltip('Вернуться к задачам'));
      expect(find.byKey(ValueKey('journal-$iso')), findsOneWidget);
      expect(find.text('Составить план'), findsOneWidget);
      await capture(tester, 'journal');
      repository.data[path] = 'Правки из другой программы';
      await press(tester, find.text('Открыть заметку дня'));
      expect(repository.data[path], 'Правки из другой программы');
      await press(tester, find.byTooltip('Вернуться к задачам'));
      expect(
        repository.data.keys.where((k) => k.startsWith('Дневник/')),
        hasLength(1),
      );
      expect(find.text('Составить план'), findsNothing);
    },
  );

  testWidgets(
    'journal week and month actions keep the selected day and recover from write errors',
    (tester) async {
      await mount(tester, dark: true);
      await press(tester, find.text('Планировщик'));
      await press(tester, find.text('Календарь'));
      final now = DateTime.now();
      final selected = DateTime(now.year, now.month, 12);
      await press(tester, find.byKey(ValueKey(selected)));
      await press(tester, find.text('Шаблоны календаря'));
      await press(tester, find.text('Шаблон недели'));
      await capture(tester, 'journal-dark');
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final field = find.byKey(const ValueKey('template-source'));
      await tester.enterText(field, '# Итоги {{start}}');
      repository.failWrite = true;
      await press(tester, find.text('Сохранить шаблон'));
      expect(
        find.textContaining('Не удалось сохранить шаблон'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(field).controller?.text,
        '# Итоги {{start}}',
      );
      repository.failWrite = false;
      await press(tester, find.text('Сохранить шаблон'));
      expect(find.byType(Dialog), findsNothing);
      await press(tester, find.text('Неделя'));
      final monday = dayKey(
        DateTime(now.year, now.month, 13 - selected.weekday),
      );
      expect(repository.data['Недели/$monday'], '# Итоги $monday');
      await press(tester, find.byTooltip('Вернуться к задачам'));
      await press(tester, find.text('Месяц'));
      expect(
        repository.data['Месяцы/${dayKey(selected).substring(0, 7)}'],
        contains('Фокус месяца'),
      );
      await press(tester, find.byTooltip('Вернуться к задачам'));
      expect(find.byTooltip('Открыть заметку недели'), findsOneWidget);
      expect(find.byTooltip('Открыть заметку месяца'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, 75),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'journal-compact');
    },
  );

  testWidgets(
    'modular workspace shows notes beside tasks and collapses to mobile tabs',
    (tester) async {
      await mount(tester);
      await press(tester, find.text('Город между рек'));
      await press(tester, find.text('Планировщик'));
      await press(tester, find.byTooltip('Вкладки и панели'));
      await press(tester, find.text('Закрепить · Справа'));
      expect(find.text('Входящие'), findsWidgets);
      expect(find.text('Концепция'), findsOneWidget);
      expect(find.byTooltip('Вкладки и панели'), findsNWidgets(2));
      await capture(tester, 'workspace-split');
      tester.view.physicalSize = const Size(375, 740);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Вкладки и панели'), findsOneWidget);
      await press(tester, find.text('Город между рек').first);
      expect(find.text('Концепция'), findsOneWidget);
      tester.view.physicalSize = const Size(1360, 920);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Вкладки и панели'), findsNWidgets(2));
      await press(tester, find.byTooltip('Вкладки и панели').first);
      await press(tester, find.text('Собрать вкладки в центре'));
      expect(find.byTooltip('Вкладки и панели'), findsOneWidget);
    },
  );
  testWidgets('modular drag preserves editing and moves note to bottom', (
    tester,
  ) async {
    await mount(tester);
    await press(tester, find.text('Идеи для поездок'));
    await press(tester, find.text('Полевые записи'));
    await tester.enterText(find.byType(TextField).first, 'Запись в работе');
    await tester.pump();
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Полевые записи').at(1)),
    );
    await gesture.moveBy(const Offset(0, 55));
    await tester.pumpAndSettle();
    expect(find.text('Снизу'), findsOneWidget);
    await gesture.moveTo(tester.getCenter(find.text('Снизу')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Кижи и Валаам'), findsOneWidget);
    expect(find.text('Запись в работе'), findsOneWidget);
    expect(find.byTooltip('Вкладки и панели'), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 600));
    expect(repository.data['Полевые записи'], contains('Запись в работе'));
  });
  testWidgets(
    'modular settings and native Lua example with explicit enable and revoke',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('memento/widgets');
      var runs = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        runs++;
        expect(call.arguments['done'], 1);
        expect(call.arguments['total'], 2);
        return {
          'kind': 'progress',
          'title': 'Мои задачи',
          'detail': '1 из 2 выполнено',
          'value': .5,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester, dark: true);
      await press(tester, find.byTooltip('Настройки'));
      await press(tester, find.text('Навигация справа'));
      expect(tester.getCenter(find.text('Мои записи')).dx, greaterThan(900));
      await tester.drag(find.byType(Scrollable).last, const Offset(0, 320));
      await tester.pumpAndSettle();
      await capture(tester, 'workspace-settings');
      await press(tester, find.text('Виджеты и расширения'));
      expect(runs, 0);
      await press(tester, find.byType(Switch).first);
      expect(find.text('50%'), findsOneWidget);
      await capture(tester, 'workspace-lua');
      await press(tester, find.byType(Switch).first);
      expect(find.text('50%'), findsNothing);
      expect(runs, 1);
    },
  );
  testWidgets('modular editor adds native progress, HTML, and a pasted link', (
    tester,
  ) async {
    repository.data['Вставки'] = '';
    await mount(tester);
    await press(tester, find.text('Вставки'));
    await tester.enterText(find.byType(TextField).last, '/progress');
    await tester.pumpAndSettle();
    await press(tester, find.text('Прогресс'));
    await tester.enterText(find.byType(TextField).last, 'Подготовка маршрута');
    await press(tester, find.text('Вставить'));
    expect(find.text('50%'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'https://example.org/');
    await tester.pumpAndSettle();
    await press(tester, find.text('Встроить ссылку'));
    expect(find.text('Загрузить example.org'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '/html');
    await tester.pumpAndSettle();
    await press(tester, find.text('HTML'));
    await tester.enterText(find.byType(TextField).last, '<h1>Тест</h1>');
    await press(tester, find.text('Вставить'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(repository.data['Вставки'], contains('<h1>Тест</h1>'));
    expect(repository.data['Вставки'], contains('https://example.org/'));
  });

  testWidgets(
    'modular custom Lua widget can be saved, enabled and placed in a note',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('memento/widgets');
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'validate'
            ? true
            : {'kind': 'text', 'title': 'Сводка', 'detail': 'День в пути'},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester);
      await press(tester, find.byTooltip('Вкладки и панели'));
      await press(tester, find.text('Виджеты'));
      await press(tester, find.text('Создать виджет Lua'));
      await tester.enterText(find.byType(TextField).first, 'travel');
      await tester.enterText(
        find.byType(TextField).last,
        "return memento.widget{kind='text',title='Сводка',detail='День в пути'}",
      );
      await press(tester, find.text('Сохранить'));
      expect(find.text('День в пути'), findsNothing);
      await press(tester, find.byType(Switch).last);
      expect(find.text('День в пути'), findsOneWidget);
      await press(tester, find.text('Полевые записи'));
      await tester.enterText(find.byType(TextField).first, '/widget');
      await tester.pumpAndSettle();
      await press(tester, find.text('Виджет Lua'));
      await press(tester, find.text('Вставить'));
      expect(find.text('День в пути'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(repository.data['Полевые записи'], contains('travel'));
      expect(
        repository.data['Полевые записи'],
        isNot(contains('return memento')),
      );
      await press(tester, find.text('Виджеты'));
      await press(tester, find.byType(Switch).last);
      await press(tester, find.text('Полевые записи').last);
      expect(find.text('Виджет отключён'), findsOneWidget);
    },
  );
  testWidgets('modular split panes reflect a task completed in the planner', (
    tester,
  ) async {
    repository.data['Список книг'] = '- [ ] Прочитать рассказ';
    repository.data.remove('Город между рек');
    await mount(tester);
    await press(tester, find.text('Список книг'));
    await press(tester, find.text('Планировщик'));
    await press(tester, find.byTooltip('Вкладки и панели'));
    await press(tester, find.text('Закрепить · Справа'));
    await press(tester, find.byType(Checkbox).last);
    expect(repository.data['Список книг'], '- [x] Прочитать рассказ');
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
  });
}
