import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/workbench.dart';
import '../domain/table_data.dart';

class RecordTable extends StatefulWidget {
  const RecordTable({
    super.key,
    required this.rows,
    required this.onChange,
    required this.onAddRow,
    required this.onAddColumn,
    required this.onRemoveRow,
    required this.onRemoveColumn,
    required this.onDelete,
    this.onRowsChanged,
    this.board = false,
    this.onBoard,
  });
  final List<List<String>> rows;
  final void Function(int, int, String)? onChange;
  final VoidCallback? onAddRow, onAddColumn, onRemoveRow, onRemoveColumn;
  final VoidCallback onDelete;
  final ValueChanged<List<List<String>>>? onRowsChanged;
  final ValueChanged<bool>? onBoard;
  final bool board;
  @override
  State<RecordTable> createState() => _RecordTableState();
}

class _RecordTableState extends State<RecordTable> {
  late bool _board = widget.board;
  late int _group = defaultGroup(widget.rows.first);
  int? _sort;
  bool _descending = false;
  bool _searching = false;
  String _query = '';
  final _scroll = ScrollController();
  List<List<String>> get rows => widget.rows;
  List<String> get header => rows.first;
  String column(int i) => header[i].isEmpty ? 'Поле ${i + 1}' : header[i];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(RecordTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_group >= header.length) _group = defaultGroup(header);
    if ((_sort ?? 0) >= header.length) _sort = null;
    if (oldWidget.board != widget.board) _board = widget.board;
  }

  Future<void> _edit(int? index, String status) async {
    final data = index == null
        ? List.filled(header.length, '')
        : [...rows[index]];
    data[_group] = status;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(index == null ? 'Новая карточка' : 'Изменить карточку'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < header.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: TextFormField(
                      key: ValueKey(i),
                      initialValue: data[i],
                      autofocus: i == 0,
                      decoration: InputDecoration(labelText: column(i)),
                      onChanged: (v) => data[i] = v,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (index != null)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                'Удалить',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    final next = [...rows];
    if (index == null) {
      next.add(data);
    } else if (result) {
      next[index] = data;
    } else {
      next.removeAt(index);
    }
    widget.onRowsChanged?.call(next);
  }

  Widget _fields(bool grouping) => PopupMenuButton<int>(
    tooltip: grouping ? 'Группировать по' : 'Сортировка',
    icon: Icon(
      grouping
          ? Icons.view_week_outlined
          : _descending
          ? Icons.south
          : Icons.sort,
      size: 18,
      color: grouping || _sort != null
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    constraints: const BoxConstraints(minWidth: 168),
    style: IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onSelected: (i) => setState(() {
      if (grouping) {
        _group = i;
      } else {
        _descending = i == _sort && !_descending;
        _sort = i < 0 ? null : i;
      }
    }),
    itemBuilder: (_) => [
      if (!grouping)
        const PopupMenuItem(value: -1, child: Text('Исходный порядок')),
      for (int i = 0; i < header.length; i++)
        PopupMenuItem(
          value: i,
          child: Text(
            '${column(i)}${grouping ? (i == _group ? " ✓" : "") : (i == _sort ? (_descending ? " ↓" : " ↑") : "")}',
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ids = visibleRows(
      rows,
      query: _query,
      sort: _sort,
      descending: _descending,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 550;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 4,
                children: [
                  ViewSwitch(
                    options: const [
                      (Icons.table_rows_outlined, 'Таблица'),
                      (Icons.view_kanban_outlined, 'Канбан'),
                    ],
                    index: _board ? 1 : 0,
                    labels: wide,
                    onSelect: (i) {
                      setState(() => _board = i == 1);
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                      widget.onBoard?.call(_board);
                    },
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (wide)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            '${ids.length} из ${rows.length - 1}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      Tool(
                        Icons.filter_list,
                        'Фильтр',
                        () => setState(() {
                          _searching = !_searching;
                          if (!_searching) _query = '';
                        }),
                        active: _searching,
                      ),
                      _fields(false),
                      if (_board) _fields(true),
                      if (!_board) ...[
                        Tool(
                          Icons.playlist_add,
                          'Добавить строку',
                          widget.onAddRow,
                        ),
                        Tool(
                          Icons.playlist_remove,
                          'Удалить строку',
                          ids.isEmpty ? null : () => _removeRow(ids.last),
                        ),
                        Tool(
                          Icons.view_column_outlined,
                          'Добавить столбец',
                          widget.onAddColumn,
                        ),
                        Tool(
                          Icons.view_column,
                          'Удалить столбец',
                          widget.onRemoveColumn,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              AnimatedSize(
                duration: motion(context),
                curve: Curves.easeOutCubic,
                child: _searching
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextField(
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'Фильтр по всем полям',
                            isDense: true,
                            prefixIcon: Icon(Icons.search, size: 17),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 10),
              Scrollbar(
                controller: _scroll,
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Entrance(
                    key: ValueKey(_board),
                    child: _board
                        ? _kanban(ids, box.maxWidth)
                        : _table(ids, box.maxWidth),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _removeRow(int row) {
    if (row == rows.length - 1) {
      widget.onRemoveRow?.call();
    } else {
      widget.onRowsChanged?.call([...rows]..removeAt(row));
    }
  }

  Widget _table(List<int> ids, double width) {
    final theme = Theme.of(context);
    final extra = width >= 550 && header.length > 2 ? .4 : 0.0;
    final minColumn = width < 360 ? (width / 2).clamp(145.0, 170.0) : 170.0;
    return SizedBox(
      width: math.max(width, (header.length + extra) * minColumn),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(9),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Table(
            border: TableBorder.symmetric(
              inside: BorderSide(color: theme.dividerColor),
            ),
            columnWidths: {0: FlexColumnWidth(1 + extra)},
            children: [
              for (final row in [0, ...ids])
                TableRow(
                  key: ValueKey(row),
                  decoration: row == 0
                      ? BoxDecoration(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: .04,
                          ),
                        )
                      : null,
                  children: [
                    for (int col = 0; col < header.length; col++)
                      _Cell(
                        value: rows[row][col],
                        status:
                            row > 0 &&
                            [
                              'статус',
                              'status',
                            ].contains(header[col].toLowerCase()),
                        header: row == 0,
                        onChange: (value) =>
                            widget.onChange?.call(row, col, value),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kanban(List<int> ids, double width) {
    final theme = Theme.of(context);
    final groups = groupRows(rows, ids, _group);
    final cardWidth = ((width + 12) / groups.length - 12).clamp(185.0, 292.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, entry) in groups.entries.indexed)
          Padding(
            padding: EdgeInsets.only(right: i == groups.length - 1 ? 0 : 12),
            child: DragTarget<(_RecordTableState, int)>(
              onWillAcceptWithDetails: (details) => details.data.$1 == this,
              onAcceptWithDetails: (details) =>
                  widget.onChange?.call(details.data.$2, _group, entry.key),
              builder: (context, incoming, _) {
                final color = [
                  const Color(0xFF8590A3),
                  const Color(0xFF5280F1),
                  const Color(0xFF25AF84),
                  const Color(0xFFAD73E4),
                ][i % 4];
                return AnimatedContainer(
                  duration: motion(context, 150),
                  width: cardWidth,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: incoming.isEmpty
                        ? theme.colorScheme.onSurface.withValues(alpha: .035)
                        : theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 5, bottom: 6),
                        child: Row(
                          children: [
                            Icon(Icons.circle, color: color, size: 9),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                entry.key.isEmpty ? 'Без значения' : entry.key,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge,
                              ),
                            ),
                            Text(
                              '${entry.value.length}',
                              style: theme.textTheme.labelSmall,
                            ),
                            Tool(
                              Icons.add,
                              'Карточка в «${entry.key}»',
                              () => _edit(null, entry.key),
                              size: 28,
                            ),
                          ],
                        ),
                      ),
                      for (final row in entry.value)
                        _card(row, entry.key, cardWidth - 18),
                      InkWell(
                        onTap: () => _edit(null, entry.key),
                        borderRadius: BorderRadius.circular(7),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Row(
                            children: [
                              Icon(
                                Icons.add,
                                size: 16,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Добавить',
                                style: theme.textTheme.labelMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _card(int row, String group, double width) {
    final theme = Theme.of(context);
    final values = [
      for (final (i, value) in rows[row].indexed)
        if (i != _group && value.isNotEmpty) value,
    ];
    final content = Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: InkWell(
        onTap: () => _edit(row, group),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: width,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                values.firstOrNull ?? 'Без названия',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (values.length > 1) ...[
                const SizedBox(height: 8),
                Text(
                  values.skip(1).join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: LongPressDraggable<(_RecordTableState, int)>(
        delay: const Duration(milliseconds: 180),
        data: (this, row),
        feedback: Transform.rotate(angle: -.025, child: content),
        childWhenDragging: Opacity(opacity: .25, child: content),
        child: content,
      ),
    );
  }
}

class _Cell extends StatefulWidget {
  const _Cell({
    required this.value,
    required this.header,
    required this.status,
    required this.onChange,
  });
  final String value;
  final bool header, status;
  final ValueChanged<String> onChange;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  late final _controller = TextEditingController(text: widget.value);
  @override
  void didUpdateWidget(_Cell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.value) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = taskColumns.indexOf(widget.value);
    final input = TextField(
      maxLines: null,
      textInputAction: TextInputAction.done,
      keyboardType: TextInputType.text,
      inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
      controller: _controller,
      onChanged: widget.onChange,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: widget.header ? FontWeight.w600 : FontWeight.w400,
      ),
      decoration: InputDecoration(
        hintText: widget.header ? 'Поле' : null,
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
    );

    if (!widget.status) return input;
    final color = status < 0
        ? Colors.transparent
        : const [
            Color(0xFF8A95AB),
            Color(0xFF5384EE),
            Color(0xFF20AD83),
          ][status];
    return Row(
      children: [
        const SizedBox(width: 12),
        Icon(Icons.circle, size: 9, color: color),
        Expanded(child: input),
      ],
    );
  }
}
