import 'dart:async';
import '../../workspace/preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/workbench.dart';
import '../domain/block.dart';
import '../domain/document_layout.dart';
import '../domain/diagram.dart';
import '../domain/block_serializer.dart';
import '../domain/slash_command.dart';
import '../domain/planner.dart';
import 'task_editor.dart';
import 'inline_task.dart';
import 'task_locator.dart';
import 'block_canvas.dart';
import 'block_view.dart';
import '../domain/insert.dart';
import 'insert_view.dart';
import 'editor_actions.dart';
import 'inline_markdown_controller.dart';
import 'slash_command_menu.dart';

const Map<String, BlockType> _blockTypeForCommandId = {
  'heading1': BlockType.heading1,
  'heading2': BlockType.heading2,
  'heading3': BlockType.heading3,
  'bulletList': BlockType.bulletListItem,
  'numberedList': BlockType.numberedListItem,
  'checkbox': BlockType.checkboxItem,
  'quote': BlockType.quote,
  'codeBlock': BlockType.codeBlock,
  'divider': BlockType.divider,
  'table': BlockType.table,
  'board': BlockType.table,
  'drawing': BlockType.drawing,
};

class BlockEditor extends StatefulWidget {
  const BlockEditor({
    super.key,
    required this.initialContent,
    this.initialTask,
    this.loadCatalog,
    required this.onChanged,
    this.title,
    this.rename,
    this.onRequestDrawing,
    this.resolveAttachmentPath,
  });

  final String? title;
  final VoidCallback? rename;
  final String initialContent;
  final NoteTask? initialTask;
  final Future<TaskCatalog> Function()? loadCatalog;
  final ValueChanged<String> onChanged;

  /// Opens the drawing canvas — passed the block's current
  /// `attachmentPath` (`null` for a fresh drawing) so re-editing an
  /// existing one continues from it rather than starting blank — and
  /// returns the vault-relative path of the saved attachment, or `null`
  /// if cancelled. The drawing command is hidden from the "/" menu
  /// entirely while this is `null`.
  final Future<String?> Function(String? existingPath)? onRequestDrawing;

  /// Resolves a `Block.attachmentPath` (vault-relative) to an absolute
  /// on-disk path for display. Required for drawing blocks to render;
  /// see `NoteRepository.resolveAttachmentPath`.
  final String Function(String relativePath)? resolveAttachmentPath;

  @override
  State<BlockEditor> createState() => _BlockEditorState();
}

typedef _Snapshot = ({
  List<Block> blocks,
  Map<String, Offset> positions,
  Diagram diagram,
  String? originalBody,
});

class _BlockEditorState extends State<BlockEditor> {
  String? _highlight, _rawGroup;
  TaskLocator? _locator;
  final _taskLines = <String, int>{};
  late final _document = DocumentLayout.read(
    widget.initialContent,
    onCheckbox: (line, id) {
      _taskLines[id] = line;
      if (line == widget.initialTask?.index) _highlight = id;
    },
  );
  late List<Block> _blocks = _ensureTrailingParagraph(_document.blocks);
  late final Map<String, Offset> _positions = _document.positions;
  late Diagram _diagram = _document.diagram;
  late final Set<String> _boards = _document.boards;
  final List<_Snapshot> _undo = [], _redo = [];
  late _Snapshot _last;
  late String? _originalBody = DocumentLayout.searchable(widget.initialContent);
  String? _typing, _selected;
  DateTime? _lastInput;
  bool _canvas = false;
  final _pageScroll = ScrollController();
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};
  int _idCounter = 0;

  /// Bumped per block each time its drawing is re-saved — see
  /// `BlockView.attachmentVersion`'s doc comment for why this is needed
  /// on top of evicting the file from `ImageCache`.
  final Map<String, int> _attachmentVersions = {};

  String? _activeSlashBlockId;
  List<SlashCommand> _slashMatches = const [];
  int _slashHighlighted = 0;

  @override
  void initState() {
    super.initState();
    _last = _snapshot();
    for (final Block block in _blocks) {
      _ensureControllerFor(block);
    }
    if (widget.initialTask case final NoteTask task) {
      final lines = widget.initialContent.split('\n');
      final index = _blocks.indexWhere((b) => b.id == _highlight);
      if (index < 0 ||
          task.index >= lines.length ||
          lines[task.index] != task.line) {
        _highlight = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Строка задачи изменилась. Вернитесь в планировщик для обновления.',
                ),
              ),
            );
          }
        });
      } else {
        _locator = TaskLocator(index);
        unawaited(_locate(_locator!));
      }
    }
  }

  Future<void> _locate(TaskLocator locator) async {
    final found = await locator.reveal(_pageScroll);
    if (!mounted || _canvas) return;
    if (!found) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось прокрутить к задаче')),
      );
    }
  }

  @override
  void dispose() {
    for (final TextEditingController controller in _controllers.values) {
      controller.dispose();
    }
    for (final FocusNode node in _focusNodes.values) {
      node.dispose();
    }
    _pageScroll.dispose();
    super.dispose();
  }

  String _newBlockId() => 'new-${_idCounter++}';

  void _ensureControllerFor(Block block) {
    if (!textBlockTypes.contains(block.type)) return;
    if (_controllers.containsKey(block.id)) return;
    final InlineMarkdownController controller = InlineMarkdownController(
      text: block.text,
    );
    controller.addListener(() => _handleBlockTextChanged(block.id));
    _controllers[block.id] = controller;
    final node = FocusNode();
    _focusNodes[block.id] = node;
    void selectionChanged() {
      if (!mounted || _controllers[block.id] != controller) return;
      if (!node.hasFocus && _rawGroup == block.id) {
        setState(() => _rawGroup = null);
      }
      if (node.hasFocus &&
          _activeSlashBlockId != null &&
          _activeSlashBlockId != block.id) {
        setState(() => _activeSlashBlockId = null);
      }
      final selected =
          node.hasFocus &&
          controller.selection.isValid &&
          !controller.selection.isCollapsed;
      if (selected == (_selected == block.id)) return;
      setState(() => _selected = selected ? block.id : null);
    }

    node.addListener(selectionChanged);
    controller.addListener(selectionChanged);
  }

  /// The document always needs a text-bearing block at the end to type
  /// into — if it's empty, or ends with a divider/table/drawing (none
  /// of which offer that), append a fresh empty paragraph.
  List<Block> _ensureTrailingParagraph(List<Block> blocks) {
    if (blocks.isEmpty ||
        Insert.matches(blocks.last) ||
        !textBlockTypes.contains(blocks.last.type)) {
      return [...blocks, Block(id: _newBlockId(), type: BlockType.paragraph)];
    }
    return blocks;
  }

  _Snapshot _snapshot() => (
    blocks: [..._blocks],
    positions: {..._positions},
    diagram: _diagram,
    originalBody: _originalBody,
  );

  void _emitChange({String? typing, bool preserveBody = false}) {
    if (!preserveBody) _originalBody = null;
    final now = DateTime.now();
    if (typing == null ||
        typing != _typing ||
        _lastInput == null ||
        now.difference(_lastInput!).inMilliseconds > 600) {
      _undo.add(_last);
      if (_undo.length > 75) _undo.removeAt(0);
    }
    _lastInput = now;
    _typing = typing;
    _redo.clear();
    _last = _snapshot();
    _save();
  }

  void _save() => widget.onChanged(
    DocumentLayout(
      _blocks,
      _positions,
      boards: _boards,
      diagram: _diagram,
    ).markdown(originalBody: _originalBody),
  );

  void _restore(bool redo) {
    final from = redo ? _redo : _undo;
    if (from.isEmpty) return;
    (redo ? _undo : _redo).add(_last);
    final previous = from.removeLast();
    setState(() {
      _last = previous;
      _typing = null;
      _activeSlashBlockId = null;
      _selected = null;
      _originalBody = previous.originalBody;
      _diagram = previous.diagram;
      _blocks = [...previous.blocks];
      _positions
        ..clear()
        ..addAll(previous.positions);
      for (final id in _controllers.keys.toList()) {
        if (!_blocks.any(
          (b) => b.id == id && textBlockTypes.contains(b.type),
        )) {
          _releaseTextField(id);
        }
      }
      for (final block in _blocks) {
        _ensureControllerFor(block);
        final controller = _controllers[block.id];
        if (controller != null && controller.text != block.text) {
          controller.value = TextEditingValue(
            text: block.text,
            selection: TextSelection.collapsed(offset: block.text.length),
          );
        }
      }
    });
    _save();
  }

  void _mark(String id, String marker) {
    final controller = _controllers[id];
    if (controller == null) return;
    _typing = null;
    controller.value = toggleMark(controller.value, marker);
    _typing = null;
    _focusNodes[id]?.requestFocus();
  }

  void _convert(String id, BlockType type) {
    final index = _blocks.indexWhere((block) => block.id == id);
    if (index < 0 || !textBlockTypes.contains(_blocks[index].type)) return;
    if (type != BlockType.codeBlock &&
        type != BlockType.paragraph &&
        _blocks[index].text.contains('\n')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите однострочный блок')),
      );
      return;
    }
    setState(() => _blocks[index] = _blocks[index].copyWith(type: type));
    _emitChange();
  }

  void _move(int from, int to) {
    if (from == to || to < 0 || to >= _blocks.length) return;
    setState(() {
      final block = _blocks.removeAt(from);
      _blocks.insert(to, block);
      _blocks = _ensureTrailingParagraph(_blocks);
      _ensureControllerFor(_blocks.last);
    });
    _emitChange();
  }

  void _insert(int index, {Offset? at, Block? source}) {
    final id = _newBlockId();
    final block = Block(
      id: id,
      type: source?.type ?? BlockType.paragraph,
      text: source?.text ?? '',
      tableRows: source?.tableRows ?? [],
      checked: source?.checked ?? false,
      attachmentPath: source?.attachmentPath,
      imageAlt: source?.imageAlt ?? 'Рисунок',
      codeInfo: source?.codeInfo ?? '',
    );
    setState(() {
      _blocks.insert(index, block);
      if (source != null && _boards.contains(source.id)) _boards.add(id);
      if (at != null) _positions[id] = at;
      _ensureControllerFor(block);
      _activeSlashBlockId = null;
    });
    _emitChange();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[id]?.requestFocus();
    });
  }

  Future<void> _menu(Block block, Offset at) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final i = _blocks.indexWhere((b) => b.id == block.id);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final item in [
          ('insert', Icons.add, 'Вставить ниже'),
          ('duplicate', Icons.copy_outlined, 'Дублировать'),
          if (i > 0) ('up', Icons.arrow_upward, 'Выше'),
          if (i < _blocks.length - 1) ('down', Icons.arrow_downward, 'Ниже'),
          ('delete', Icons.delete_outline, 'Удалить блок'),
        ])
          PopupMenuItem(
            value: item.$1,
            height: 38,
            child: Row(
              children: [
                Icon(item.$2, size: 17),
                const SizedBox(width: 10),
                Text(item.$3),
              ],
            ),
          ),
        if (textBlockTypes.contains(block.type)) ...[
          const PopupMenuDivider(),
          for (final entry in blockFormats.entries)
            PopupMenuItem(
              value: entry.key.name,
              height: 36,
              child: Row(
                children: [
                  Icon(entry.value.$1, size: 17),
                  const SizedBox(width: 10),
                  Text(entry.value.$2),
                ],
              ),
            ),
        ],
      ],
    );
    if (!mounted ||
        choice == null ||
        i < 0 ||
        i >= _blocks.length ||
        _blocks[i].id != block.id) {
      return;
    }
    switch (choice) {
      case 'insert':
        _insert(i + 1);
      case 'duplicate':
        _insert(i + 1, source: block);
      case 'up':
        _move(i, i - 1);
      case 'down':
        _move(i, i + 1);
      case 'delete':
        _deleteBlock(block.id);
      default:
        _convert(block.id, BlockType.values.byName(choice));
    }
  }

  void _handleBlockTextChanged(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final Block block = _blocks[index];
    final String newText = _controllers[blockId]!.text;
    if (newText == block.text) return;

    // Paragraphs are the only multi-line block whose Enter key should
    // start a new block rather than a literal line break (code blocks
    // need real newlines for multi-line code). Since an ancestor
    // Focus.onKeyEvent can't reliably out-race EditableText's own Enter
    // handling, we let the newline land in the text field and react to
    // it here instead: split the block at the newline and move the rest
    // into a fresh paragraph below.
    if (block.type == BlockType.paragraph && newText.contains('\n')) {
      final int splitAt = newText.indexOf('\n');
      _splitParagraphBlock(
        blockId,
        before: newText.substring(0, splitAt),
        after: newText.substring(splitAt + 1),
      );
      return;
    }

    if (block.type == BlockType.paragraph && newText.endsWith(' ')) {
      final command = slashCommands
          .where((c) => c.insertText == newText)
          .firstOrNull;
      if (command != null) {
        unawaited(_applySlashCommand(blockId, command));
        return;
      }
    }
    setState(() => _blocks[index] = block.copyWith(text: newText));
    _emitChange(typing: blockId);

    // Only an empty paragraph turning into "/query" is a trigger — see
    // class docs for why this doesn't support mid-text triggers.
    if (block.type == BlockType.paragraph && newText.startsWith('/')) {
      final List<SlashCommand> matches =
          filterSlashCommands(newText.substring(1))
              .where(
                (c) => c.id != 'drawing' || widget.onRequestDrawing != null,
              )
              .toList();
      setState(() {
        _activeSlashBlockId = blockId;
        _slashMatches = matches;
        _slashHighlighted = 0;
      });
    } else if (_activeSlashBlockId == blockId) {
      setState(() => _activeSlashBlockId = null);
    }
  }

  void _moveSlashHighlight(int delta) {
    if (_slashMatches.isEmpty) return;
    setState(() {
      _slashHighlighted = (_slashHighlighted + delta) % _slashMatches.length;
      if (_slashHighlighted < 0) _slashHighlighted += _slashMatches.length;
    });
  }

  void _applyInsert(String id, Insert insert) {
    final index = _blocks.indexWhere((b) => b.id == id);
    if (index < 0) return;
    _focusNodes[id]?.unfocus();
    setState(() {
      _activeSlashBlockId = null;
      _selected = null;
      _blocks[index] = Block(
        id: id,
        type: BlockType.codeBlock,
        text: insert.encode(),
        codeInfo: Insert.marker,
      );
      _blocks = _ensureTrailingParagraph(_blocks);
      _ensureControllerFor(_blocks.last);
    });
    _controllers[id]?.text = _blocks[index].text;
    _emitChange();
  }

  Future<void> _applySlashCommand(String blockId, SlashCommand command) async {
    final kind = InsertKind.values
        .where((k) => k.name == command.id)
        .firstOrNull;
    if (kind != null) {
      setState(() => _activeSlashBlockId = null);
      final insert = await configureInsert(context, kind);
      if (mounted && insert != null) _applyInsert(blockId, insert);
      return;
    }
    final BlockType? newType = _blockTypeForCommandId[command.id];
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (newType == null || index == -1) return;

    setState(() {
      _activeSlashBlockId = null;
      Block updated = _blocks[index].copyWith(type: newType, text: '');
      if (command.id == 'board') {
        _boards.add(blockId);
        updated = updated.copyWith(
          tableRows: [
            ['Задача', 'Статус', 'Срок'],
            ['', 'Запланировано', ''],
          ],
        );
      } else if (newType == BlockType.table) {
        updated = updated.copyWith(
          tableRows: [
            ['', ''],
            ['', ''],
          ],
        );
      }
      _blocks[index] = updated;
      _blocks = _ensureTrailingParagraph(_blocks);
      for (final Block block in _blocks) {
        _ensureControllerFor(block);
      }
    });
    if (textBlockTypes.contains(newType)) {
      _controllers[blockId]?.text = '';
    } else {
      _releaseTextField(blockId);
    }
    _emitChange();

    if (newType == BlockType.drawing) {
      await _handleEditDrawing(blockId);
    } else if (textBlockTypes.contains(newType)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNodes[blockId]?.requestFocus();
      });
    }
  }

  /// Splits a paragraph block in two at the point where the user pressed
  /// Enter: [before] stays in the existing block, [after] moves into a
  /// new paragraph inserted right after it, which then takes focus.
  void _splitParagraphBlock(
    String blockId, {
    required String before,
    required String after,
  }) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final String newId = _newBlockId();
    final Block newBlock = Block(
      id: newId,
      type: BlockType.paragraph,
      text: after,
    );

    setState(() {
      _blocks[index] = _blocks[index].copyWith(text: before);
      _controllers[blockId]!.value = TextEditingValue(
        text: before,
        selection: TextSelection.collapsed(offset: before.length),
      );
      _blocks = [..._blocks]..insert(index + 1, newBlock);
      _ensureControllerFor(newBlock);
    });
    _emitChange();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[newId]?.requestFocus();
    });
  }

  void _handleSubmitted(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final String newId = _newBlockId();
    final current = _blocks[index];
    final list = const {
      BlockType.bulletListItem,
      BlockType.numberedListItem,
      BlockType.checkboxItem,
    }.contains(current.type);
    if (list && current.text.isEmpty) {
      _convert(blockId, BlockType.paragraph);
      _focusNodes[blockId]?.requestFocus();
      return;
    }
    final Block newBlock = Block(
      id: newId,
      type: list ? current.type : BlockType.paragraph,
    );

    setState(() {
      _blocks = [..._blocks]..insert(index + 1, newBlock);
      _ensureControllerFor(newBlock);
    });
    _emitChange();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[newId]?.requestFocus();
    });
  }

  void _releaseTextField(String blockId) {
    if (_selected == blockId) _selected = null;
    final TextEditingController? controller = _controllers.remove(blockId);
    final FocusNode? focus = _focusNodes.remove(blockId);
    // EditableText still uses both until this frame removes the row.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller?.dispose();
      focus?.dispose();
    });
  }

  void _deleteBlock(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;

    setState(() {
      _releaseTextField(blockId);
      _attachmentVersions.remove(blockId);
      _positions.remove(blockId);
      _diagram = _diagram.remove(blockId);
      _blocks = [..._blocks]..removeAt(index);
      _blocks = _ensureTrailingParagraph(_blocks);
      for (final Block block in _blocks) {
        _ensureControllerFor(block);
      }
      if (_activeSlashBlockId == blockId) _activeSlashBlockId = null;
    });
    _emitChange();
  }

  // Keep original bullets, whitespace and line endings until a structural edit.
  void _emitTask(String id, {Plan? plan, bool? checked}) {
    final line = _taskLines[id];
    final lines = _originalBody?.split('\n');
    if (lines != null && line != null && line < lines.length) {
      final patched = updateTaskLine(lines[line], plan: plan, checked: checked);
      if (patched != null) {
        lines[line] = patched;
        _originalBody = lines.join('\n');
        _emitChange(preserveBody: true);
        return;
      }
    }
    _emitChange();
  }

  Future<void> _editTask(Block block) async {
    final TaskCatalog catalog;
    try {
      catalog = await widget.loadCatalog?.call() ?? TaskCatalog();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось загрузить проекты и теги')),
        );
      }
      return;
    }
    if (!mounted) return;
    final plan = Plan.parse(block.text);
    catalog.include(plan);
    final result = await editTask(context, plan, catalog: catalog);
    if (!mounted || result == null) return;
    final index = _blocks.indexWhere((b) => b.id == block.id);
    if (index < 0 || _blocks[index] != block || result.markdown == block.text) {
      return;
    }
    setState(() {
      _blocks[index] = block.copyWith(text: result.markdown);
      _controllers[block.id]?.text = result.markdown;
    });
    _emitTask(block.id, plan: result);
  }

  void _handleToggleChecked(String blockId, bool value) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final block = _blocks[index];
    final plan = Plan.parse(block.text);
    final next = value && !block.checked ? plan.next(DateTime.now()) : null;
    setState(() {
      if (next == null) {
        _blocks[index] = block.copyWith(checked: value);
        return;
      }
      _blocks[index] = block.copyWith(text: next.markdown);
      _controllers[blockId]?.text = next.markdown;
      final archived = Block(
        id: _newBlockId(),
        type: BlockType.checkboxItem,
        text: plan.archived.markdown,
        checked: true,
      );
      _blocks = [..._blocks, archived];
      _ensureControllerFor(archived);
    });
    if (next == null) {
      _emitTask(blockId, checked: value);
    } else {
      _emitChange();
    }
  }

  void _handleCellChanged(String blockId, int row, int column, String value) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final List<List<String>> rows = [
      for (final List<String> r in _blocks[index].tableRows) [...r],
    ];
    rows[row][column] = value;
    setState(() => _blocks[index] = _blocks[index].copyWith(tableRows: rows));
    _emitChange();
  }

  void _addTableRow(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final Block block = _blocks[index];
    final int columnCount = block.tableRows.isEmpty
        ? 2
        : block.tableRows.first.length;
    final List<List<String>> rows = [
      ...block.tableRows,
      List<String>.filled(columnCount, ''),
    ];
    setState(() => _blocks[index] = block.copyWith(tableRows: rows));
    _emitChange();
  }

  void _removeTableRow(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final Block block = _blocks[index];
    if (block.tableRows.length <= 1) return;
    final List<List<String>> rows = [...block.tableRows]..removeLast();
    setState(() => _blocks[index] = block.copyWith(tableRows: rows));
    _emitChange();
  }

  void _addTableColumn(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final Block block = _blocks[index];
    final List<List<String>> rows = [
      for (final List<String> row in block.tableRows) [...row, ''],
    ];
    setState(() => _blocks[index] = block.copyWith(tableRows: rows));
    _emitChange();
  }

  void _removeTableColumn(String blockId) {
    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    final Block block = _blocks[index];
    if (block.tableRows.isEmpty || block.tableRows.first.length <= 1) return;
    final List<List<String>> rows = [
      for (final List<String> row in block.tableRows)
        row.sublist(0, row.length - 1),
    ];
    setState(() => _blocks[index] = block.copyWith(tableRows: rows));
    _emitChange();
  }

  Future<void> _handleEditDrawing(String blockId) async {
    final Future<String?> Function(String?)? request = widget.onRequestDrawing;
    if (request == null) return;

    final int existingIndex = _blocks.indexWhere((b) => b.id == blockId);
    if (existingIndex == -1) return;
    final String? path = await request(_blocks[existingIndex].attachmentPath);
    if (!mounted || path == null) return;

    final int index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) return;
    setState(() {
      _blocks[index] = _blocks[index].copyWith(attachmentPath: path);
      _attachmentVersions[blockId] = (_attachmentVersions[blockId] ?? 0) + 1;
    });
    _emitChange();
  }

  bool _navigateBlock(String id, LogicalKeyboardKey key) {
    final controller = _controllers[id]!;
    final cursor = controller.selection;
    if (!cursor.isValid ||
        !cursor.isCollapsed ||
        controller.value.composing.isValid) {
      return false;
    }
    final backspace = key == LogicalKeyboardKey.backspace;
    final left = key == LogicalKeyboardKey.arrowLeft;
    final right = key == LogicalKeyboardKey.arrowRight;
    if (!(left || right || backspace)) return false;
    if (cursor.start != (right ? controller.text.length : 0)) return false;
    final index = _blocks.indexWhere((b) => b.id == id);
    if (index < 0) return false;
    final block = _blocks[index];
    if (backspace && block.type != BlockType.paragraph) {
      _convert(id, BlockType.paragraph);
      return true;
    }
    final next = index + (right ? 1 : -1);
    if (next < 0 || next >= _blocks.length) return false;
    final target = _blocks[next];
    final field = _controllers[target.id];
    if (field == null) return false;
    final offset = right ? 0 : field.text.length;
    if (backspace) {
      if (block.text.isNotEmpty && target.type != BlockType.paragraph) {
        return false;
      }
      _blocks[next] = target.copyWith(text: target.text + block.text);
      field.value = TextEditingValue(
        text: _blocks[next].text,
        selection: TextSelection.collapsed(offset: offset),
      );
      _deleteBlock(id);
    } else {
      field.selection = TextSelection.collapsed(offset: offset);
    }
    _focusNodes[target.id]?.requestFocus();
    return true;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final id = _focusNodes.entries
        .where((entry) => entry.value.hasFocus)
        .firstOrNull
        ?.key;
    if ((id != null || _canvas) &&
        (keyboard.isControlPressed || keyboard.isMetaPressed)) {
      if (event.logicalKey == LogicalKeyboardKey.keyZ &&
          (keyboard.isShiftPressed ? _redo : _undo).isNotEmpty) {
        _restore(keyboard.isShiftPressed);
        return KeyEventResult.handled;
      }
      final mark = {
        LogicalKeyboardKey.keyB: '**',
        LogicalKeyboardKey.keyI: '*',
        LogicalKeyboardKey.keyE: '`',
        if (keyboard.isShiftPressed) LogicalKeyboardKey.keyS: '~~',
        if (keyboard.isShiftPressed) LogicalKeyboardKey.keyH: '==',
      }[event.logicalKey];
      if (mark != null && id != null) {
        _mark(id, mark);
        return KeyEventResult.handled;
      }
    }
    if (id == null || id != _activeSlashBlockId) {
      if (id != null &&
          !_canvas &&
          !keyboard.isControlPressed &&
          !keyboard.isMetaPressed &&
          !keyboard.isAltPressed &&
          !keyboard.isShiftPressed &&
          _navigateBlock(id, event.logicalKey)) {
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveSlashHighlight(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveSlashHighlight(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_slashMatches.isNotEmpty) {
        unawaited(
          _applySlashCommand(
            _activeSlashBlockId!,
            _slashMatches[_slashHighlighted],
          ),
        );
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _activeSlashBlockId = null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final id = _selected;
    return Focus(
      onKeyEvent: _handleKeyEvent,
      child: Column(
        children: [
          if (widget.title != null || id != null)
            AnimatedSize(
              duration: motion(context, 170),
              curve: Curves.easeOut,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: id == null
                    ? _toolbar()
                    : FormatBar(
                        type: _blocks.firstWhere((b) => b.id == id).type,
                        onMark: (mark) => _mark(id, mark),
                        onType: (type) => _convert(id, type),
                      ),
              ),
            ),
          Expanded(
            child: Entrance(
              key: ValueKey(_canvas),
              child: _canvas
                  ? BlockCanvas(
                      blocks: _blocks,
                      positions: _positions,
                      diagram: _diagram,
                      update: (diagram) {
                        setState(() => _diagram = diagram);
                        _emitChange(preserveBody: true);
                      },
                      builder: (block) => _body(block, 1),
                      move: (positions, diagram) {
                        setState(() {
                          _positions.addAll(positions);
                          _diagram = diagram;
                        });
                        _emitChange(preserveBody: true);
                      },
                      add: (offset) => _insert(_blocks.length, at: offset),
                      menu: _menu,
                    )
                  : _page(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar() => LayoutBuilder(
    builder: (context, box) {
      return Row(
        children: [
          ViewSwitch(
            options: const [
              (Icons.article_outlined, 'Страница'),
              (Icons.gesture_rounded, 'Холст'),
            ],
            labels: box.maxWidth >= 400,
            index: _canvas ? 1 : 0,
            onSelect: (index) {
              FocusScope.of(context).unfocus();
              setState(() {
                _activeSlashBlockId = null;
                _canvas = index == 1;
              });
            },
          ),
          const Spacer(),
          Tool(
            Icons.undo_rounded,
            'Отменить',
            _undo.isEmpty ? null : () => _restore(false),
          ),
          Tool(
            Icons.redo_rounded,
            'Повторить действие',
            _redo.isEmpty ? null : () => _restore(true),
          ),
          Tool(Icons.copy_all_outlined, 'Копировать Markdown', () async {
            try {
              await Clipboard.setData(
                ClipboardData(text: _originalBody ?? serializeBlocks(_blocks)),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Markdown скопирован')),
                );
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Нет доступа к буферу обмена')),
                );
              }
            }
          }),
        ],
      );
    },
  );

  Widget _page() {
    final theme = Theme.of(context);
    final title = widget.title;
    int n = 0;
    final numbers = [
      for (final block in _blocks)
        block.type == BlockType.numberedListItem ? ++n : (n = 0),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 600;
        final margin = WorkspaceScope.of(context)?.wide == true
            ? 12.0
            : ((box.maxWidth - 820) / 2).clamp(
                compact ? 10.0 : 35.0,
                double.infinity,
              );
        return ReorderableListView.builder(
          scrollController: _pageScroll,
          buildDefaultDragHandles: false,
          onReorderItem: _move,
          proxyDecorator: (child, index, animation) => Material(
            elevation: 4,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(10),
            color: theme.colorScheme.surface,
            child: child,
          ),
          padding: EdgeInsets.fromLTRB(
            margin - 8,
            compact ? 20 : 38,
            margin + 8,
            140,
          ),
          header: title == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 30, bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: widget.rename,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.text,
                          child: Text(
                            title,
                            style: theme.textTheme.headlineLarge?.copyWith(
                              fontSize: compact ? 30 : 39,
                              height: 1.21,
                              letterSpacing: -1.1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _Statistics(blocks: _blocks),
                    ],
                  ),
                ),
          itemCount: _blocks.length,
          itemBuilder: (context, index) {
            final block = _blocks[index];
            return BlockGrip(
              key: ValueKey(block.id),
              index: index,
              menu: (at) => _menu(block, at),
              child: Builder(
                builder: (context) {
                  _locator?.record(index, context);
                  final body = _body(block, numbers[index]);
                  if (block.id != _highlight) return body;
                  final accent = theme.colorScheme.primary;
                  return DecoratedBox(
                    key: const ValueKey('task-location'),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: .55)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: body,
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _body(Block block, int number) {
    if (Insert.matches(block)) {
      final insert = Insert.read(block.text);
      if (insert != null) {
        return InsertView(
          insert,
          key: ValueKey(block.id),
          change: (updated) => _applyInsert(block.id, updated),
          remove: () => _deleteBlock(block.id),
        );
      }
    }
    final field = _field(block, number);
    if (block.type == BlockType.paragraph &&
        block.text.trimLeft().startsWith('https://') &&
        embedAddress(block.text) != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          field,
          Wrap(
            children: [
              for (final kind in [InsertKind.embed, InsertKind.bookmark])
                TextButton(
                  onPressed: () =>
                      _applyInsert(block.id, Insert(kind, block.text.trim())),
                  child: Text(kind.label),
                ),
            ],
          ),
        ],
      );
    }
    if (block.type != BlockType.checkboxItem &&
        block.type != BlockType.bulletListItem) {
      return field;
    }
    final focus = _focusNodes[block.id]!;
    return ListenableBuilder(
      listenable: focus,
      child: field,
      builder: (context, child) {
        if (block.type == BlockType.bulletListItem) {
          if (_rawGroup != block.id &&
              !focus.hasFocus &&
              (block.text.startsWith('@area(') ||
                  block.text.startsWith('@project('))) {
            final plan = Plan.parse('- ${block.text}');
            if (plan.title == '-' &&
                (plan.area.isNotEmpty || plan.project.isNotEmpty)) {
              return InlineGroup(
                entry: plan,
                showSource: () {
                  setState(() => _rawGroup = block.id);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _focusNodes[block.id]?.requestFocus();
                  });
                },
              );
            }
          }
          return child!;
        }
        final plan = Plan.parse(block.text);
        if (!focus.hasFocus && plan.title != block.text.trim()) {
          return InlineTask(
            plan: plan,
            done: block.checked,
            edit: () => _editTask(block),
            toggle: () => _handleToggleChecked(block.id, !block.checked),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: child!),
            Tool(
              Icons.tune_rounded,
              'Изменить задачу',
              () => _editTask(block),
              iconSize: 16,
            ),
          ],
        );
      },
    );
  }

  Widget _field(Block block, int number) {
    final active = _activeSlashBlockId == block.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BlockView(
          key: ValueKey(block.id),
          block: block,
          hint: block.type == BlockType.paragraph && block.text.isEmpty
              ? 'Напишите текст или введите /'
              : null,
          hideDelete: widget.title != null,
          controller: _controllers[block.id],
          focusNode: _focusNodes[block.id],
          listIndex: number,
          onSubmitted: () => _handleSubmitted(block.id),
          onDelete: () => _deleteBlock(block.id),
          onToggleChecked: (value) => _handleToggleChecked(block.id, value),
          onCellChanged: (row, column, value) =>
              _handleCellChanged(block.id, row, column, value),
          onEditDrawing: () => unawaited(_handleEditDrawing(block.id)),
          resolveAttachmentPath: widget.resolveAttachmentPath,
          attachmentVersion: _attachmentVersions[block.id] ?? 0,
          onAddRow: () => _addTableRow(block.id),
          onRemoveRow: () => _removeTableRow(block.id),
          onAddColumn: () => _addTableColumn(block.id),
          onRemoveColumn: () => _removeTableColumn(block.id),
          board: _boards.contains(block.id),
          onBoard: (enabled) {
            setState(() {
              if (enabled) {
                _boards.add(block.id);
              } else {
                _boards.remove(block.id);
              }
            });
            _save();
          },
          onRowsChanged: (rows) {
            final index = _blocks.indexWhere((b) => b.id == block.id);
            if (index < 0) return;
            setState(() => _blocks[index] = block.copyWith(tableRows: rows));
            _emitChange();
          },
        ),
        if (active)
          Entrance(
            child: SlashCommandMenu(
              commands: _slashMatches,
              highlightedIndex: _slashHighlighted,
              onSelect: (command) =>
                  unawaited(_applySlashCommand(block.id, command)),
            ),
          ),
      ],
    );
  }
}

class _Statistics extends StatelessWidget {
  const _Statistics({required this.blocks});
  final List<Block> blocks;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tasks = blocks.where((b) => b.type == BlockType.checkboxItem);
    final words = blocks.fold<int>(
      0,
      (count, b) => count + RegExp(r'\S+').allMatches(b.text).length,
    );
    final done = tasks.where((b) => b.checked).length;
    return Wrap(
      spacing: 16,
      runSpacing: 5,
      children: [
        for (final item in [
          (Icons.subject, 'Слов: $words'),
          (
            Icons.schedule_outlined,
            '${(words / 200).ceil().clamp(1, 100000)} мин',
          ),
          if (tasks.isNotEmpty)
            (Icons.check_circle_outline_rounded, '$done из ${tasks.length}'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                item.$1,
                size: 15,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(item.$2, style: theme.textTheme.labelMedium),
            ],
          ),
      ],
    );
  }
}
