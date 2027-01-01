import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';
import 'task_editor.dart';

class InlineTask extends StatelessWidget {
  const InlineTask({
    super.key,
    required this.plan,
    required this.done,
    required this.edit,
    required this.toggle,
  });
  final Plan plan;
  final bool done;
  final VoidCallback edit, toggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurfaceVariant;
    final due = plan.due;
    final summary = [
      plan.area,
      plan.project,
      plan.section,
    ].where((s) => s.isNotEmpty).join('  /  ');
    Widget label(IconData icon, String value, {Color? color}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color ?? muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            style: theme.textTheme.labelSmall?.copyWith(color: color ?? muted),
          ),
        ),
      ],
    );
    Widget progress(IconData icon, List<TaskStep> items) {
      final done = items.where((s) => s.done).length;
      return label(icon, '$done/${items.length}', color: primary);
    }

    return AnimatedContainer(
      duration: motion(context),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
        color: primary.withValues(alpha: done ? .015 : .035),
      ),
      child: InkWell(
        onTap: edit,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 9, 7, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: done,
                onChanged: (_) => toggle(),
                semanticLabel: plan.title,
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.title,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: done ? muted : null,
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (plan.note.isNotEmpty)
                        Text(
                          plan.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 5),
                      Wrap(
                        runSpacing: 6,
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (summary.isNotEmpty)
                            label(
                              Icons.folder_outlined,
                              summary,
                              color: primary,
                            ),
                          if (plan.someday)
                            label(Icons.inventory_2_outlined, 'Когда-нибудь'),
                          if (plan.start case final DateTime date)
                            label(Icons.event_outlined, dateLabel(date)),
                          if (due != null)
                            label(
                              Icons.flag_outlined,
                              dateLabel(due),
                              color: !done && due.isBefore(todayDate())
                                  ? theme.colorScheme.error
                                  : null,
                            ),
                          if (plan.reminder case final DateTime r)
                            label(
                              Icons.notifications_none_rounded,
                              '${dateLabel(r)} · ${clockLabel(r)}',
                            ),
                          if (plan.repeat != null)
                            label(
                              Icons.repeat_rounded,
                              repeatNames[plan.repeat]!,
                            ),
                          if (plan.subtasks.isNotEmpty)
                            progress(
                              Icons.account_tree_outlined,
                              plan.subtasks,
                            ),
                          if (plan.checklist.isNotEmpty)
                            progress(Icons.checklist_rounded, plan.checklist),
                          for (final tag in plan.tags)
                            Text(
                              '#$tag',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: primary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Tool(Icons.tune_rounded, 'Изменить задачу', edit, iconSize: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class InlineGroup extends StatelessWidget {
  const InlineGroup({super.key, required this.entry, required this.showSource});
  final Plan entry;
  final VoidCallback showSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = [
      entry.area,
      entry.project,
      entry.section,
    ].where((s) => s.isNotEmpty).join('  /  ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(
            entry.section.isNotEmpty
                ? Icons.segment_rounded
                : entry.project.isEmpty
                ? Icons.layers_outlined
                : Icons.folder_open_rounded,
            size: 17,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 9),
          Flexible(child: Text(name, style: theme.textTheme.titleSmall)),
          const SizedBox(width: 5),
          Tool(
            Icons.code_rounded,
            'Изменить Markdown группы',
            showSource,
            iconSize: 16,
          ),
        ],
      ),
    );
  }
}
