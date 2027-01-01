import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';

class StepSection extends StatelessWidget {
  const StepSection({
    super.key,
    required this.steps,
    required this.checklist,
    required this.toggle,
    required this.edit,
    this.remove,
    this.add,
    required this.schedule,
  });

  final List<TaskStep> steps;
  final bool checklist;
  final ValueChanged<int> toggle, edit;
  final ValueChanged<int>? remove;
  final VoidCallback? add;
  final String Function(TaskStep) schedule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = steps.where((s) => s.done).length;
    final label = checklist ? 'Чек-лист' : 'Подзадачи';
    final action = checklist ? 'Добавить пункт' : 'Добавить подзадачу';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              checklist ? Icons.checklist_rounded : Icons.account_tree_outlined,
              size: 17,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
            if (steps.isNotEmpty)
              Text('$done/${steps.length}', style: theme.textTheme.labelSmall),
            if (steps.isNotEmpty && add != null)
              Tool(Icons.add_rounded, action, add),
          ],
        ),
        if (steps.isNotEmpty) ...[
          const SizedBox(height: 5),
          TweenAnimationBuilder<double>(
            tween: Tween(end: done / steps.length),
            duration: motion(context, 260),
            curve: Curves.easeOutCubic,
            builder: (_, value, child) => LinearProgressIndicator(
              value: value,
              minHeight: 3,
              borderRadius: BorderRadius.circular(3),
              backgroundColor: theme.dividerColor,
            ),
          ),
          const SizedBox(height: 5),
        ],
        AnimatedSize(
          duration: motion(context),
          alignment: Alignment.topCenter,
          curve: Curves.easeOutCubic,
          child: Column(
            children: [
              for (final (index, step) in steps.indexed)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => edit(index),
                  child: Row(
                    children: [
                      Checkbox(
                        value: step.done,
                        onChanged: (_) => toggle(index),
                        visualDensity: VisualDensity.compact,
                        semanticLabel: step.title,
                        shape: checklist
                            ? RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              )
                            : const CircleBorder(),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: motion(context, 140),
                                style: theme.textTheme.bodyMedium!.copyWith(
                                  decoration: step.done
                                      ? TextDecoration.lineThrough
                                      : TextDecoration.none,
                                  color: step.done
                                      ? theme.colorScheme.onSurfaceVariant
                                      : theme.colorScheme.onSurface,
                                ),
                                child: Text(step.title),
                              ),
                              if (schedule(step).isNotEmpty)
                                Text(
                                  schedule(step),
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (remove != null)
                        Tool(
                          Icons.close_rounded,
                          checklist ? 'Удалить пункт' : 'Удалить подзадачу',
                          () => remove!(index),
                          iconSize: 15,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (steps.isEmpty && add != null)
          TextButton.icon(
            onPressed: add,
            icon: const Icon(Icons.add, size: 16),
            label: Text(action),
          ),
      ],
    );
  }
}

Future<String?> editCheckItem(BuildContext context, String original) {
  var title = original;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        void save() {
          if (title.trim().isNotEmpty) Navigator.pop(context, title.trim());
        }

        return AlertDialog(
          title: Text(original.isEmpty ? 'Новый пункт' : 'Изменить пункт'),
          content: SizedBox(
            width: 330,
            child: TextFormField(
              initialValue: title,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Пункт чек-листа'),
              onChanged: (v) => change(() => title = v),
              onFieldSubmitted: (_) => save(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: title.trim().isEmpty ? null : save,
              child: const Text('Готово'),
            ),
          ],
        );
      },
    ),
  );
}
