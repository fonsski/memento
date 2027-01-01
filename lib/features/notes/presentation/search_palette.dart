import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/workbench.dart';
import '../domain/document_layout.dart';
import '../domain/note_search.dart';
import '../domain/note_tree_node.dart';

/// Shows the search palette over [notes] and resolves to the chosen note,
/// or `null` if dismissed without a choice.
Future<NoteTreeNode?> showSearchPalette(
  BuildContext context,
  List<NoteTreeNode> notes, {
  Future<String> Function(String)? read,
}) {
  return showDialog<NoteTreeNode>(
    context: context,
    builder: (BuildContext context) => SearchPalette(notes: notes, read: read),
  );
}

/// A Ctrl/Cmd+K-style overlay: a search field over a live-filtered list of
/// notes, navigable with the arrow keys and Enter, dismissed with Escape.
class SearchPalette extends StatefulWidget {
  const SearchPalette({super.key, required this.notes, this.read});
  final Future<String> Function(String)? read;

  final List<NoteTreeNode> notes;

  static const double maxWidth = 560;
  static const double maxResultsHeight = 320;

  @override
  State<SearchPalette> createState() => _SearchPaletteState();
}

class _SearchPaletteState extends State<SearchPalette> {
  final TextEditingController _controller = TextEditingController();
  late List<NoteTreeNode> _results = widget.notes;
  int _highlightedIndex = 0;
  final _snippets = <String, String>{};
  final _contents = <String, String>{};
  int _generation = 0;
  Timer? _debounce;
  bool _scanning = false;
  int _failed = 0;
  final _scroll = ScrollController();
  double get _extent => 30 + MediaQuery.textScalerOf(context).scale(34);
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleQueryChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleQueryChanged() {
    final query = _controller.text.trim().toLowerCase();
    if (_query == query) return;
    _query = query;
    final generation = ++_generation;
    _debounce?.cancel();
    _snippets.clear();
    setState(() {
      _results = searchNotes(widget.notes, query);
      _highlightedIndex = 0;
      _scanning = query.isNotEmpty && widget.read != null;
      _failed = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_scanning) {
      _debounce = Timer(
        const Duration(milliseconds: 150),
        () => unawaited(_scan(query, generation)),
      );
    }
  }

  Future<void> _scan(String query, int generation) async {
    final hits = <NoteTreeNode>[];
    final snippets = <String, String>{};
    int failed = 0;
    final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
    for (final note in widget.notes) {
      if (!mounted || generation != _generation) return;
      if (note.title.toLowerCase().contains(query)) continue;
      try {
        final text = _contents[note.id] ??= DocumentLayout.searchable(
          await widget.read!(note.id),
        );
        final match = pattern.firstMatch(text);
        if (match == null) continue;
        final start = (match.start - 30).clamp(0, text.length);
        final end = (match.end + 56).clamp(0, text.length);
        snippets[note.id] =
            '${start > 0 ? "…" : ""}${text.substring(start, end).replaceAll("\n", " ")}';
        hits.add(note);
      } catch (_) {
        failed++;
      }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _results = [..._results, ...hits];
      _snippets.addAll(snippets);
      _scanning = false;
      _failed = failed;
    });
  }

  void _moveHighlight(int delta) {
    if (_results.isEmpty) return;
    setState(() {
      _highlightedIndex = (_highlightedIndex + delta) % _results.length;
      if (_highlightedIndex < 0) _highlightedIndex += _results.length;
    });
    revealMenuRow(context, _scroll, _highlightedIndex, _extent);
  }

  void _select(NoteTreeNode note) {
    Navigator.of(context).pop(note);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_results.isNotEmpty) _select(_results[_highlightedIndex]);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          MediaQuery.sizeOf(context).height * .1,
          14,
          MediaQuery.viewInsetsOf(context).bottom + 12,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SearchPalette.maxWidth),
          child: Material(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(AppRadius.large),
            child: Focus(
              onKeyEvent: _handleKeyEvent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        // See BlockView for why enabledBorder/
                        // focusedBorder need to be nulled out too, not
                        // just `border`.
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'Поиск заметок…',
                        prefixIcon: Icon(Icons.search, size: 20),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: theme.dividerColor),
                  if (_failed > 0)
                    Text(
                      'Не удалось прочитать: $_failed',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (_scanning) const LinearProgressIndicator(minHeight: 2),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxHeight: SearchPalette.maxResultsHeight,
                      ),
                      child: _results.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _scanning
                                    ? 'Поиск в документах…'
                                    : 'Ничего не найдено',
                                style: theme.textTheme.bodySmall,
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              controller: _scroll,
                              itemExtent: _extent,
                              padding: EdgeInsets.zero,
                              itemCount: _results.length,
                              itemBuilder: (context, index) {
                                final NoteTreeNode note = _results[index];
                                return ListTile(
                                  dense: true,
                                  selected: index == _highlightedIndex,
                                  leading: const Icon(
                                    Icons.description_outlined,
                                    size: 19,
                                  ),
                                  selectedTileColor:
                                      theme.colorScheme.primaryContainer,
                                  title: Text(
                                    note.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: _snippets[note.id] == null
                                      ? null
                                      : Text(
                                          _snippets[note.id]!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  onTap: () => _select(note),
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
