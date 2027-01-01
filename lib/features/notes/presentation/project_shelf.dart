import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';
import 'task_groups.dart';

class ProjectShelf extends StatelessWidget {
  const ProjectShelf({
    super.key,
    required this.projects,
    required this.tasks,
    required this.active,
    required this.select,
    required this.move,
    required this.create,
    required this.compact,
  });
  final Set<ProjectKey> projects;
  final List<NoteTask> tasks;
  final ProjectKey? active;
  final ValueChanged<ProjectKey> select;
  final void Function(NoteTask, ProjectKey) move;
  final VoidCallback create;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final counts = <ProjectKey, int>{};
    for (final t in tasks) {
      if (!t.done) counts.update(t.plan.group, (n) => n + 1, ifAbsent: () => 1);
    }
    Widget target(ProjectKey key) {
      final selected = key == active;
      return DragTarget<NoteTask>(
        key: ValueKey(('project', key)),
        onWillAcceptWithDetails: (d) => d.data.plan.group != key,
        onAcceptWithDetails: (d) => move(d.data, key),
        builder: (context, incoming, ignored) {
          final over = incoming.isNotEmpty;
          final color = over || selected
              ? accent
              : theme.colorScheme.onSurfaceVariant;
          return AnimatedContainer(
            duration: motion(context, 150),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
            decoration: BoxDecoration(
              color: over
                  ? accent.withValues(alpha: .16)
                  : selected
                  ? accent.withValues(alpha: .08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: over
                    ? accent
                    : compact
                    ? theme.dividerColor
                    : Colors.transparent,
              ),
            ),
            child: InkWell(
              onTap: () => select(key),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    AnimatedScale(
                      scale: over ? 1.15 : 1,
                      duration: motion(context),
                      child: Icon(
                        over
                            ? Icons.drive_file_move_outline
                            : Icons.folder_outlined,
                        size: 19,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Tooltip(
                        message: groupName(key),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              key.project,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: selected ? accent : null,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (key.area.isNotEmpty)
                              Text(
                                key.area,
                                style: theme.textTheme.labelSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${counts[key] ?? 0}',
                      style: theme.textTheme.labelSmall?.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    final list = ListView(
      scrollDirection: compact ? Axis.horizontal : Axis.vertical,
      primary: false,
      children: [
        for (final project in projects)
          SizedBox(width: compact ? 185 : null, child: target(project)),
      ],
    );
    if (compact) {
      return SizedBox(
        height: MediaQuery.textScalerOf(context).scale(39) + 30,
        child: list,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 30, 12, 16),
      child: SizedBox(
        width: 215,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Проекты',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Tool(Icons.add_rounded, 'Создать проект', create),
                ],
              ),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }
}
