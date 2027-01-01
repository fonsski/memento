import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';

Future<String?> newSection(BuildContext context, Set<String> names) {
  String name = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        final duplicate = names.any(
          (n) => n.toLowerCase() == name.toLowerCase(),
        );
        void submit() {
          if (!duplicate && name.isNotEmpty) Navigator.pop(context, name);
        }

        return AlertDialog(
          title: const Text('Новый раздел'),
          content: SizedBox(
            width: 320,
            child: TextFormField(
              autofocus: true,
              onChanged: (value) => change(() => name = value.trim()),
              onFieldSubmitted: (_) => submit(),
              decoration: InputDecoration(
                labelText: 'Название раздела',
                errorText: duplicate ? 'Уже существует' : null,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: name.isEmpty || duplicate ? null : submit,
              child: const Text('Создать'),
            ),
          ],
        );
      },
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.name,
    required this.count,
    required this.add,
    required this.move,
  });
  final String name;
  final int count;
  final VoidCallback add;
  final ValueChanged<NoteTask> move;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = name.isEmpty ? 'Без раздела' : name;
    return DragTarget<NoteTask>(
      onAcceptWithDetails: (d) => move(d.data),
      builder: (_, incoming, ignored) => AnimatedContainer(
        duration: motion(context, 160),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(top: 10, bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: theme.colorScheme.primary.withValues(
            alpha: incoming.isEmpty ? .045 : .18,
          ),
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.titleMedium)),
            Text('$count', style: theme.textTheme.labelSmall),
            const SizedBox(width: 6),
            Tool(Icons.add_rounded, 'Добавить задачу · $label', add),
          ],
        ),
      ),
    );
  }
}

class TaskDrop extends StatefulWidget {
  const TaskDrop({
    super.key,
    required this.task,
    required this.sameDay,
    required this.insert,
    required this.child,
  });
  final NoteTask task;
  final bool sameDay;
  final void Function(NoteTask, bool) insert;
  final Widget child;
  @override
  State<TaskDrop> createState() => _TaskDropState();
}

class _TaskDropState extends State<TaskDrop> {
  bool below = false;
  bool lowerHalf(Offset point) {
    final box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(point).dy >= box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) => DragTarget<NoteTask>(
    onWillAcceptWithDetails: (d) =>
        d.data != widget.task &&
        (!widget.sameDay || d.data.nextDate == widget.task.nextDate),
    onMove: (d) {
      final value = lowerHalf(d.offset);
      if (value != below) setState(() => below = value);
    },
    onAcceptWithDetails: (d) => widget.insert(d.data, lowerHalf(d.offset)),
    builder: (context, candidates, rejected) => Stack(
      children: [
        widget.child,
        if (candidates.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            top: below ? null : 0,
            bottom: below ? 0 : null,
            child: IgnorePointer(
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
