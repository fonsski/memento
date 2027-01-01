import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/slash_command.dart';

/// The "/" quick-insert popup: a compact list of matching commands.
/// Purely presentational — where it's positioned and how keyboard input
/// reaches it is the caller's responsibility (the menu itself never
/// takes focus, so the editor keeps it while the user keeps typing).
class SlashCommandMenu extends StatefulWidget {
  const SlashCommandMenu({
    super.key,
    required this.commands,
    required this.highlightedIndex,
    required this.onSelect,
  });

  final List<SlashCommand> commands;
  final int highlightedIndex;
  final ValueChanged<SlashCommand> onSelect;

  static const double width = 260;
  static const double maxHeight = 280;

  @override
  State<SlashCommandMenu> createState() => _SlashCommandMenuState();
}

class _SlashCommandMenuState extends State<SlashCommandMenu> {
  final _scroll = ScrollController();
  double get _extent => 30 + MediaQuery.textScalerOf(context).scale(16);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: motion(context),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void didUpdateWidget(SlashCommandMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightedIndex != oldWidget.highlightedIndex ||
        oldWidget.commands.length != widget.commands.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          revealMenuRow(context, _scroll, widget.highlightedIndex, _extent);
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const Map<String, IconData> _icons = {
    'heading1': Icons.title,
    'heading2': Icons.title,
    'heading3': Icons.title,
    'bulletList': Icons.format_list_bulleted,
    'numberedList': Icons.format_list_numbered,
    'checkbox': Icons.check_box_outlined,
    'quote': Icons.format_quote,
    'codeBlock': Icons.code,
    'divider': Icons.horizontal_rule,
    'table': Icons.table_chart_outlined,
    'board': Icons.view_kanban_outlined,
    'drawing': Icons.brush_outlined,
    'html': Icons.html,
    'embed': Icons.public,
    'progress': Icons.donut_large_rounded,
    'widget': Icons.widgets_outlined,
    'bookmark': Icons.bookmark_border,
    'countdown': Icons.event_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    final commands = widget.commands;
    return Material(
      color: theme.colorScheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(AppRadius.medium),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: SlashCommandMenu.width,
          maxHeight: SlashCommandMenu.maxHeight,
        ),
        child: commands.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Ничего не найдено',
                  style: theme.textTheme.bodySmall,
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                controller: _scroll,
                itemExtent: _extent,
                itemCount: commands.length,
                itemBuilder: (context, index) {
                  final SlashCommand command = commands[index];
                  return ListTile(
                    dense: true,
                    selected: index == widget.highlightedIndex,
                    selectedTileColor: theme.colorScheme.primaryContainer,
                    leading: Icon(
                      _icons[command.id] ?? Icons.article_outlined,
                      size: 18,
                    ),
                    title: Text(
                      command.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => widget.onSelect(command),
                  );
                },
              ),
      ),
    );
  }
}
