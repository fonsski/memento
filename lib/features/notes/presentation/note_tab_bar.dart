import 'package:flutter/material.dart';

import '../../../core/theme/memento_colors.dart';
import '../domain/note_tree_node.dart';
import '../../workspace/desk.dart';

/// Open notes share the same tab order as the editor stack.
/// Purely presentational — which notes are open and which is active is
/// owned by the caller.
class NoteTabBar extends StatelessWidget {
  const NoteTabBar({
    super.key,
    required this.openNotes,
    required this.activeId,
    required this.onSelect,
    required this.onClose,
    this.drag,
    this.drop,
  });
  final ValueChanged<bool>? drag;
  final void Function(String, String)? drop;

  final List<NoteTreeNode> openNotes;
  final String? activeId;
  final ValueChanged<NoteTreeNode> onSelect;
  final ValueChanged<NoteTreeNode> onClose;

  static const double height = 36;

  @override
  Widget build(BuildContext context) {
    if (openNotes.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final NoteTreeNode note in openNotes)
              _Reveal(
                key: ValueKey(note.id),
                active: note.id == activeId,
                child: DragTarget<String>(
                  onAcceptWithDetails: (e) => drop?.call(e.data, note.id),
                  builder: (context, items, _) => Draggable<String>(
                    data: note.id,
                    onDragStarted: () => drag?.call(true),
                    onDragEnd: (_) => drag?.call(false),
                    feedback: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(note.title),
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            width: 2,
                            color: items.isEmpty
                                ? Colors.transparent
                                : Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                      child: _NoteTab(
                        note: note,
                        active: note.id == activeId,
                        onTap: () => onSelect(note),
                        onClose: () => onClose(note),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Reveal extends StatefulWidget {
  const _Reveal({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(_Reveal old) {
    super.didUpdateWidget(old);
    if (!old.active) _show();
  }

  void _show() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      Scrollable.ensureVisible(context, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _NoteTab extends StatelessWidget {
  const _NoteTab({
    required this.note,
    required this.active,
    required this.onTap,
    required this.onClose,
  });

  final NoteTreeNode note;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClose;

  static const double _maxLabelWidth = 160;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final MementoColors colors = theme.extension<MementoColors>()!;
    final Color mutedColor = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            color: active ? colors.navPanel : Colors.transparent,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                switch (note.id) {
                  Desk.tasks => Icons.check_circle_outline,
                  Desk.graph => Icons.hub_rounded,
                  Desk.settings => Icons.settings_outlined,
                  Desk.widgets => Icons.widgets_outlined,
                  final id when id.startsWith('/lua/') =>
                    Icons.extension_outlined,
                  _ => Icons.article_outlined,
                },
                size: 15,
                color: active ? theme.colorScheme.primary : mutedColor,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxLabelWidth),
                child: Text(
                  note.title,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: active ? null : mutedColor,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: onClose,
                child: Icon(
                  note.id.startsWith('/') ? Icons.close_rounded : Icons.close,
                  size: 14,
                  color: mutedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
