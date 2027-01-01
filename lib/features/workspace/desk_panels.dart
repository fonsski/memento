import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../notes/domain/note_tree_node.dart';
import '../notes/presentation/note_tab_bar.dart';
import 'desk.dart';
import 'widget_engine.dart';

class DeskPanels extends StatefulWidget {
  const DeskPanels({
    super.key,
    required this.desk,
    required this.changed,
    required this.select,
    required this.close,
    required this.body,
    required this.start,
    required this.leading,
    required this.create,
  });
  final Desk desk;
  final VoidCallback changed, create;
  final ValueChanged<String> select, close;
  final Widget Function(String id) body;
  final Widget start, leading;
  @override
  State<DeskPanels> createState() => _DeskPanelsState();
}

class _DeskPanelsState extends State<DeskPanels> {
  Desk get desk => widget.desk;
  bool dragging = false;
  void move(String id, Dock d, {String? before}) {
    if (before != null && desk.location(id) == d) {
      final group = desk.groups[d]!;
      final index = group.indexOf(before);
      if (group.indexOf(id) < index) before = group.elementAtOrNull(index + 1);
    }
    desk.move(id, d, before: before);
    widget.changed();
  }

  Widget _group(Dock d, {bool folded = false}) {
    final ids = folded ? desk.tabs.toList() : desk.groups[d]!;
    final active = folded ? desk.current : desk.selected[d];
    final theme = Theme.of(context);
    return Listener(
      key: ValueKey(d),
      onPointerDown: (_) {
        if (!folded && desk.focused != d && active != null) {
          desk.focused = d;
          widget.changed();
        }
      },
      child: Column(
        children: [
          Container(
            height: 48,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                if (d == Dock.center) widget.leading,
                Expanded(
                  child: ids.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text(
                            'Обзор',
                            style: theme.textTheme.labelMedium,
                          ),
                        )
                      : NoteTabBar(
                          openNotes: [
                            for (final id in ids)
                              NoteTreeNode(
                                id: id,
                                title: id.startsWith('/lua/')
                                    ? scriptTitle(id.substring(5))
                                    : Desk.labels[id] ?? id.split('/').last,
                              ),
                          ],
                          activeId: active,
                          onSelect: (n) => widget.select(n.id),
                          onClose: (n) => widget.close(n.id),
                          drag: (value) {
                            if (mounted) setState(() => dragging = value);
                          },
                          drop: (from, to) =>
                              move(from, desk.location(to) ?? d, before: to),
                        ),
                ),
                if (d == Dock.center)
                  Tool(Icons.add_rounded, 'Новый документ', widget.create),
                PopupMenuButton<String>(
                  tooltip: 'Вкладки и панели',
                  icon: const Icon(Icons.space_dashboard_outlined, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    maxWidth: 310,
                    minWidth: 210,
                  ),
                  onSelected: (key) {
                    if (key.startsWith('dock:') && active != null) {
                      move(active, Dock.values.byName(key.substring(5)));
                    } else if (key == 'reset') {
                      desk.reset();
                      widget.changed();
                    } else {
                      widget.select(key.substring(4));
                    }
                  },
                  itemBuilder: (_) => [
                    if (active != null)
                      for (final dest in Dock.values)
                        if (desk.location(active) != dest)
                          PopupMenuItem(
                            value: 'dock:${dest.name}',
                            child: Text('Закрепить · ${dest.label}'),
                          ),
                    if (active != null) const PopupMenuDivider(),
                    for (final entry in Desk.labels.entries)
                      PopupMenuItem(
                        value: 'tab:${entry.key}',
                        child: Text(entry.value),
                      ),
                    for (final id in desk.extensions)
                      PopupMenuItem(
                        value: 'tab:/lua/$id',
                        child: Text('Панель · ${scriptTitle(id)}'),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'reset',
                      child: Text('Собрать вкладки в центре'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ids.isEmpty
                ? widget.start
                : IndexedStack(
                    index: ids.indexOf(active ?? '').clamp(0, ids.length - 1),
                    sizing: StackFit.expand,
                    children: [for (final id in ids) widget.body(id)],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _grip(Dock d, double size) {
    final vertical = d == Dock.bottom;
    void resize(DragUpdateDetails event) {
      desk.sizes[d] =
          size +
          (d == Dock.left
              ? event.delta.dx
              : vertical
              ? -event.delta.dy
              : -event.delta.dx);
      setState(() {});
    }

    return MouseRegion(
      cursor: vertical
          ? SystemMouseCursors.resizeUpDown
          : SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: vertical ? null : resize,
        onVerticalDragUpdate: vertical ? resize : null,
        onHorizontalDragEnd: vertical ? null : (_) => widget.changed(),
        onVerticalDragEnd: vertical ? (_) => widget.changed() : null,
        child: SizedBox(
          width: vertical ? null : 6,
          height: vertical ? 6 : null,
          child: vertical
              ? const Divider(height: 1)
              : const VerticalDivider(width: 1),
        ),
      ),
    );
  }

  Widget _target(Dock d, Alignment alignment) {
    return Align(
      alignment: alignment,
      child: DragTarget<String>(
        onAcceptWithDetails: (e) => move(e.data, d),
        builder: (context, items, _) {
          final colors = Theme.of(context).colorScheme;
          return AnimatedContainer(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            duration: motion(context, 120),
            decoration: BoxDecoration(
              color: items.isEmpty ? colors.surface : colors.primary,
              border: Border.all(color: colors.primary),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              d.label,
              style: TextStyle(
                color: items.isEmpty ? colors.primary : colors.onPrimary,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final sides = [
        for (final d in [Dock.left, Dock.right])
          if (desk.groups[d]!.isNotEmpty) d,
      ];
      final bottom = desk.groups[Dock.bottom]!.isNotEmpty;
      final folded =
          box.maxWidth < 330 + sides.length * 326 ||
          (bottom && box.maxHeight < 560);
      double width(Dock d) => desk.sizes[d]!
          .clamp(320.0, (box.maxWidth - 330) / sides.length - 6)
          .toDouble();
      double height() =>
          desk.sizes[Dock.bottom]!.clamp(250.0, box.maxHeight - 280).toDouble();
      return Stack(
        fit: StackFit.expand,
        children: [
          if (folded)
            _group(Dock.center, folded: true)
          else
            Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (sides.contains(Dock.left)) ...[
                        SizedBox(
                          width: width(Dock.left),
                          child: _group(Dock.left),
                        ),
                        _grip(Dock.left, width(Dock.left)),
                      ],
                      Expanded(child: _group(Dock.center)),
                      if (sides.contains(Dock.right)) ...[
                        _grip(Dock.right, width(Dock.right)),
                        SizedBox(
                          width: width(Dock.right),
                          child: _group(Dock.right),
                        ),
                      ],
                    ],
                  ),
                ),
                if (bottom) ...[
                  _grip(Dock.bottom, height()),
                  SizedBox(height: height(), child: _group(Dock.bottom)),
                ],
              ],
            ),
          if (dragging) ...[
            _target(Dock.left, Alignment.centerLeft),
            _target(Dock.right, Alignment.centerRight),
            _target(Dock.bottom, Alignment.bottomCenter),
            _target(Dock.center, Alignment.center),
          ],
        ],
      );
    },
  );
}
