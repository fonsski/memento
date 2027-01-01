import 'planner.dart';

String _normalize(String value) => value.toLowerCase().replaceAll('ё', 'е');

class TaskSearch {
  TaskSearch(String query)
    : _tokens = _normalize(
        query,
      ).split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  final List<String> _tokens;

  String? detail(Plan plan) {
    if (_tokens.isEmpty) return null;
    bool hit(String text) => _tokens.any(_normalize(text).contains);
    final details = [
      for (final s in plan.subtasks)
        if (hit(s.title)) 'Подзадача · ${s.title}',
      for (final s in plan.checklist)
        if (hit(s.title)) 'Чек-лист · ${s.title}',
    ];
    return details.isEmpty ? null : details.join('    ');
  }

  bool matches(NoteTask task) {
    if (_tokens.isEmpty) return true;
    final p = task.plan;
    final text = _normalize(
      [
        p.title,
        p.note,
        p.area,
        p.project,
        p.section,
        task.path,
        for (final tag in p.tags) '#$tag',
        for (final step in [...p.subtasks, ...p.checklist]) step.title,
      ].join('\n'),
    );
    return _tokens.every(text.contains);
  }
}
