import 'package:flutter/material.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/selection_layout.dart';

class SelectionTools extends StatelessWidget {
  const SelectionTools({
    super.key,
    required this.count,
    required this.arrange,
    required this.clear,
  });
  final int count;
  final ValueChanged<Arrange> arrange;
  final VoidCallback clear;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.dividerColor),
      ),
      elevation: 3,
      shadowColor: Colors.black12,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Text(
                'Выбрано · $count',
                style: theme.textTheme.labelMedium,
              ),
            ),
            if (count > 1)
              for (final e in const [
                (
                  Arrange.left,
                  Icons.align_horizontal_left_rounded,
                  'По левому краю',
                ),
                (
                  Arrange.top,
                  Icons.align_vertical_top_rounded,
                  'По верхнему краю',
                ),
                (Arrange.row, Icons.view_week_outlined, 'В ряд'),
                (Arrange.column, Icons.view_agenda_outlined, 'В столбец'),
              ])
                Tool(e.$2, e.$3, () => arrange(e.$1)),
            Tool(Icons.close, 'Снять выделение', clear),
          ],
        ),
      ),
    );
  }
}
