import 'package:flutter/material.dart';

import '../../../core/theme/memento_colors.dart';
import '../domain/note_tree_node.dart';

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
  });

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
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final NoteTreeNode note in openNotes)
            _NoteTab(
              note: note,
              active: note.id == activeId,
              onTap: () => onSelect(note),
              onClose: () => onClose(note),
            ),
        ],
      ),
    );
  }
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
                Icons.article_outlined,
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
                child: Icon(Icons.close, size: 14, color: mutedColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
