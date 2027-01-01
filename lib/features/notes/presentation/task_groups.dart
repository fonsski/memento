import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';

bool inGroup(NoteTask t, ProjectKey? group) =>
    group == null ||
    t.plan.area == group.area &&
        (group.project.isEmpty || t.plan.project == group.project);

String groupName(ProjectKey key) =>
    [key.area, key.project].where((s) => s.isNotEmpty).join('  /  ');

Future<ProjectKey?> newGroup(
  BuildContext context,
  TaskCatalog catalog, {
  String area = '',
  required bool project,
}) async {
  String name = '';
  if (!catalog.areas.contains(area)) area = '';
  return showDialog<ProjectKey>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        final entry = (
          area: project ? area : name.trim(),
          project: project ? name.trim() : '',
        );
        final duplicate = project
            ? catalog.projects.contains(entry)
            : catalog.areas.contains(entry.area);
        final ok = name.trim().isNotEmpty && !duplicate;
        return AlertDialog(
          title: Text(project ? 'Новый проект' : 'Новая область'),
          content: SizedBox(
            width: 350,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    autofocus: true,
                    onChanged: (v) => change(() => name = v),
                    decoration: InputDecoration(
                      labelText: 'Название',
                      errorText: duplicate ? 'Уже существует' : null,
                    ),
                    onFieldSubmitted: (_) {
                      if (ok) Navigator.pop(context, entry);
                    },
                  ),
                  if (project) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: area,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Область'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Без области'),
                        ),
                        for (final a in catalog.areas)
                          DropdownMenuItem(
                            value: a,
                            child: Text(a, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (a) => change(() => area = a ?? ''),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: ok ? () => Navigator.pop(context, entry) : null,
              child: const Text('Создать'),
            ),
          ],
        );
      },
    ),
  );
}

class TaskGroups extends StatelessWidget {
  const TaskGroups({
    super.key,
    required this.catalog,
    required this.tasks,
    required this.active,
    required this.tag,
    required this.select,
    required this.filter,
    required this.create,
  });
  final TaskCatalog catalog;
  final List<NoteTask> tasks;
  final ProjectKey? active;
  final String? tag;
  final ValueChanged<ProjectKey?> select;
  final ValueChanged<String?> filter;
  final ValueChanged<bool> create;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = [
      for (final a in ['', ...catalog.areas]) ...[
        if (a.isNotEmpty) (area: a, project: ''),
        ...catalog.projects.where((e) => e.area == a),
      ],
    ];
    Widget progress(ProjectKey key) {
      final all = tasks.where((t) => inGroup(t, key)).toList();
      final done = all.where((t) => t.done).length;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(
              value: all.isEmpty ? 0 : done / all.length,
              strokeWidth: 2.5,
              backgroundColor: theme.dividerColor,
            ),
          ),
          const SizedBox(width: 7),
          Text('$done/${all.length}', style: theme.textTheme.labelSmall),
        ],
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        PopupMenuButton<int>(
          tooltip: 'Области и проекты',
          onSelected: (i) {
            if (i == -2 || i == -3) {
              create(i == -2);
              return;
            }
            select(i < 0 ? null : entries[i]);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: -1, child: Text('Все области')),
            for (final (i, e) in entries.indexed)
              PopupMenuItem(
                value: i,
                child: Row(
                  children: [
                    if (e.project.isNotEmpty && e.area.isNotEmpty)
                      const SizedBox(width: 15),
                    Icon(
                      e.project.isEmpty
                          ? Icons.layers_outlined
                          : Icons.folder_open_rounded,
                      size: 17,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.project.isEmpty ? e.area : e.project,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (e.project.isNotEmpty) progress(e),
                  ],
                ),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem(value: -2, child: Text('Новый проект')),
            const PopupMenuItem(value: -3, child: Text('Новая область')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    active == null ? 'Области и проекты' : groupName(active!),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const Icon(Icons.expand_more, size: 16),
              ],
            ),
          ),
        ),
        if (active != null) progress(active!),
        if (active != null)
          Tool(
            Icons.close,
            'Все области',
            () => select(null),
            size: 26,
            iconSize: 15,
          ),
        if (catalog.tags.isNotEmpty)
          PopupMenuButton<String>(
            tooltip: 'Фильтр по тегу',
            onSelected: (v) => filter(v.isEmpty ? null : v),
            itemBuilder: (_) => [
              const PopupMenuItem(value: '', child: Text('Все теги')),
              for (final t in catalog.tags)
                PopupMenuItem(value: t, child: Text('#$t')),
            ],
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                tag == null ? '#  Теги' : '#$tag',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: tag == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        if (tag != null)
          Tool(
            Icons.close,
            'Все теги',
            () => filter(null),
            size: 26,
            iconSize: 15,
          ),
      ],
    );
  }
}
