import 'package:flutter/material.dart';

import '../../../core/theme/memento_colors.dart';
import '../domain/note_tree_node.dart';
import 'note_tree_context_menu.dart';

/// A single row of the notes tree: indent guide, expand chevron (folders
/// only), folder/note icon, and label. Purely presentational — expand and
/// selection state live in the parent [NoteTree]; right-clicking shows the
/// context menu and reports the chosen action via [onAction].
class NoteTreeItem extends StatelessWidget {
  const NoteTreeItem({
    super.key,
    required this.node,
    required this.depth,
    required this.expanded,
    required this.selected,
    required this.onTap,
    required this.onAction,
  });

  final NoteTreeNode node;
  final int depth;
  final bool expanded;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<NoteTreeAction> onAction;

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final NoteTreeAction? action = await showNoteTreeContextMenu(
      context: context,
      position: position,
      node: node,
    );
    if (context.mounted && action != null) {
      onAction(action);
    }
  }

  static const double rowHeight = 36;
  static const double indentPerLevel = 16;
  static const double _basePadding = 12;
  static const Duration _chevronDuration = Duration(milliseconds: 150);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final MementoColors colors = theme.extension<MementoColors>()!;
    final Color iconColor = theme.colorScheme.onSurface.withValues(alpha: 0.7);

    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: () {
          final RenderObject? box = context.findRenderObject();
          if (box is! RenderBox) return;
          _showContextMenu(
            context,
            box.localToGlobal(box.size.center(Offset.zero)),
          );
        },
        onSecondaryTapUp: (TapUpDetails details) =>
            _showContextMenu(context, details.globalPosition),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          height: rowHeight,
          padding: EdgeInsets.only(
            left:
                (node.isFolder ? 4 : _basePadding) +
                (depth * indentPerLevel).clamp(0, 118),
            right: _basePadding,
          ),
          decoration: BoxDecoration(
            color: selected ? colors.selectedBackground : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              SizedBox(
                width: node.isFolder ? 16 : 2,
                child: node.isFolder
                    ? AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: _chevronDuration,
                        curve: Curves.easeInOut,
                        child: Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: iconColor,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 4),
              Icon(
                node.isFolder
                    ? Icons.folder_outlined
                    : Icons.description_outlined,
                size: 16,
                color: selected ? theme.colorScheme.primary : iconColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  node.title,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
