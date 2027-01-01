import 'note_repository.dart';
import 'note_search.dart';
import 'note_tree_node.dart';
import 'plan.dart';

enum NotePeriod {
  day(
    'День',
    'дня',
    'Дневник',
    '## {{weekday}}, {{date:DD.MM.YYYY}}\n\n### Главное\n\n### Заметки\n\n### Итоги дня',
  ),
  week(
    'Неделя',
    'недели',
    'Недели',
    '## {{start}} — {{end}}\n\n### Цели недели\n\n### Встречи\n\n### Итоги',
  ),
  month(
    'Месяц',
    'месяца',
    'Месяцы',
    '## {{title}}\n\n### Фокус месяца\n\n### Проекты\n\n### Что получилось',
  );

  const NotePeriod(
    this.label,
    this.genitive,
    this.folder,
    this.defaultTemplate,
  );
  final String label, genitive, folder, defaultTemplate;

  static const templates = 'Шаблоны Memento';
  String get templatePath => '$templates/$label';
  static bool isTemplate(String path) =>
      values.any((period) => period.templatePath == path);

  DateTime start(DateTime date) =>
      DateTime(date.year, date.month, switch (this) {
        day => date.day,
        week => date.day - date.weekday + 1,
        month => 1,
      });

  String title(DateTime selected) {
    final iso = dayKey(start(selected));
    return this == month ? iso.substring(0, 7) : iso;
  }

  String path(DateTime selected) => '$folder/${title(selected)}';

  String render(String source, DateTime selected, DateTime now) {
    final first = start(selected);
    final last = switch (this) {
      day => first,
      week => DateTime(first.year, first.month, first.day + 6),
      month => DateTime(first.year, first.month + 1, 0),
    };
    const weekdays = [
      'Понедельник',
      'Вторник',
      'Среда',
      'Четверг',
      'Пятница',
      'Суббота',
      'Воскресенье',
    ];
    final iso = dayKey(first);
    final variables = {
      'title': title(selected),
      'date': iso,
      'date:YYYY-MM-DD': iso,
      'date:DD.MM.YYYY':
          '${iso.substring(8)}.${iso.substring(5, 7)}.${iso.substring(0, 4)}',
      'weekday': weekdays[first.weekday - 1],
      'time': clockLabel(now),
      'start': iso,
      'end': dayKey(last),
    };
    return source.replaceAllMapped(
      RegExp(r'{{([^{}\n]+)}}'),
      (m) => variables[m[1]?.trim()] ?? m[0]!,
    );
  }
}

class PeriodicNotes {
  const PeriodicNotes(this.repository);
  final NoteRepository repository;

  Future<String?> _template(NotePeriod period, List<NoteTreeNode> tree) async {
    if (!flattenNotes(tree).any((note) => note.id == period.templatePath)) {
      return null;
    }
    return repository.readNote(period.templatePath);
  }

  Future<String?> template(NotePeriod period) async =>
      _template(period, await repository.loadTree());

  Future<void> saveTemplate(
    NotePeriod period,
    String? original,
    String content,
  ) async {
    final tree = await repository.loadTree();
    if (await _template(period, tree) != original) {
      throw StateError(
        'Шаблон изменился на диске. Скопируйте правки и откройте его снова.',
      );
    }
    if (original != null) {
      await repository.writeNote(period.templatePath, content);
    } else {
      await _create(tree, NotePeriod.templates, period.label, content);
    }
  }

  Future<String> open(
    NotePeriod period,
    DateTime selected, {
    String? initialContent,
  }) async {
    final tree = await repository.loadTree();
    final path = period.path(selected);
    if (flattenNotes(tree).any((note) => note.id == path)) return path;
    final content =
        initialContent ??
        period.render(
          await _template(period, tree) ?? period.defaultTemplate,
          selected,
          DateTime.now(),
        );
    try {
      return await _create(
        tree,
        period.folder,
        period.title(selected),
        content,
      );
    } on NoteAlreadyExists {
      // Another window may have won the exclusive create.
      if (flattenNotes(
        await repository.loadTree(),
      ).any((note) => note.id == path)) {
        return path;
      }
      rethrow;
    }
  }

  Future<String> _create(
    List<NoteTreeNode> tree,
    String folder,
    String title,
    String content,
  ) async {
    if (tree.any((node) => node.id == folder && !node.isFolder)) {
      throw StateError('Имя «$folder» занято заметкой.');
    }
    final parent = tree.where((node) => node.id == folder).firstOrNull;
    if (parent == null) {
      await repository.createFolder('', folder);
    } else if (parent.children.any(
      (node) => node.isFolder && node.title == title,
    )) {
      throw StateError('Имя «$title» занято папкой.');
    }
    return repository.createNote(folder, title, initialContent: content);
  }
}
