import 'package:flutter/material.dart';

import '../../../core/widgets/workbench.dart';
import '../domain/block.dart';

const blockFormats = {
  BlockType.paragraph: (Icons.notes, 'Текст'),
  BlockType.heading1: (Icons.looks_one_outlined, 'Заголовок 1'),
  BlockType.heading2: (Icons.looks_two_outlined, 'Заголовок 2'),
  BlockType.heading3: (Icons.looks_3_outlined, 'Заголовок 3'),
  BlockType.bulletListItem: (Icons.format_list_bulleted, 'Список'),
  BlockType.numberedListItem: (Icons.format_list_numbered, 'Нумерация'),
  BlockType.checkboxItem: (Icons.check_box_outlined, 'Задача'),
  BlockType.quote: (Icons.format_quote, 'Цитата'),
  BlockType.codeBlock: (Icons.data_object, 'Блок кода'),
};

const inlineFormats = {
  '**': (Icons.format_bold, 'Полужирный'),
  '*': (Icons.format_italic, 'Курсив'),
  '~~': (Icons.strikethrough_s, 'Зачёркнутый'),
  '==': (Icons.border_color_outlined, 'Выделить цветом'),
  '`': (Icons.code, 'Код'),
  '[[': (Icons.link, 'Ссылка на заметку'),
};

TextEditingValue toggleMark(TextEditingValue value, String marker) {
  if (!value.selection.isValid) return value;
  final a = value.selection.start;
  final b = value.selection.end;
  final end = marker == '[[' ? ']]' : marker;
  final text = value.text;
  final n = marker.length;
  final inside =
      a >= n &&
      text.substring(0, a).endsWith(marker) &&
      text.startsWith(end, b);
  final selected = text.substring(a, b);
  final includes =
      selected.length >= 2 * n &&
      selected.startsWith(marker) &&
      selected.endsWith(end);
  final start = inside
      ? a - n
      : includes
      ? a
      : a + n;
  final content = !inside && includes
      ? selected.substring(n, selected.length - n)
      : selected;
  return TextEditingValue(
    text: text.replaceRange(
      inside ? a - n : a,
      inside ? b + n : b,
      inside || includes ? content : '$marker$content$end',
    ),
    selection: TextSelection(
      baseOffset: start,
      extentOffset: start + content.length,
    ),
  );
}

class FormatBar extends StatelessWidget {
  const FormatBar({
    super.key,
    required this.onMark,
    required this.onType,
    required this.type,
  });
  final ValueChanged<String> onMark;
  final ValueChanged<BlockType> onType;
  final BlockType type;
  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 6,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PopupMenuButton<BlockType>(
                tooltip: 'Тип блока',
                onSelected: onType,
                itemBuilder: (_) => [
                  for (final e in blockFormats.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value.$2)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Icon(blockFormats[type]?.$1 ?? Icons.notes, size: 17),
                      const Icon(Icons.expand_more, size: 15),
                    ],
                  ),
                ),
              ),
              for (final item in inlineFormats.entries)
                Tool(
                  item.value.$1,
                  item.value.$2,
                  () => onMark(item.key),
                  size: 36,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class BlockGrip extends StatefulWidget {
  const BlockGrip({
    super.key,
    required this.index,
    required this.menu,
    required this.child,
  });
  final int index;
  final ValueChanged<Offset> menu;
  final Widget child;
  @override
  State<BlockGrip> createState() => _BlockGripState();
}

class _BlockGripState extends State<BlockGrip> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedOpacity(
            duration: motion(context, 130),
            opacity: _hover
                ? 1
                : MediaQuery.sizeOf(context).width < 600
                ? .6
                : .22,
            child: ReorderableDragStartListener(
              index: widget.index,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => widget.menu(d.globalPosition),
                child: Tooltip(
                  message: 'Действия с блоком · Потяните, чтобы переместить',
                  child: SizedBox(
                    width: 30,
                    height: 33,
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}
