import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/planner.dart';
import 'task_editor.dart';
import 'task_groups.dart';
import 'task_steps.dart';

class TaskCard extends StatefulWidget {
  const TaskCard({
    super.key,
    required this.task,
    this.searchDetail,
    required this.edit,
    required this.toggle,
    required this.save,
    required this.open,
    required this.tag,
    required this.canMoveProject,
    required this.showGroup,
  });
  final NoteTask task;
  final String? searchDetail;
  final VoidCallback edit, toggle, open;
  final ValueChanged<Plan> save;
  final ValueChanged<String> tag;
  final bool canMoveProject, showGroup;

  @override
  State<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<TaskCard>
    with AutomaticKeepAliveClientMixin {
  EdgeDraggingAutoScroller? _scroll;
  @override
  bool get wantKeepAlive => dragging;

  @override
  void dispose() {
    _scroll?.stopAutoScroll();
    super.dispose();
  }

  bool expanded = false, dragging = false;

  Widget _grip(ThemeData theme) => Draggable<NoteTask>(
    data: widget.task,
    maxSimultaneousDrags: 1,
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () {
      _scroll = EdgeDraggingAutoScroller(
        Scrollable.of(context),
        velocityScalar: 28,
      );
      setState(() => dragging = true);
      updateKeepAlive();
    },
    onDragUpdate: (d) {
      final viewport =
          _scroll?.scrollable.context.findRenderObject() as RenderBox?;
      if (viewport == null || viewport.size.height < 64) return;
      final position = viewport.globalToLocal(d.globalPosition);
      if (position.dx < 0 || position.dx > viewport.size.width) {
        _scroll?.stopAutoScroll();
        return;
      }
      _scroll?.startAutoScrollIfNecessary(
        Rect.fromCenter(center: d.globalPosition, width: 1, height: 64),
      );
    },
    onDragEnd: (_) {
      _scroll?.stopAutoScroll();
      _scroll = null;
      if (mounted) {
        setState(() => dragging = false);
        updateKeepAlive();
      }
    },
    feedback: FractionalTranslation(
      translation: const Offset(-.2, -.5),
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 6,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 225,
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                Icon(
                  Icons.drive_file_move_outline,
                  size: 19,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.task.plan.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    child: MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Tooltip(
        message: widget.canMoveProject
            ? 'Перетащить в проект'
            : 'Изменить порядок задач',
        child: SizedBox(
          width: 24,
          height: 44,
          child: Icon(
            Icons.drag_indicator_rounded,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .6),
          ),
        ),
      ),
    ),
  );

  Widget _section(bool check) {
    final task = widget.task;
    final plan = task.plan;
    final steps = check ? plan.checklist : plan.subtasks;
    void replace(int i, TaskStep next) {
      final changed = [...steps]..[i] = next;
      widget.save(
        check
            ? plan.revise(checklist: changed)
            : plan.revise(subtasks: changed),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: StepSection(
        steps: steps,
        checklist: check,
        toggle: (i) => replace(i, steps[i].toggle()),
        schedule: stepSchedule,
        edit: (i) async {
          final next = await editStep(context, steps[i], checklist: check);
          if (!mounted || next == null || widget.task.line != task.line) return;
          replace(i, next);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final t = widget.task, p = t.plan;
    final accent = theme.colorScheme.primary;
    final hasDetails =
        p.note.isNotEmpty || p.subtasks.isNotEmpty || p.checklist.isNotEmpty;
    final reveal = expanded && hasDetails;
    final muted = theme.textTheme.labelSmall;
    Widget progress(List<TaskStep> steps, IconData icon) {
      final done = steps.where((s) => s.done).length;
      final color = done == steps.length ? const Color(0xff239d7a) : accent;
      return InkWell(
        onTap: () => setState(() => expanded = !expanded),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text('$done/${steps.length}', style: muted?.copyWith(color: color)),
          ],
        ),
      );
    }

    return AnimatedOpacity(
      opacity: dragging ? .35 : 1,
      duration: motion(context, 130),
      child: AnimatedContainer(
        duration: motion(context),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 5),
        decoration: BoxDecoration(
          color: reveal ? accent.withValues(alpha: .035) : Colors.transparent,
          border: Border.all(
            color: reveal ? accent.withValues(alpha: .2) : Colors.transparent,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: AnimatedSize(
          alignment: Alignment.topCenter,
          duration: motion(context, 250),
          curve: Curves.easeOutCubic,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: widget.edit,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      _grip(theme),
                      Checkbox(
                        value: t.done,
                        onChanged: (_) => widget.toggle(),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.title,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: t.done
                                    ? theme.colorScheme.onSurfaceVariant
                                    : null,
                                decoration: t.done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            if (!reveal && widget.searchDetail != null)
                              Text(
                                widget.searchDetail!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: accent,
                                ),
                              ),
                            if (p.note.isNotEmpty && !reveal)
                              Text(
                                p.note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 12,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (p.subtasks.isNotEmpty)
                                  progress(
                                    p.subtasks,
                                    Icons.account_tree_outlined,
                                  ),
                                if (p.checklist.isNotEmpty)
                                  progress(
                                    p.checklist,
                                    Icons.checklist_rounded,
                                  ),
                                if (widget.showGroup &&
                                    (p.area.isNotEmpty || p.project.isNotEmpty))
                                  Text(
                                    groupName(p.group),
                                    style: muted?.copyWith(color: accent),
                                  ),
                                for (final tag in p.tags)
                                  InkWell(
                                    onTap: () => widget.tag(tag),
                                    child: Text(
                                      '#$tag',
                                      style: muted?.copyWith(color: accent),
                                    ),
                                  ),
                                if (p.repeat != null)
                                  Text(
                                    '↻ ${repeatNames[p.repeat]}',
                                    style: muted,
                                  ),
                                if (p.reminder case final DateTime r)
                                  Text(
                                    'Напомнить · ${dateLabel(r)}, ${clockLabel(r)}',
                                    style: muted,
                                  ),
                                if (p.start case final DateTime d)
                                  Text('С ${dateLabel(d)}', style: muted),
                                if (p.due case final DateTime d)
                                  Text(
                                    'Срок · ${dateLabel(d)}',
                                    style: muted?.copyWith(
                                      color: !t.done && !d.isAfter(todayDate())
                                          ? theme.colorScheme.error
                                          : null,
                                    ),
                                  ),
                                if (t.path != Planner.inbox)
                                  Text(t.path, style: muted),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (hasDetails)
                        AnimatedRotation(
                          turns: reveal ? .5 : 0,
                          duration: motion(context),
                          child: Tool(
                            Icons.keyboard_arrow_down_rounded,
                            reveal ? 'Свернуть задачу' : 'Развернуть задачу',
                            () => setState(() => expanded = !expanded),
                          ),
                        ),
                      Tool(
                        Icons.arrow_outward_rounded,
                        'Открыть заметку',
                        widget.open,
                      ),
                    ],
                  ),
                ),
              ),
              if (reveal)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 24, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (p.note.isNotEmpty)
                        SelectableText(
                          p.note,
                          style: theme.textTheme.bodyMedium,
                        ),
                      if (p.subtasks.isNotEmpty) _section(false),
                      if (p.checklist.isNotEmpty) _section(true),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
